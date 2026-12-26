"""Synthetic-only exact-once V1 -> V2 copy contract on disposable PG17."""
import concurrent.futures as cf
import json
import os
from pathlib import Path
import re
import subprocess as sp
import time

HERE = Path(__file__).resolve().parent
FIXTURE = HERE.parent / 'treino-181-v2-guard' / 'fixture.sql'
ISOLATION = HERE.parent / 'treino-183-isolated-v2' / 'ISOLATION_CANDIDATE.sql'
CONTAINER = os.environ['FIXTURE_PG_CONTAINER']
assert re.fullmatch(r'[0-9a-f]{64}', CONTAINER)
info = json.loads(sp.check_output(['docker', 'inspect', CONTAINER], text=True, timeout=10))[0]
assert info['Config']['Image'] == 'postgres:17'
assert 'POSTGRES_DB=guard_fixture' in info['Config']['Env']
assert not info['HostConfig']['PortBindings']
PSQL = ['docker', 'exec', '-i', CONTAINER, 'psql', '-X', '-qAt', '-v',
        'ON_ERROR_STOP=1', '-v', 'VERBOSITY=verbose', '-U', 'postgres', '-d', 'guard_fixture']

def psql(query, check=True):
    return sp.run(PSQL, input=query, text=True, capture_output=True, check=check, timeout=30)

def sql(query):
    return psql(query).stdout.strip()

def literal(value):
    return "'" + str(value).replace("'", "''") + "'"

def j(value):
    return literal(json.dumps(value, ensure_ascii=False, separators=(',', ':'))) + '::jsonb'

U = lambda n: f'{n:08d}-{n:04d}-{n:04d}-{n:04d}-{n:012d}'
U1 = '11111111-1111-1111-1111-111111111111'
U2 = '22222222-2222-2222-2222-222222222222'
U3, U4, U5, U6, U7 = [U(n) for n in range(3, 8)]
V1 = 'public.miau_backups'
V2 = 'public.miau_treino_backups_v2'
RECEIPT = 'miau_treino_lane_candidate.import_receipt'

def owner(uid, query, apps='miau-treino', check=True, name='fixture-import'):
    return psql(f"""begin;
set local role authenticated;
set local request.jwt.claim.sub = {literal(uid)};
set local test.allowed_apps = {literal(apps)};
set local application_name = {literal(name)};
{query}
commit;""", check=check)

def snapshot(table, uid):
    assert table in (V1, V2, RECEIPT)
    app = " and app_id='miau-treino'" if table == V1 else ''
    return json.loads(sql(f"select coalesce(jsonb_agg(to_jsonb(b)),'[]'::jsonb) from {table} b "
                          f"where user_id={literal(uid)}{app}"))

def source(uid):
    [row] = snapshot(V1, uid)
    return row

def envelope(uid):
    return {'format':'miau-treino-backup','version':1,
            'data':{'version':1,'workouts':[],'history':[{
                'id':'legacy-' + uid, 'name':"Treino d'água", 'date':'2026-12-25T00:00:00.000Z', 'minutes':25,
                'performedSets':[{'exerciseId':'leg-press','name':'Leg press','focus':'pernas',
                                  'ordinal':1,'timed':False,'weight':12.5,'reps':8}], 'unknownLegacyMetadata':{'field':'preserved'},
            }], 'monthlyAmount':0},
            'namePrompted':True,'automaticUpdatesEnabled':False,'userName':'synthetic'}

def promoted(payload):
    return {**payload, 'version':2}

def rpc(row, confirm=True):
    return (f"select public.treino_import_v1_once({row['revision']}, "
            f"{literal(row['updated_at'])}::timestamptz, {j(row['payload'])}, "
            f"{str(confirm).lower()});")

def assert_failure(result, code):
    assert result.returncode != 0 and code in result.stderr, (code, result.returncode)
    return result

def assert_empty(uid):
    assert snapshot(V2, uid) == [] and snapshot(RECEIPT, uid) == []

def assert_imported(uid, before, result):
    [row] = snapshot(V2, uid)
    [receipt] = snapshot(RECEIPT, uid)
    assert result == {'status':'imported','initial_revision':row['revision']}
    assert receipt['kind']=='imported' and receipt['initial_revision']==row['revision']
    assert receipt['source_revision']==before['revision']
    assert receipt['source_updated_at']==before['updated_at']
    assert receipt['source_digest'].startswith('\\x') and len(receipt['source_digest'])==66
    assert row['payload']==promoted(before['payload'])
    assert snapshot(V1, uid)==[before]
    return row, receipt

def lock_and_race(lock_sql, tasks):
    """Real independent PG sessions; prove contenders waited before release."""
    locker = sp.Popen(PSQL, stdin=sp.PIPE, stdout=sp.PIPE, stderr=sp.PIPE,
                      text=True, bufsize=1)
    readers = cf.ThreadPoolExecutor(max_workers=1)
    workers = cf.ThreadPoolExecutor(max_workers=len(tasks))
    try:
        locker.stdin.write('begin; select pg_backend_pid();\n' + lock_sql + '\nselect 42;\n')
        locker.stdin.flush()
        def read_lock():
            pid = int(locker.stdout.readline().strip())
            while True:
                line = locker.stdout.readline()
                assert line, 'fixture locker ended'
                if line.strip() == '42':
                    return pid
        pid = readers.submit(read_lock).result(timeout=8)
        futures = [workers.submit(task) for task in tasks]
        deadline = time.monotonic() + 12
        while True:
            waiting = sql("select count(*) from pg_stat_activity where application_name like "
                "'fixture-import-wait-%' and wait_event_type='Lock' and "
                "cardinality(pg_blocking_pids(pid))>0")
            blocked = sql("select count(*) from pg_stat_activity where application_name like "
                f"'fixture-import-wait-%' and {pid}=any(pg_blocking_pids(pid))")
            if int(waiting) == len(tasks) and int(blocked) >= 1:
                break
            assert time.monotonic() < deadline, 'contenders did not reach the lock'
            time.sleep(.05)
        locker.stdin.write('commit;\n\\q\n')
        locker.stdin.flush()
        assert locker.wait(timeout=5) == 0
        return [f.result(timeout=15) for f in futures]
    finally:
        if locker.poll() is None:
            locker.kill()
            locker.wait(timeout=3)
        readers.shutdown(wait=True)
        workers.shutdown(wait=True)

def advisory(uid):
    return ("select pg_catalog.pg_advisory_xact_lock("
            f"pg_catalog.hashtextextended('miau-treino-import-v1:' || {literal(uid)}, 20261225));")

assert int(sql('show server_version_num;')) // 10000 == 17
sql(FIXTURE.read_text())
sql(ISOLATION.read_text())
for uid in (U3, U4, U5, U6, U7):
    sql(f"insert into auth.users values ({literal(uid)});")
for uid in (U1, U2, U3, U4, U5, U6, U7):
    sql(f"delete from {V1} where user_id={literal(uid)} and app_id='miau-treino'; "
        f"insert into {V1}(user_id,app_id,payload) values ({literal(uid)},'miau-treino',{j(envelope(uid))});")

# A preexisting V2 row is marked (fail closed) when installing the fixture.
sql(f"insert into {V2}(user_id,payload) values ({literal(U7)},{j(promoted(envelope(U7)))});")
sql((HERE / 'IMPORT_ONCE_CANDIDATE.sql').read_text())
[prior_receipt] = snapshot(RECEIPT, U7)
assert prior_receipt['kind'] == 'created'
assert_failure(owner(U7, rpc(source(U7)), check=False), '23505')
owner(U7, f"delete from {V2} where user_id={literal(U7)};")
assert snapshot(RECEIPT, U7) == [prior_receipt]
assert_failure(owner(U7, rpc(source(U7)), check=False), '23505')

# Explicit confirmation and caller scope. Caller cannot access/tamper receipt.
before = source(U1)
baseline_u2 = source(U2)
assert_failure(owner(U1, rpc(before, False), check=False), '22023')
assert_failure(owner(U1, rpc(before), apps='miau-croche', check=False), '42501')
assert_failure(owner(U2, rpc(before), check=False), '40001')
assert_failure(psql('set role anon; ' + rpc(before), check=False), '42501')
assert_failure(psql('set role service_role; ' + rpc(before), check=False), '42501')
for query in (f'select * from {RECEIPT};',
              f"delete from {RECEIPT} where user_id={literal(U1)};",
              f"update {RECEIPT} set kind='created';",
              f"insert into {RECEIPT}(user_id,kind,initial_revision) values "
              f"({literal(U1)},'created',pg_catalog.gen_random_uuid());"):
    assert_failure(owner(U1, query, check=False), '42501')
assert_failure(owner(U1, f"insert into {V2}(user_id,payload) values "
    f"({literal(U2)},{j(promoted(before['payload']))});", check=False), '42501')
assert_failure(owner(U2, f"insert into {V2}(user_id,payload) values "
    f"({literal(U2)},{j(promoted(envelope(U2)))});", apps='miau-croche', check=False), '42501')
assert_empty(U1)
assert_empty(U2)

# CAS rejects either stale revision or altered JSON, including nested local draft.
for changed in ({**before, 'revision':before['revision']+1},
                {**before, 'payload':{**before['payload'], 'userName':'altered'}},
                {**before, 'updated_at':'2024-01-01T00:00:00Z'}):
    assert_failure(owner(U1, rpc(changed), check=False), '40001')
bad = {**before, 'payload':{**before['payload'],'data':{
    **before['payload']['data'], 'setDrafts':[]}}}
assert_failure(owner(U1, rpc(bad), check=False), '22023')
assert_empty(U1)

# Two proven waiting sessions for the exact same import. One committed creation.
a,b = lock_and_race(advisory(U1), [
    lambda: owner(U1, rpc(before), name='fixture-import-wait-a'),
    lambda: owner(U1, rpc(before), name='fixture-import-wait-b'),
])
results = [json.loads(z.stdout) for z in (a,b)]
assert sorted(r['status'] for r in results) == ['already_imported','imported']
winner = next(r for r in results if r['status']=='imported')
assert all(r['initial_revision']==winner['initial_revision'] for r in results)
saved, receipt = assert_imported(U1, before, winner)
assert snapshot(V1, U2)==[baseline_u2] and snapshot(V2, U2)==[] and snapshot(RECEIPT, U2)==[]
print('PASS: scoped immutable receipt and one exact transactional copy across two waiting sessions')

# Old client can change/delete/recreate legacy, but the initial receipt and V2
# survive. A V2 deletion does not authorize reimport, even when replaying original.
owner(U1, f"update {V1} set payload={j({**before['payload'],'userName':'changed legacy'})} "
          f"where user_id={literal(U1)} and app_id='miau-treino'; "
          f"delete from {V1} where user_id={literal(U1)} and app_id='miau-treino'; "
          f"insert into {V1}(user_id,app_id,payload) values ({literal(U1)},'miau-treino',{j(before['payload'])});")
assert snapshot(V2,U1)==[saved] and snapshot(RECEIPT,U1)==[receipt]
assert_failure(owner(U1,rpc(source(U1)),check=False),'23505')
owner(U1, f"delete from {V2} where user_id={literal(U1)};")
replay = json.loads(owner(U1, rpc(before)).stdout)
assert replay == {'status':'already_imported','initial_revision':saved['revision']}
assert snapshot(V2,U1)==[] and snapshot(RECEIPT,U1)==[receipt]
owner(U1, f"insert into {V2}(user_id,payload) values ({literal(U1)},{j(promoted(before['payload']))});")
assert snapshot(RECEIPT,U1)==[receipt]
assert snapshot(V2,U1)[0]['revision'] != saved['revision']
print('PASS: delete/recreate never revives import or rewrites prior receipt')

# V1 writer already holding its row lock wins; importer sees changed revision
# and refuses instead of copying stale consent.
v3=source(U3)
changed={**v3['payload'],'userName':'writer won'}
result, = lock_and_race(
    f"update {V1} set payload={j(changed)} where user_id={literal(U3)} and app_id='miau-treino';",
    [lambda: owner(U3,rpc(v3),check=False,name='fixture-import-wait-legacy')])
assert_failure(result,'40001')
assert source(U3)['payload']==changed
assert_empty(U3)
print('PASS: blocked V1 CAS rereads after committed writer')

# Direct V2 creation races the import. They serialize before the unique key;
# either wins, never two receipts/copies. If direct wins, import remains closed.
v4=source(U4)
direct = {**promoted(v4['payload']), 'userName':'new direct history'}
i,d = lock_and_race(advisory(U4), [
    lambda: owner(U4,rpc(v4),check=False,name='fixture-import-wait-import'),
    lambda: owner(U4,f"insert into {V2}(user_id,payload) values ({literal(U4)},{j(direct)});",
                  check=False,name='fixture-import-wait-direct'),
])
assert sorted([i.returncode==0,d.returncode==0])==[False,True]
[r4]=snapshot(RECEIPT,U4)
[row4]=snapshot(V2,U4)
assert r4['initial_revision']==row4['revision']
if i.returncode==0:
    assert_failure(d,'23505')
    assert_imported(U4,v4,json.loads(i.stdout))
else:
    assert_failure(i,'23505')
    assert r4['kind']=='created' and row4['payload']==direct
assert source(U4)==v4

# Inject failure specifically after V2 INSERT, during receipt promotion.
v5=source(U5)
sql(f"alter table {RECEIPT} add constraint fixture_abort check "
    f"(user_id <> {literal(U5)} or kind <> 'imported');")
assert_failure(owner(U5,rpc(v5),check=False),'23514')
assert_empty(U5)
assert source(U5)==v5
sql(f'alter table {RECEIPT} drop constraint fixture_abort;')
assert_imported(U5,v5,json.loads(owner(U5,rpc(v5)).stdout))
print('PASS: direct/create race and injected post-insert receipt failure roll back both writes')

# Explicit normal account deletion cascades as existing data policy; no client
# can perform independent receipt deletion, and database rollback is NOT solved.
v6=source(U6)
assert_imported(U6,v6,json.loads(owner(U6,rpc(v6)).stdout))
sql(f"delete from auth.users where id={literal(U6)};")
assert snapshot(V1,U6)==[] and snapshot(V2,U6)==[] and snapshot(RECEIPT,U6)==[]
print('LIMITATION: account removal/dump rollback removes receipt; no external restore ledger or hosted auth proof')
