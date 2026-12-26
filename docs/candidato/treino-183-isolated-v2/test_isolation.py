"""New table isolation hypothesis on real disposable PG17, no production DSN."""
import json
import os
from pathlib import Path
import re
import subprocess as sp

HERE = Path(__file__).resolve().parent
FIXTURE = HERE.parent / "treino-181-v2-guard" / "fixture.sql"
CONTAINER = os.environ["FIXTURE_PG_CONTAINER"]
DB = "guard_fixture"
PRE = "guard_pre_v2"
RESTORED = "guard_restored_v2"
U1 = "11111111-1111-1111-1111-111111111111"
U2 = "22222222-2222-2222-2222-222222222222"
LEGACY = "public.miau_backups"
V2 = "public.miau_treino_backups_v2"
assert re.fullmatch(r"[0-9a-f]{64}", CONTAINER)
info = json.loads(sp.check_output(["docker", "inspect", CONTAINER], text=True, timeout=10))[0]
assert info["Config"]["Image"] == "postgres:17"
assert "POSTGRES_DB=guard_fixture" in info["Config"]["Env"]
# No exposed TCP ports, credentials, or caller-provided DSN.
def run(args, data=None, check=True):
    return sp.run(["docker", "exec", "-i", CONTAINER, *args], input=data,
                  text=True, capture_output=True, timeout=30, check=check)

def psql(db, query, check=True):
    assert db in (DB, PRE, RESTORED)
    return run(["psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1", "-U",
                "postgres", "-d", db], query, check=check)

def sql(db, query):
    return psql(db, query).stdout.strip()

def owner(db, query, uid=U1, apps="miau-treino", check=True):
    return psql(db, f"""begin;
set local role authenticated;
set local request.jwt.claim.sub = '{uid}';
set local test.allowed_apps = '{apps}';
{query}
commit;""", check=check)

def snapshot(target):
    assert target in (PRE, RESTORED)
    dump = run(["pg_dump", "-U", "postgres", "-d", DB]).stdout
    sql(DB, f"create database {target};")
    psql(target, dump)

def legacy_turn(db):
    # SQL equivalents of the existing client's fixed /miau_backups route
    # and (user_id, app_id, revision) CAS. No access to the V2 table.
    rev = owner(db, f"select revision from {LEGACY} where app_id='miau-treino';").stdout.strip()
    updated = owner(db, f"""update {LEGACY}
set payload='{{"format":"miau-treino-backup","version":1,"data":{{"history":[]}}}}'
where app_id='miau-treino' and user_id='{U1}' and revision={int(rev)}
returning revision;""").stdout.strip()
    assert int(updated) == int(rev) + 1
    owner(db, f"""delete from {LEGACY}
where user_id='{U1}' and app_id='miau-treino' and revision={int(updated)};
insert into {LEGACY}(user_id, app_id, payload)
values ('{U1}','miau-treino','{{"version":1,"data":{{"history":[]}}}}');""")

def read_v2(db):
    return owner(db, f"select revision::text || ':' || payload::text from {V2};").stdout.strip()

assert int(sql(DB, "show server_version_num;")) // 10000 == 17
sql(DB, FIXTURE.read_text())
snapshot(PRE)
assert sql(PRE, f"select to_regclass('{V2}') is null;") == "t"
legacy_turn(PRE)
assert sql(PRE, f"select to_regclass('{V2}') is null;") == "t"
print("PASS: restored pre-V2 database remains legacy-only; modern route must fail closed")

sql(DB, (HERE / "ISOLATION_CANDIDATE.sql").read_text())
payload = '{"format":"miau-treino-backup","version":2,"data":{"history":[{"id":"fixture-session","performedSets":[{"load":12.5,"reps":8}]}]}}'
rev = owner(DB, f"insert into {V2}(user_id,payload) values ('{U1}','{payload}') returning revision;").stdout.strip()
assert re.fullmatch(r"[0-9a-f-]{36}", rev)
initial = read_v2(DB)
assert "12.5" in initial
legacy_turn(DB)
assert read_v2(DB) == initial
print("PASS: old route update, delete, recreate cannot mutate V2")

assert owner(DB, f"select count(*) from {V2};", uid=U2).stdout.strip() == "0"
assert owner(DB, f"update {V2} set payload='{payload}' returning revision;", uid=U2).stdout.strip() == ""
assert owner(DB, f"delete from {V2} returning revision;", uid=U2).stdout.strip() == ""
assert owner(DB, f"select count(*) from {V2};", apps="miau-croche").stdout.strip() == "0"
assert owner(DB, f"insert into {V2}(user_id,payload) values ('{U2}','{payload}');", check=False).returncode != 0
assert psql(DB, f"set role anon; select * from {V2};", check=False).returncode != 0
assert read_v2(DB) == initial
print("PASS: another owner, unrelated app and anonymous role cannot access V2")

changed = owner(DB, f"update {V2} set payload='{payload}' where revision='{rev}' returning revision;").stdout.strip()
assert changed and changed != rev
assert owner(DB, f"update {V2} set payload='{payload}' where revision='{rev}' returning revision;").stdout.strip() == ""
assert owner(DB, f"update {V2} set payload='{{\"version\":1}}' where revision='{changed}';", check=False).returncode != 0
before_restore = read_v2(DB)
snapshot(RESTORED)
assert read_v2(RESTORED) == before_restore
legacy_turn(RESTORED)
assert read_v2(RESTORED) == before_restore
assert sql(RESTORED, f"select count(*) from {LEGACY} where app_id='miau-croche';") == "1"
print("PASS: normal CAS rejects stale revision/downgrade; actual PG dump/restore preserves isolated V2 from old route")
print("LIMITATION: prior snapshots may restore older V2 revisions; modern stale clients and hosted OAuth route remain unproven")
