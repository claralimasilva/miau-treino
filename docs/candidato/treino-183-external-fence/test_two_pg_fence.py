"""Two disposable PG17/PostgREST targets plus independent local durable fence.
Only CI services, no external DSN, no production, no real data/credentials.
"""
import base64
import concurrent.futures as cf
import hashlib
import hmac
import http.client
import json
import os
from pathlib import Path
import re
import secrets
import subprocess as sp
import sys
import tempfile
import threading
import time

HERE = Path(__file__).resolve().parent
GUARD = HERE.parent / "treino-181-v2-guard"
sys.path.insert(0, str(GUARD))
import test_fencing as fencing  # noqa: E402
from test_fencing import Ledger, Fenced, LOW, BLOCK  # noqa: E402
# Commit the exact audited guard + this parameterized recovery program in reservation history.
fencing.SQL_SHA = hashlib.sha256((GUARD/"GUARD_CANDIDATE.sql").read_bytes() + Path(__file__).read_bytes()).hexdigest()

IMAGE = ("ghcr.io/postgrest/postgrest:v16.8@"
         "sha256:5098cf05ce4a0fbbccff855f8d3c05238187db1698267e5d8af0281e24533337")
U1 = "11111111-1111-1111-1111-111111111111"
APP = "miau-treino"
SEQ = "miau_treino_backup_private.revision"
FIRST_END = LOW + BLOCK - 1
SECRET = secrets.token_hex(32)
DB = {"origin": 5432, "restore": 5433}
REST = {"origin": 3000, "restore": 3001}
SYNTHETIC = {"PGHOST": "127.0.0.1", "PGDATABASE": "guard_fixture",
             "PGCONNECT_TIMEOUT": "3", "PGPASSWORD": "fixture-only", "PGUSER": "postgres"}
# No environment-provided database hosts, credentials, or DSN override these fields.
PG_ENV = {k:v for k,v in os.environ.items() if not k.startswith("PG")}
PG_ENV.update(SYNTHETIC)
LOGIN_ROLES = ("authenticator", "fixture_db_writer", "fixture_service_writer")
REST_CONTAINERS = {}

def psql(target, query=None, file=None, user="postgres", check=True):
    if target not in DB or user not in ("postgres", *LOGIN_ROLES):
        raise ValueError("invalid fixture route")
    env = dict(PG_ENV, PGPORT=str(DB[target]), PGUSER=user)
    if user != "postgres":
        env["PGPASSWORD"] = "fixture-rest-only"
    cmd = ["psql","-X","-qAt","-v","ON_ERROR_STOP=1","-w"]
    if query is not None: cmd += ["-c", query]
    elif file is not None:
        if Path(file) not in (GUARD/"fixture.sql", GUARD/"GUARD_CANDIDATE.sql"):
            raise ValueError("unapproved SQL fixture")
        cmd += ["-f",str(file)]
    else:
        raise ValueError("missing query")
    return sp.run(cmd, env=env, capture_output=True, text=True, check=check, timeout=25)

def sql(target, query):
    return psql(target, query=query).stdout.strip()

def assert_container(target):
    # Docker service IDs are passed from this job only. Verify exact mapped port/image label
    # before pg_dump/restore; never accept arbitrary container or host.
    name = os.environ["FIXTURE_ORIGIN_CONTAINER" if target=="origin" else "FIXTURE_RESTORE_CONTAINER"]
    if not re.fullmatch(r"[0-9a-f]{64}", name):
        raise ValueError("expected exact Docker service container ID")
    info=json.loads(sp.check_output(["docker","inspect",name],text=True,timeout=10))[0]
    ports=info["NetworkSettings"]["Ports"]["5432/tcp"]
    assert info["Config"]["Image"] == "postgres:17" and any(
        p["HostIp"]=="127.0.0.1" and int(p["HostPort"])==DB[target] for p in ports)
    assert f"POSTGRES_DB={SYNTHETIC['PGDATABASE']}" in info["Config"]["Env"]
    return name

def init(target):
    assert sql(target,"select current_database()")=="guard_fixture"
    assert int(sql(target,"show server_version_num"))//10000==17
    psql(target,file=GUARD/"fixture.sql")
    sql(target,"""
create role authenticator nologin noinherit password 'fixture-rest-only';
create role fixture_db_writer nologin noinherit password 'fixture-rest-only';
create role fixture_service_writer nologin noinherit password 'fixture-rest-only';
grant anon,authenticated,service_role to authenticator;
grant authenticated to fixture_db_writer;
grant service_role to fixture_service_writer;
alter role authenticator set statement_timeout='12s';
create function public.fixture_claims() returns void language plpgsql security invoker set search_path='' as $$
declare c jsonb:=coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb;
begin
 perform set_config('request.jwt.claim.sub',coalesce(c->>'sub',''),true);
 perform set_config('test.allowed_apps',coalesce(c->>'allowed_apps',''),true);
 if c->>'delay'='true' then perform pg_sleep(2); end if;
end;$$;
revoke all on function public.fixture_claims() from public;
grant execute on function public.fixture_claims() to anon,authenticated,service_role;
""")

def fence_db(target):
    # Closed gate alone does not fence raw database/PostgREST connections.
    sql(target,";".join(["alter role "+role+" nologin" for role in LOGIN_ROLES]+[
        "revoke connect on database guard_fixture from public,"+",".join(LOGIN_ROLES)]))
    # NOLOGIN/REVOKE commit before ending existing pooled/direct sessions.
    for _ in range(20):
        sql(target,"select pg_terminate_backend(pid) from pg_stat_activity "
            "where datname=current_database() and usename in ('authenticator','fixture_db_writer','fixture_service_writer')")
        if sql(target,"select count(*) from pg_stat_activity where datname=current_database() "
                       "and usename in ('authenticator','fixture_db_writer','fixture_service_writer')")=="0":
            break
        time.sleep(.1)
    else:
        raise Fenced("sessions did not drain")
    assert sql(target,"select count(*) from pg_roles where rolname in "
                      "('authenticator','fixture_db_writer','fixture_service_writer') and rolcanlogin")=="0"
    for role in LOGIN_ROLES:
        assert psql(target,"select 1",user=role,check=False).returncode != 0
    # Keep postgres maintenance connection out of writer role simulation, explicit bypass.
    assert sql(target,"select current_user")=="postgres"

def open_db(target):
    sql(target,";".join(["grant connect on database guard_fixture to "+",".join(LOGIN_ROLES)]+[
        "alter role "+role+" login" for role in LOGIN_ROLES]))

def start_rest(target):
    assert target not in REST_CONTAINERS
    cmd=["docker","run","--rm","-d","--network","host",
         "-e",f"PGRST_DB_URI=postgres://authenticator:fixture-rest-only@127.0.0.1:{DB[target]}/guard_fixture",
         "-e","PGRST_DB_SCHEMAS=public","-e","PGRST_DB_ANON_ROLE=anon",
         "-e","PGRST_DB_PRE_REQUEST=public.fixture_claims","-e","PGRST_DB_POOL=4",
         "-e","PGRST_SERVER_HOST=127.0.0.1","-e",f"PGRST_SERVER_PORT={REST[target]}",
         "-e","PGRST_JWT_SECRET="+SECRET,IMAGE]
    REST_CONTAINERS[target]=sp.check_output(cmd,text=True,timeout=90).strip()
    for _ in range(60):
        try:
            if raw(target,"GET",path())[0]==200: return
        except (OSError, http.client.HTTPException): pass
        time.sleep(.5)
    raise Fenced("PostgREST not ready")

def stop_rest(target):
    container=REST_CONTAINERS.pop(target,None)
    if container:
        sp.run(["docker","rm","-f",container],check=True,stdout=sp.DEVNULL,timeout=15)

def token(role="authenticated",delay=False):
    def b64(x): return base64.urlsafe_b64encode(x).rstrip(b"=")
    msg=b".".join(b64(json.dumps(x,separators=(",",":")).encode()) for x in (
        {"alg":"HS256","typ":"JWT"},
        {"role":role,"sub":U1,"allowed_apps":APP+",miau-croche",
         "delay":"true" if delay else "false","exp":int(time.time())+600}))
    return (msg+b"."+b64(hmac.new(SECRET.encode(),msg,hashlib.sha256).digest())).decode()

def raw(target,method,url,payload=None,role="authenticated",delay=False):
    # Only this exact loopback endpoint. No proxy, redirects, retries or token logging.
    conn=http.client.HTTPConnection("127.0.0.1",REST[target],timeout=12)
    try:
        conn.request(method,url,None if payload is None else json.dumps(payload).encode(),
                     {"Authorization":"Bearer "+token(role,delay),"Content-Type":"application/json","Prefer":"return=representation"})
        res=conn.getresponse()
        return res.status,json.loads(res.read() or b"null")
    finally:
        conn.close()

def path(rev=None):
    return f"/miau_backups?user_id=eq.{U1}&app_id=eq.{APP}"+("" if rev is None else f"&revision=eq.{rev}")

def payload(version=2):
    return {"format":"miau-treino-backup","version":version,"data":{"history":[{"id":"synthetic","performedSets":[{"measured":True,"reps":0}]}]}}

def current(target):
    out=raw(target,"GET",path())
    assert out[0]==200 and len(out[1])==1
    return out[1][0]

def revise(target,lo,hi,fail=False):
    assert LOW<=lo<=hi<=2**53-1 and hi-lo+1==BLOCK
    sql(target,f"""
begin;
set local lock_timeout='2s';
set local statement_timeout='15s';
lock table public.miau_backups in share row exclusive mode;
alter sequence {SEQ} minvalue {lo} maxvalue {hi} start with {lo}
  restart with {lo} increment by 1 cache 1 no cycle;
update public.miau_backups set payload=payload where app_id='miau-treino';
{"select 1/0;" if fail else ""}
commit;
""")

def prove(target,lo,hi):
    meta=json.loads(sql(target,"select row_to_json(s)::text from "
        "(select start_value,min_value,max_value,increment_by,cache_size,cycle "
        "from pg_sequences where schemaname='miau_treino_backup_private' and sequencename='revision') s"))
    if meta!={"start_value":lo,"min_value":lo,"max_value":hi,"increment_by":1,"cache_size":1,"cycle":False}: return False
    return sql(target,f"""select (count(*)=count(distinct revision) and
      coalesce(bool_and(revision between {lo} and {hi}),true))::int
      from public.miau_backups where app_id='miau-treino'""")=="1"

def snapshot(target,file):
    with open(file,"wb") as out:
        sp.run(["docker","exec",assert_container(target),"pg_dump","-U","postgres",
                "-d","guard_fixture","--format=custom"],stdout=out,check=True,timeout=30)

def restore(target,file):
    with open(file,"rb") as source:
        sp.run(["docker","exec","-i",assert_container(target),"pg_restore","-U","postgres",
                "-d","guard_fixture","--clean","--if-exists","--no-owner","--exit-on-error","--single-transaction"],
               stdin=source,check=True,timeout=45)

def check_fenced_raw(target,rev):
    # The valid V2 body already succeeded on the open fixture with a matching
    # CAS. Probe the actual current row, not a stale revision or a downgrade.
    def snapshot_row():
        return json.loads(sql(target,f"select json_build_array(revision,payload)::text "
            f"from public.miau_backups where user_id='{U1}' and app_id='{APP}'"))
    before=snapshot_row()
    assert before==[rev,payload()], "fence probe requires the exact current V2 row"
    for role in ("authenticated","service_role"):
        for method,body in (("PATCH",{"payload":payload()}),("DELETE",None)):
            try:
                response=raw(target,method,path(rev),body,role=role)
            except (OSError,http.client.HTTPException):
                pass
            else:
                assert response[0]>=400, f"direct API {method} accepted after fence"
            assert snapshot_row()==before, f"direct API {role} {method} changed the fenced row"
    for role in LOGIN_ROLES:
        assert psql(target,"select 1",user=role,check=False).returncode!=0

def main():
    assert hashlib.sha256((GUARD/"fixture.sql").read_bytes()).hexdigest()=="d47911f56cf98d4789480260f302053fb1637314be2e5a005d9d4ce6d3473f62"
    assert hashlib.sha256((GUARD/"GUARD_CANDIDATE.sql").read_bytes()).hexdigest()=="96f5d632ad1bc2b1899d4ed7b1a112078dffc4929f2166f9aea61f551fb6f832"
    for target in DB:
        assert_container(target)
        init(target); fence_db(target)
    with tempfile.TemporaryDirectory(prefix="treino-disposable-fence-") as work:
        work=Path(work)
        ledger=Ledger(work/"external.sqlite",create=True)
        epoch=ledger.close_and_drain()
        barrier=threading.Barrier(2)
        def contender(_):
            barrier.wait()
            try: return ledger.reserve(epoch,LOW-1,"origin")
            except Fenced: return None
        with cf.ThreadPoolExecutor(max_workers=2) as pool:
            reservations=[v for v in pool.map(contender,[1,2]) if v]
        assert len(reservations)==1
        op,lo,hi=reservations[0]
        assert (lo,hi)==(LOW,FIRST_END)
        def install(_epoch,lower,upper):
            psql("origin",file=GUARD/"GUARD_CANDIDATE.sql")
            revise("origin",lower,upper)
        ledger.activate(epoch,op,"origin",install,lambda _,l,h:prove("origin",l,h))
        open_db("origin"); start_rest("origin")
        assert psql("origin", "set role authenticated; select 1", user="fixture_db_writer").stdout.strip()=="1"
        assert psql("origin", "set role service_role; select 1", user="fixture_service_writer").stdout.strip()=="1"
        def enter(target,e,method,url,data=None,role="authenticated",delay=False):
            return ledger.writer(target,e,lambda:raw(target,method,url,data,role,delay))
        old=current("origin")["revision"]
        result=enter("origin",epoch,"PATCH",path(old),{"payload":payload()})
        assert result[0]==200 and len(result[1])==1
        old=result[1][0]["revision"]
        snapshot("origin",work/"old.dump")
        aborted=int(sql("origin",f"begin; update public.miau_backups set payload=payload where user_id='{U1}' and app_id='{APP}' returning revision; rollback"))
        after=enter("origin",epoch,"PATCH",path(old),{"payload":payload()})[1][0]["revision"]
        assert after>aborted>old
        assert len(enter("origin",epoch,"DELETE",path(after))[1])==1
        newer=enter("origin",epoch,"POST","/miau_backups",{"user_id":U1,"app_id":APP,"payload":payload()})[1][0]["revision"]
        assert newer>after
        # A real PostgREST writer in progress holds the independent gate.
        close_entered=threading.Event()
        ordered={}
        original_connection=fencing.connection
        def measured_writer():
            def request():
                result=raw("origin","PATCH",path(newer),{"payload":payload()},"authenticated",True)
                # HTTP transaction has returned while the writer still holds the ledger lock.
                ordered["writer_response"]=time.monotonic_ns()
                return result
            return ledger.writer("origin",epoch,request)
        def observed_connection(path_):
            db=original_connection(path_)
            if threading.get_ident()==ordered.get("closing_thread"):
                # SQLite invokes the trace at execution of BEGIN IMMEDIATE,
                # including when its real write lock is contended.
                def trace(statement):
                    if statement.strip().upper()=="BEGIN IMMEDIATE":
                        ordered["close_begin"]=time.monotonic_ns()
                        close_entered.set()
                db.set_trace_callback(trace)
            return db
        def measured_close():
            ordered["closing_thread"]=threading.get_ident()
            result=ledger.close_and_drain()
            ordered["closed"]=time.monotonic_ns()
            return result
        with cf.ThreadPoolExecutor(max_workers=2) as pool:
            writer=pool.submit(measured_writer)
            for _ in range(50):
                if int(sql("origin","select count(*) from pg_stat_activity where usename='authenticator' and wait_event='PgSleep'"))>0:
                    break
                time.sleep(.04)
            else: raise AssertionError("did not observe actual PostgREST writer")
            # Instrument the close thread only, leaving actual Ledger behavior unchanged.
            # Wait for its BEGIN, not just scheduling of the future.
            fencing.connection=observed_connection
            try:
                close=pool.submit(measured_close)
                assert close_entered.wait(1), "close never entered BEGIN IMMEDIATE"
                assert int(sql("origin","select count(*) from pg_stat_activity where usename='authenticator' and wait_event='PgSleep'"))>0, "writer was not still in PostgreSQL when close began"
                assert "closed" not in ordered, "gate closed while HTTP writer in transit"
                last=writer.result(timeout=10)[1][0]["revision"]
                closed_epoch=close.result(timeout=10)
                assert ordered["close_begin"]<ordered["writer_response"]<=ordered["closed"], "close returned before writer completed"
            finally:
                fencing.connection=original_connection
            assert closed_epoch>epoch and last>newer
        # Before DB fencing, use a direct service session to show independent
        # fence must also terminate sessions, not just refuse gateway requests.
        direct_env=dict(PG_ENV,PGPORT="5432",PGUSER="fixture_service_writer",PGPASSWORD="fixture-rest-only")
        direct=sp.Popen(["psql","-X","-qAt","-v","ON_ERROR_STOP=1","-w","-c",
            f"begin; set role service_role; update public.miau_backups set payload=payload where user_id='{U1}' and app_id='{APP}'; select pg_sleep(20); commit"],
            env=direct_env,stdout=sp.DEVNULL,stderr=sp.DEVNULL)
        try:
            for _ in range(50):
                if int(sql("origin","select count(*) from pg_stat_activity where usename='fixture_service_writer' and wait_event='PgSleep'"))>0: break
                time.sleep(.04)
            else: raise AssertionError("direct session not observed")
            fence_db("origin"); fence_db("restore")
            assert direct.wait(timeout=10)!=0
        finally:
            if direct.poll() is None: direct.kill(); direct.wait()
        assert current_revision_sql("origin")==last
        check_fenced_raw("origin",last)
        stop_rest("origin")
        for role in ("authenticated","service_role"):
            for method,body in (("PATCH",{"payload":payload(1)}),("DELETE",None)):
                try: enter("origin",epoch,method,path(last),body,role=role)
                except Fenced: pass
                else: raise AssertionError(f"old gateway accepted {role} {method} on origin")
        restore("restore",work/"old.dump")
        assert sql("restore","select count(*) from pg_roles where rolname in "
                   "('authenticator','fixture_db_writer','fixture_service_writer') and rolcanlogin")=="0", \
            "pg_restore reopened login on fenced writer role"
        for role in LOGIN_ROLES:
            assert psql("restore","select 1",user=role,check=False).returncode!=0, \
                f"pg_restore reopened DB access for {role}"
        fence_db("restore")
        assert current_revision_sql("restore")==old
        # Ledger remains independent of restored database; sacrifice failed block.
        bad_op,bad_lo,bad_hi=ledger.reserve(closed_epoch,FIRST_END,"restore")
        try:
            ledger.activate(closed_epoch,bad_op,"restore",
                lambda _,l,h:revise("restore",l,h,fail=True),lambda _,l,h:prove("restore",l,h))
        except sp.CalledProcessError: pass
        else: raise AssertionError("simulated DDL did not fail")
        assert current_revision_sql("restore")==old
        ledger=Ledger(work/"external.sqlite")
        assert ledger.state()[:3]==(closed_epoch,bad_hi,1)
        try:
            ledger.activate(closed_epoch,bad_op,"restore",
                lambda _,l,h:revise("restore",l,h),lambda _,l,h:prove("restore",l,h))
        except Fenced: pass
        else: raise AssertionError("failed range reused")
        next_epoch=ledger.close_and_drain()
        op,lo,hi=ledger.reserve(next_epoch,bad_hi,"restore")
        assert lo==bad_hi+1>last
        payload_before=sql("restore","select json_agg(json_build_array(user_id,app_id,payload) order by user_id,app_id)::text from public.miau_backups")
        ledger.activate(next_epoch,op,"restore",lambda _,l,h:revise("restore",l,h),lambda _,l,h:prove("restore",l,h))
        assert sql("restore","select json_agg(json_build_array(user_id,app_id,payload) order by user_id,app_id)::text from public.miau_backups")==payload_before
        open_db("restore"); start_rest("restore")
        check_fenced_raw("origin",last)
        restored=current("restore")
        assert lo<=restored["revision"]<=hi and restored["payload"]==payload()
        for role in ("authenticated","service_role"):
            for method,body in (("PATCH",{"payload":payload(1)}),("DELETE",None)):
                try: enter("restore",epoch,method,path(restored["revision"]),body,role=role)
                except Fenced: pass
                else: raise AssertionError(f"old gateway accepted {role} {method} on restore")
        for stale in (old,aborted,after,newer,last,bad_lo,bad_hi):
            for role in ("authenticated","service_role"):
                assert enter("restore",next_epoch,"PATCH",path(stale),{"payload":payload(1)},role)==(200,[])
                assert enter("restore",next_epoch,"DELETE",path(stale),role=role)==(200,[])
        code,err=enter("restore",next_epoch,"PATCH",path(restored["revision"]),{"payload":payload(1)})
        assert code>=400 and err["code"]=="23514"
        assert current("restore")==restored
        assert sql("restore","select revision from public.miau_backups where app_id='miau-croche'")=="1"
        # Test explicitly shows superuser bypass outside gate, not a guarantee against admin.
        assert sql("origin","select current_user")=="postgres"
        print("PASS: two actual PG17/PostgREST fixtures, durable reservation, rollback, old restore, drain, API/raw DB/service role fence; privileged admin outside threat model")

def current_revision_sql(target):
    return int(sql(target,f"select revision from public.miau_backups where user_id='{U1}' and app_id='{APP}'"))

if __name__=="__main__":
    try: main()
    finally:
        for target in list(REST_CONTAINERS): stop_rest(target)
