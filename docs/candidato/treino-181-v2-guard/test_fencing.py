"""DISPOSABLE ONLY: durable ledger and fail-closed writer/drain model.
No network, actual production data, credentials, Supabase or migration.
python3 docs/candidato/treino-181-v2-guard/test_fencing.py
"""
import concurrent.futures
import hashlib
import json
import multiprocessing
import os
from pathlib import Path
import sqlite3
import tempfile
import threading
import unittest
import uuid

LOW = 2**52
BLOCK = 10**9
MAX = 2**53 - 1
SQL_SHA = hashlib.sha256(b"synthetic guard fixture").hexdigest()

class Fenced(RuntimeError):
    pass

def connection(path):
    db = sqlite3.connect(path, timeout=5, isolation_level=None)
    db.execute("PRAGMA synchronous=FULL")
    return db

class Ledger:
    """Independent SQLite file, synchronous transaction commit, append-only reservations.
    Only the exclusive fixture gate owns this file; it is never in target backups.
    """
    def __init__(self, path, create=False):
        self.path = path
        if create:
            with connection(path) as db:
                db.executescript("""
                CREATE TABLE authority (id INTEGER PRIMARY KEY CHECK(id=1), logical_db TEXT NOT NULL,
                  epoch INTEGER NOT NULL, high INTEGER NOT NULL, closed INTEGER NOT NULL CHECK(closed IN(0,1)),
                  target TEXT, pending TEXT);
                INSERT INTO authority VALUES(1,'treino-fixture',0,4503599627370495,1,NULL,NULL);
                CREATE TABLE reserve(op TEXT PRIMARY KEY, epoch INTEGER NOT NULL, target TEXT NOT NULL,
                  predecessor INTEGER NOT NULL, lo INTEGER NOT NULL, hi INTEGER UNIQUE NOT NULL, sql_sha TEXT NOT NULL,
                  CHECK(lo=predecessor+1), CHECK(hi=lo+999999999));
                CREATE TABLE claim(op TEXT PRIMARY KEY REFERENCES reserve(op));
                CREATE TRIGGER no_reserve_update BEFORE UPDATE ON reserve BEGIN SELECT RAISE(ABORT,'immutable reservation'); END;
                CREATE TRIGGER no_reserve_delete BEFORE DELETE ON reserve BEGIN SELECT RAISE(ABORT,'immutable reservation'); END;
                CREATE TRIGGER no_claim_update BEFORE UPDATE ON claim BEGIN SELECT RAISE(ABORT,'immutable claim'); END;
                CREATE TRIGGER no_claim_delete BEFORE DELETE ON claim BEGIN SELECT RAISE(ABORT,'immutable claim'); END;
                """)
        # Missing or wrong ledger must never initialize implicitly.
        with connection(path) as db:
            if db.execute("SELECT logical_db FROM authority WHERE id=1").fetchone() != ("treino-fixture",):
                raise Fenced("wrong ledger")

    def state(self):
        with connection(self.path) as db:
            return db.execute("SELECT epoch,high,closed,target,pending FROM authority WHERE id=1").fetchone()

    def close_and_drain(self):
        with connection(self.path) as db:
            # The same cross-connection exclusive transaction is held across EVERY fixture writer.
            # Waits for in-flight writer; if lock timeout, do not claim fence closed.
            db.execute("BEGIN IMMEDIATE")
            db.execute("UPDATE authority SET epoch=epoch+1,closed=1,target=NULL,pending=NULL WHERE id=1")
            epoch = db.execute("SELECT epoch FROM authority WHERE id=1").fetchone()[0]
            db.commit()
            return epoch

    def reserve(self, epoch, expected_high, target):
        with connection(self.path) as db:
            db.execute("BEGIN IMMEDIATE")
            row = db.execute("SELECT epoch,high,closed FROM authority WHERE id=1").fetchone()
            if row != (epoch,expected_high,1):
                raise Fenced("stale ledger CAS or open gate")
            # Verify append-only chain before reserving; no fallback from target state.
            previous = LOW-1
            for predecessor,lo,hi in db.execute("SELECT predecessor,lo,hi FROM reserve ORDER BY hi"):
                if predecessor!=previous or lo!=previous+1 or hi!=lo+BLOCK-1:
                    raise Fenced("ledger chain corrupt")
                previous = hi
            if previous!=expected_high:
                raise Fenced("ledger high watermark inconsistent")
            lo,hi=expected_high+1,expected_high+BLOCK
            if lo<LOW or hi>MAX:
                raise Fenced("no full safe JSON number block")
            op = uuid.uuid4().hex
            db.execute("INSERT INTO reserve VALUES(?,?,?,?,?,?,?)", (op,epoch,target,expected_high,lo,hi,SQL_SHA))
            if db.execute("UPDATE authority SET high=?,pending=? WHERE id=1 AND epoch=? AND high=? AND closed=1",
                          (hi,op,epoch,expected_high)).rowcount!=1:
                raise Fenced("lost CAS")
            db.commit()   # committed outside the target, irrevocable even on failure
            return op,lo,hi

    def activate(self, epoch, op, target, install, verify):
        # Consume attempt durably BEFORE any target operation. Lost response or process death
        # strands the entire block; a second call must never reinstall/restart it.
        with connection(self.path) as db:
            db.execute("BEGIN IMMEDIATE")
            row=db.execute("SELECT epoch,closed,pending FROM authority WHERE id=1").fetchone()
            reservation=db.execute("SELECT lo,hi FROM reserve WHERE op=? AND epoch=? AND target=? AND sql_sha=?",
                                   (op,epoch,target,SQL_SHA)).fetchone()
            if row!=(epoch,1,op) or not reservation:
                raise Fenced("not current fenced reservation")
            try:
                db.execute("INSERT INTO claim VALUES(?)",(op,))
            except sqlite3.IntegrityError as e:
                raise Fenced("attempt already consumed") from e
            db.commit()
        with connection(self.path) as db:
            db.execute("BEGIN IMMEDIATE")
            if db.execute("SELECT epoch,closed,pending FROM authority WHERE id=1").fetchone()!=(epoch,1,op):
                raise Fenced("superseded attempt")
            lo,hi=reservation
            install(epoch,lo,hi)   # synthetic target commit may outlive external transaction
            if not verify(epoch,lo,hi):
                raise Fenced("failed target proof")
            if db.execute("UPDATE authority SET closed=0,target=? WHERE id=1 AND epoch=? AND closed=1 AND pending=?",
                          (target,epoch,op)).rowcount!=1:
                raise Fenced("failed open CAS")
            db.commit()

    def writer(self, target, epoch, mutate):
        with connection(self.path) as db:
            db.execute("BEGIN IMMEDIATE")
            row=db.execute("SELECT epoch,closed,target FROM authority WHERE id=1").fetchone()
            if row!=(epoch,0,target):
                raise Fenced("writer fenced")
            # No other writer or restore/rollover can pass this gate until target commits.
            result=mutate()
            db.commit()
            return result

class Target:
    """Separate synthetic target file; alloc commits separately to model PG nextval gaps."""
    def __init__(self,path,create=False):
        self.path=path
        if create:
            with connection(path) as db:
                db.executescript("""
                CREATE TABLE seq(id INTEGER PRIMARY KEY, epoch INTEGER, lo INTEGER, hi INTEGER, next INTEGER);
                INSERT INTO seq VALUES(1,0,0,0,0);
                CREATE TABLE backups(owner TEXT, app TEXT, rev INTEGER, payload TEXT, PRIMARY KEY(owner,app));
                INSERT INTO backups VALUES('fixture-a','miau-treino',4,'{"version":1}'),
                 ('fixture-b','miau-treino',3,'{"version":2}'),
                 ('fixture-a','miau-croche',2,'{"version":1}');
                """)
    def install(self,epoch,lo,hi,fail=False):
        with connection(self.path) as db:
            db.execute("BEGIN IMMEDIATE")
            old=db.execute("SELECT max(rev) FROM backups WHERE app='miau-treino'").fetchone()[0]
            if old is not None and old>=lo:
                raise Fenced("target revision exceeds reserved floor")
            rows=db.execute("SELECT owner FROM backups WHERE app='miau-treino' ORDER BY owner").fetchall()
            for i,(owner,) in enumerate(rows):
                db.execute("UPDATE backups SET rev=? WHERE owner=? AND app='miau-treino'", (lo+i,owner))
            if rows and lo+len(rows)-1>hi:
                raise Fenced("block too small")
            db.execute("UPDATE seq SET epoch=?,lo=?,hi=?,next=? WHERE id=1",(epoch,lo,hi,lo+len(rows)))
            if fail:
                raise RuntimeError("synthetic DDL rollback")
            db.commit()
    def prove(self,epoch,lo,hi):
        with connection(self.path) as db:
            s=db.execute("SELECT epoch,lo,hi,next FROM seq WHERE id=1").fetchone()
            values=[v[0] for v in db.execute("SELECT rev FROM backups WHERE app='miau-treino'")]
            return (s[:3]==(epoch,lo,hi) and lo<=s[3]<=hi+1 and
                    len(values)==len(set(values)) and all(lo<=v<s[3] for v in values))
    def rows(self):
        with connection(self.path) as db:
            return db.execute("SELECT owner,app,rev,payload FROM backups ORDER BY owner,app").fetchall()
    def mutate(self,epoch,owner,expected,action,payload='{"version":1}',abort=False):
        with connection(self.path) as db:
            db.execute("BEGIN IMMEDIATE")
            row=db.execute("SELECT epoch,hi,next FROM seq WHERE id=1").fetchone()
            if row[0]!=epoch:
                raise Fenced("wrong target generation")
            if action!="delete":
                value=row[2]
                if value>row[1]:
                    raise Fenced("block exhausted")
                db.execute("UPDATE seq SET next=next+1 WHERE id=1")
            db.commit() # mimic nonrollback sequence allocation
        with connection(self.path) as db:
            db.execute("BEGIN IMMEDIATE")
            old=db.execute("SELECT rev,payload FROM backups WHERE owner=? AND app='miau-treino'",(owner,)).fetchone()
            if (old[0] if old else None)!=expected:
                return None
            if action=="delete":
                db.execute("DELETE FROM backups WHERE owner=? AND app='miau-treino'",(owner,))
                result=expected
            else:
                if old and json.loads(old[1])["version"]==2 and json.loads(payload)["version"]!=2:
                    raise Fenced("V2 downgrade")
                db.execute("INSERT INTO backups VALUES(?,'miau-treino',?,?) ON CONFLICT(owner,app) DO UPDATE SET rev=excluded.rev,payload=excluded.payload",
                           (owner,value,payload))
                result=value
            if abort:
                raise RuntimeError("synthetic writer rollback")
            db.commit()
            return result
    def copy_snapshot(self,path):
        with connection(self.path) as source, connection(path) as dest:
            source.backup(dest)

class TestFencing(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir=Path(self.tmp.name)
        self.ledger=Ledger(self.dir/"external-ledger.sqlite",create=True)
        self.origin=Target(self.dir/"origin.sqlite",create=True)
    def activate(self,tgt=None,label="origin",fail=False,uncertain=False):
        tgt=tgt or self.origin
        epoch=self.ledger.close_and_drain()
        op,lo,hi=self.ledger.reserve(epoch,self.ledger.state()[1],label)
        def install(e,l,h):
            tgt.install(e,l,h,fail=fail)
            if uncertain:
                raise RuntimeError("synthetic crash after target commit")
        self.ledger.activate(epoch,op,label,install,tgt.prove)
        return epoch,op,lo,hi
    def mutate(self,epoch,owner,expected,action,target=None,label="origin",**kwargs):
        t=target or self.origin
        return self.ledger.writer(label,epoch,lambda:t.mutate(epoch,owner,expected,action,**kwargs))

    def test_reservation_cas_durable_reopen_and_unique(self):
        epoch=self.ledger.close_and_drain()
        gate=threading.Barrier(2)
        def reserve(_):
            gate.wait()
            try: return self.ledger.reserve(epoch,LOW-1,"origin")
            except Fenced: return None
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            results=list(pool.map(reserve,[1,2]))
        result=[r for r in results if r]
        self.assertEqual(len(result),1)
        self.assertEqual(result[0][1:],(LOW,LOW+BLOCK-1))
        reopened=Ledger(self.dir/"external-ledger.sqlite")
        self.assertEqual(reopened.state()[1],LOW+BLOCK-1)
        with self.assertRaises(Fenced): reopened.reserve(epoch,LOW-1,"origin")
        self.assertEqual(reopened.reserve(epoch,LOW+BLOCK-1,"origin")[1],LOW+BLOCK)

    def test_rollback_and_uncertain_attempt_are_irrevocable(self):
        with self.assertRaisesRegex(RuntimeError,"DDL rollback"): self.activate(fail=True)
        e,high,closed,_,op=self.ledger.state()
        self.assertEqual((high,closed),(LOW+BLOCK-1,1))
        with self.assertRaises(Fenced):
            self.ledger.activate(e,op,"origin",self.origin.install,self.origin.prove)
        self.assertEqual(self.origin.rows()[1][2],4) # initial revision preserved
        with self.assertRaisesRegex(RuntimeError,"after target commit"): self.activate(uncertain=True)
        e,high,closed,_,op=self.ledger.state()
        self.assertEqual((high,closed),(LOW+2*BLOCK-1,1))
        with self.assertRaises(Fenced):
            self.ledger.activate(e,op,"origin",self.origin.install,self.origin.prove)
        e,_,lo,_=self.activate()
        self.assertEqual(lo,LOW+2*BLOCK)
        self.assertTrue(self.origin.prove(e,lo,lo+BLOCK-1))

    def test_actual_process_death_after_target_commit(self):
        epoch=self.ledger.close_and_drain()
        op,lo,hi=self.ledger.reserve(epoch,LOW-1,"origin")
        # Child commits target then exits without releasing external transaction.
        # This exercises SQLite file durability and OS lock release, not just a raised exception.
        def child():
            ledger=Ledger(self.dir/"external-ledger.sqlite")
            target=Target(self.dir/"origin.sqlite")
            def install(e,l,h):
                target.install(e,l,h)
                os._exit(17)
            ledger.activate(epoch,op,"origin",install,target.prove)
        process=multiprocessing.get_context("fork").Process(target=child)
        process.start()
        process.join(5)
        if process.is_alive():
            process.terminate()
            process.join()
            self.fail("child did not exit")
        self.assertEqual(process.exitcode,17)
        self.ledger=Ledger(self.dir/"external-ledger.sqlite")
        self.assertEqual(self.ledger.state()[:3],(epoch,hi,1))
        self.assertTrue(self.origin.prove(epoch,lo,hi))
        with self.assertRaises(Fenced):
            self.ledger.activate(epoch,op,"origin",self.origin.install,self.origin.prove)
        e,_,new_lo,_=self.activate()
        self.assertEqual(new_lo,hi+1)
        self.assertTrue(self.origin.prove(e,new_lo,new_lo+BLOCK-1))

    def test_restore_never_reuses_original_or_uncertain_range(self):
        e,_,lo,hi=self.activate()
        snap=self.dir/"restore.sqlite"
        self.origin.copy_snapshot(snap)
        restored=Target(snap)
        old=next(r[2] for r in self.origin.rows() if r[:2]==("fixture-a","miau-treino"))
        with self.assertRaises(RuntimeError):
            self.mutate(e,"fixture-a",old,"update",abort=True)
        later=self.mutate(e,"fixture-a",old,"update")
        self.assertGreater(later,old+1)
        self.assertEqual(self.mutate(e,"fixture-a",later,"delete"),later)
        newer=self.mutate(e,"fixture-a",None,"insert")
        self.assertGreater(newer,later)
        closed_e=self.ledger.close_and_drain()
        # A reservation whose DDL result is unknown is sacrificed, without examining the restored DB.
        _,_,unknown_hi=self.ledger.reserve(closed_e,hi,"restored")
        with self.assertRaises(Fenced):
            self.mutate(e,"fixture-a",newer,"delete")
        e2,_,lo2,_=self.activate(tgt=restored,label="restored")
        self.assertEqual(lo2,unknown_hi+1)
        self.assertGreater(lo2,newer)
        self.assertEqual([r[3] for r in restored.rows()],['{"version":1}','{"version":1}','{"version":2}'])
        for revision in (old,later,newer):
            self.assertIsNone(self.mutate(e2,"fixture-a",revision,"delete",target=restored,label="restored"))
            self.assertIsNone(self.mutate(e2,"fixture-a",revision,"update",target=restored,label="restored"))
        with self.assertRaises(Fenced):
            self.mutate(e,"fixture-a",newer,"update")
        revived=next(r[2] for r in restored.rows() if r[:2]==("fixture-a","miau-treino"))
        self.assertGreater(revived,unknown_hi)
        self.assertGreater(self.mutate(e2,"fixture-a",revived,"update",target=restored,label="restored"),revived)

    def test_fence_drains_writer_and_rejects_later_delete(self):
        e,_,_,_=self.activate()
        entered=threading.Event(); release=threading.Event(); closing=threading.Event()
        old=next(r[2] for r in self.origin.rows() if r[:2]==("fixture-a","miau-treino"))
        def writer():
            def update():
                entered.set()
                if not release.wait(3): raise RuntimeError("timeout")
                return self.origin.mutate(e,"fixture-a",old,"update")
            return self.ledger.writer("origin",e,update)
        def fence():
            closing.set()
            return self.ledger.close_and_drain()
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            running=pool.submit(writer); self.assertTrue(entered.wait(2))
            closed=pool.submit(fence); self.assertTrue(closing.wait(2))
            self.assertFalse(closed.done())
            release.set()
            self.assertGreater(running.result(timeout=3),old)
            self.assertGreater(closed.result(timeout=3),e)
        with self.assertRaises(Fenced): self.mutate(e,"fixture-a",old,"delete")

if __name__=="__main__":
    unittest.main()
