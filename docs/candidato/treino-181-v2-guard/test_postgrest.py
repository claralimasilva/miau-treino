"""Synthetic-only PG17 and PostgREST test; requires disposable CI service."""
import base64
import concurrent.futures as cf
import hashlib
import http.client
import hmac
import json
import os
from pathlib import Path
import secrets
import subprocess as sp
import tempfile
import time
import urllib.error
import urllib.request

U1 = '11111111-1111-1111-1111-111111111111'
U2 = '22222222-2222-2222-2222-222222222222'
APP = 'miau-treino'
BASE = 'http://127.0.0.1:3000'
SEQ = 'miau_treino_backup_private.revision'
BLOCK = 1_000_000_000
FIRST = 2**52
FIRST_END = FIRST + BLOCK - 1
JS_MAX = 2**53 - 1
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
JWT_SECRET = secrets.token_hex(32)
IMAGE = ('ghcr.io/postgrest/postgrest:v16.8@'
         'sha256:5098cf05ce4a0fbbccff855f8d3c05238187db1698267e5d8af0281e24533337')
PSQL = ['psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1']
assert (os.environ.get('PGHOST'), os.environ.get('PGDATABASE'),
        os.environ.get('PGUSER'), os.environ.get('PGPASSWORD')) == (
        '127.0.0.1', 'guard_fixture', 'postgres', 'fixture-only')


def sql(query):
    return sp.check_output(PSQL + ['-c', query], text=True, timeout=15).strip()


def b64(value):
    return base64.urlsafe_b64encode(value).rstrip(b'=')


def jwt(owner, apps=APP + ',miau-croche', role='authenticated'):
    msg = b'.'.join(b64(json.dumps(x, separators=(',', ':')).encode()) for x in (
        {'alg': 'HS256', 'typ': 'JWT'},
        {'role': role, 'sub': owner, 'allowed_apps': apps,
         'exp': int(time.time()) + 600}))
    return (msg + b'.' + b64(hmac.new(JWT_SECRET.encode(), msg,
                                      hashlib.sha256).digest())).decode()


def call(method, path, payload=None, owner=U1, apps=APP + ',miau-croche',
         role='authenticated'):
    req = urllib.request.Request(BASE + path, method=method,
        data=None if payload is None else json.dumps(payload).encode(),
        headers={'Authorization': 'Bearer ' + jwt(owner, apps, role),
                 'Content-Type': 'application/json',
                 'Prefer': 'return=representation'})
    try:
        with OPENER.open(req, timeout=15) as response:
            return response.status, json.loads(response.read() or b'null')
    except urllib.error.HTTPError as err:
        return err.code, json.loads(err.read() or b'null')


def path(revision=None, owner=U1, app=APP):
    return ('/miau_backups?user_id=eq.' + owner + '&app_id=eq.' + app +
            ('' if revision is None else '&revision=eq.' + str(revision)))


def backup(version, history=None):
    return {'format': 'miau-treino-backup', 'version': version,
            'data': {'history': [] if history is None else history}}


def patch(revision, version, history=None):
    return call('PATCH', path(revision), {'payload': backup(version, history)})


def row(owner=U1, app=APP):
    code, rows = call('GET', path(owner=owner, app=app), owner=owner)
    assert code == 200 and len(rows) == 1, (code, 'expected one row')
    return rows[0]


def rev(result):
    code, rows = result
    assert code in (200, 201) and len(rows) == 1, (code, 'one winner expected')
    n = rows[0]['revision']
    assert type(n) is int and 2**52 <= n <= 2**53 - 1
    return n


def run_backup_clients(revision):
    assert len(call('DELETE', path(revision))[1]) == 1
    Path(os.environ['BACKUP_COMPAT_DIR']).mkdir(parents=True, exist_ok=True)
    workspace = Path(os.environ['BACKUP_COMPAT_CLIENTS'])
    for checkout, phase in (
        ('compat-v1', 'legacy-write'),
        ('compat-v2', 'modern-upgrade'),
        ('compat-v1', 'legacy-read'),
        ('compat-v2', 'modern-recreate'),
    ):
        env = dict(os.environ, BACKUP_COMPAT_PHASE=phase, BACKUP_COMPAT_JWT=jwt(U1))
        sp.run(['flutter', 'test', '--no-pub', 'test/backup_compat_test.dart'],
               cwd=workspace / checkout, env=env, check=True, timeout=150)
    return row()['revision']


def run_browser_clients(revision):
    # Preflight the exact disposable endpoint without a redirect-capable client.
    origin = 'http://localhost:9876'
    connection = http.client.HTTPConnection('127.0.0.1', 3000, timeout=5)
    try:
        connection.request('OPTIONS', '/miau_backups', headers={
            'Origin': origin,
            'Access-Control-Request-Method': 'PATCH',
            'Access-Control-Request-Headers': 'authorization,content-type,prefer',
        })
        response = connection.getresponse()
        assert response.status in (200, 204)
        assert response.getheader('Access-Control-Allow-Origin') in ('*', origin)
        assert 'PATCH' in response.getheader('Access-Control-Allow-Methods', '')
        allowed = {v.strip().lower() for v in
                   response.getheader('Access-Control-Allow-Headers', '').split(',')}
        assert {'authorization', 'content-type', 'prefer'} <= allowed
        response.read()
    finally:
        connection.close()
    print('PASS: loopback PostgREST CORS preflight')

    assert len(call('DELETE', path(revision))[1]) == 1
    workspace = Path(os.environ['BACKUP_COMPAT_CLIENTS'])
    directory = Path(os.environ['BACKUP_COMPAT_DIR'])
    old_revision = None
    current = None
    for checkout, phase, version in (
        ('compat-v1', 'legacy-write', 1),
        ('compat-v2', 'modern-upgrade', 2),
        ('compat-v1', 'legacy-read', 1),
        ('compat-v2', 'modern-recreate', 2),
    ):
        payload = (directory / f'v{version}.json').read_bytes()
        expected_new = int(sql(
            "select last_value from miau_treino_backup_private.revision")) + 1
        defines = {
            'BACKUP_BROWSER_PHASE': phase,
            'BACKUP_BROWSER_JWT': jwt(U1),
            'BACKUP_BROWSER_PAYLOAD': base64.b64encode(payload).decode(),
            'BACKUP_BROWSER_OLD': str(old_revision or 0),
            'BACKUP_BROWSER_CURRENT': str(current or 0),
            'BACKUP_BROWSER_NEXT': str(expected_new),
        }
        # The one-use synthetic JWT and payload never appear in CLI arguments
        # or a failed subprocess traceback. The compiler reads a private file.
        with tempfile.NamedTemporaryFile(
                mode='w', suffix='.json', dir=directory, encoding='utf-8') as config:
            json.dump(defines, config)
            config.flush()
            sp.run(['flutter', 'test', '--no-pub', '--platform', 'chrome',
                    '--dart-define-from-file=' + config.name,
                    'test/backup_browser_test.dart'],
                   cwd=workspace / checkout, check=True, timeout=180)
        saved = row()
        if phase != 'legacy-read':
            assert saved['revision'] == expected_new > 2**52
            assert saved['payload'] == json.loads(payload)
            current = expected_new
            if phase == 'legacy-write':
                old_revision = current
        else:
            assert saved['revision'] == current
            assert saved['payload'] == json.loads((directory / 'v2.json').read_bytes())
    print('PASS: Chromium V1/V2 real backup methods and exact revisions above 2**52')
    return current


def check_client_payloads(revision):
    directory = Path(os.environ['BACKUP_COMPAT_DIR'])
    legacy = json.loads((directory / 'v1.json').read_text(encoding='utf-8'))
    modern = json.loads((directory / 'v2.json').read_text(encoding='utf-8'))
    assert legacy['version'] == 1 and modern['version'] == 2
    [legacy_record] = legacy['data']['history']
    modern_record, carried_record = modern['data']['history']
    assert carried_record == legacy_record
    measured, unmeasured = modern_record['performedSets']
    assert (measured['weight'], measured['reps'], measured['measured']) == (17.5, 0, True)
    assert 'weight' not in unmeasured and 'reps' not in unmeasured

    # Start a fresh V1 history after the original synthetic V2 cases.
    assert len(call('DELETE', path(revision))[1]) == 1
    legacy_revision = rev(call('POST', '/miau_backups', {
        'user_id': U1, 'app_id': APP, 'payload': legacy}))
    assert row()['payload'] == legacy
    modern_revision = rev(call('PATCH', path(legacy_revision), {'payload': modern}))
    assert modern_revision > legacy_revision
    saved = row()
    assert saved['revision'] == modern_revision and saved['payload'] == modern

    assert call('PATCH', path(legacy_revision), {'payload': legacy}) == (200, [])
    code, err = call('PATCH', path(modern_revision), {'payload': legacy})
    assert code >= 400 and err['code'] == '23514'
    assert call('DELETE', path(legacy_revision)) == (200, [])
    code, err = call('POST', '/miau_backups', {
        'user_id': U1, 'app_id': APP, 'payload': legacy})
    assert code == 409 and err['code'] == '23505'
    assert row() == saved

    # An explicit delete with the current revision is allowed. After an
    # explicit recreate, even the last valid V2 revision is stale.
    assert call('DELETE', path(modern_revision)) == (200, [saved])
    recreated = rev(call('POST', '/miau_backups', {
        'user_id': U1, 'app_id': APP, 'payload': modern}))
    assert recreated > modern_revision
    assert call('DELETE', path(modern_revision)) == (200, [])
    assert call('PATCH', path(modern_revision), {'payload': legacy}) == (200, [])
    assert row()['revision'] == recreated and row()['payload'] == modern
    print('PASS: client-generated V1/V2 payloads, downgrade and stale delete/recreate')
    return recreated


def treino_snapshot():
    # Only synthetic fixture rows; keep the snapshot outside the disposable DB.
    return json.loads(sql(
        "select coalesce(jsonb_agg(to_jsonb(b) order by user_id),'[]'::jsonb) "
        "from public.miau_backups b where app_id='miau-treino'"))


def sequence_snapshot():
    return json.loads(sql(
        f"select jsonb_build_object('last_value',last_value,'is_called',is_called) from {SEQ}"))


def assert_sequence_range(lo, hi):
    assert json.loads(sql(
        "select jsonb_build_array(seqmin,seqmax,seqstart,seqincrement,seqcache,seqcycle) "
        f"from pg_catalog.pg_sequence where seqrelid='{SEQ}'::regclass"
    )) == [lo, hi, lo, 1, 1, False]


def reserve_fixture_range(ledger, expected_upper):
    # A model of external reservation order, NOT a durable ledger or fencing
    # implementation. In production each reservation must be durable/CAS before
    # any SQL uses it; absence/staleness/uncertainty must leave writers closed.
    if not ledger or ledger[-1] != expected_upper:
        raise ValueError('missing or stale external reservation')
    lower = expected_upper + 1
    upper = lower + BLOCK - 1
    if lower < FIRST or upper > JS_MAX:
        raise ValueError('no disjoint full JS-safe block remains')
    ledger.append(upper)
    return lower, upper


def restore_fixture_snapshot(rows, sequence):
    # TEST ONLY: simulate restoring older backup rows and sequence state.
    # PostgREST is stopped; never disable triggers/reset a real live sequence.
    serialized = json.dumps(rows).replace("'", "''")
    last = sequence['last_value']
    called = 'true' if sequence['is_called'] else 'false'
    assert FIRST <= last <= FIRST_END
    sql("begin; lock table public.miau_backups in share row exclusive mode; "
        "alter table public.miau_backups disable trigger miau_backup_revision; "
        "alter table public.miau_backups disable trigger zz_miau_treino_guard_backup_revision; "
        "delete from public.miau_backups where app_id='miau-treino'; "
        "insert into public.miau_backups(user_id,app_id,revision,payload,updated_at) "
        "select user_id,app_id,revision,payload,updated_at from "
        f"jsonb_populate_recordset(null::public.miau_backups,'{serialized}'::jsonb); "
        "alter table public.miau_backups enable trigger miau_backup_revision; "
        "alter table public.miau_backups enable trigger zz_miau_treino_guard_backup_revision; "
        f"select setval('{SEQ}',{last},{called}); commit;")
    assert treino_snapshot() == rows
    assert sequence_snapshot() == sequence


def reissue_restored_revisions(lower, upper):
    # A previously reserved new block; writer isolation and external proof
    # are preconditions, not inferred from the restored DB.
    assert upper - lower + 1 == BLOCK and FIRST < lower <= upper <= JS_MAX
    sql("begin; lock table public.miau_backups in share row exclusive mode; "
        f"alter sequence {SEQ} minvalue {lower} maxvalue {upper} "
        f"start with {lower} restart with {lower} increment by 1 cache 1 no cycle; "
        "update public.miau_backups set payload=payload where app_id='miau-treino'; commit;")
    assert_sequence_range(lower, upper)


def wait_for(predicate, seconds=5):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(.05)
    raise AssertionError('timed out waiting for explicit readiness/lock proof')


def race(first, second):
    # Hold the exact row in a third connection until both REST transactions
    # have reached PG and are waiting on its lock (not just started threads).
    locker = sp.Popen(PSQL, stdin=sp.PIPE, stdout=sp.PIPE,
                      stderr=sp.DEVNULL, text=True, bufsize=1)
    def send(statement):
        locker.stdin.write(statement + '\n')
        locker.stdin.flush()
    futures = []
    pool = cf.ThreadPoolExecutor(max_workers=2)
    reader = cf.ThreadPoolExecutor(max_workers=1)
    try:
        send("begin; select pg_backend_pid(); select 1 from public.miau_backups "
             "where user_id='" + U1 + "' and app_id='miau-treino' for update;")
        def read_lock():
            return int(locker.stdout.readline().strip()), locker.stdout.readline().strip()
        pid, locked_row = reader.submit(read_lock).result(timeout=10)
        assert locked_row == '1'
        futures = [pool.submit(first), pool.submit(second)]
        def locked():
            # PostgreSQL queue can chain waiter 2 behind waiter 1. Verify both
            # authenticator PIDs are waiting and at least one directly on us.
            return sql("select (count(*)=2 and bool_or(" + str(pid) +
                "=any(pg_blocking_pids(pid))))::int from pg_stat_activity "
                "where usename='authenticator' and wait_event_type='Lock' "
                "and cardinality(pg_blocking_pids(pid))>0") == '1'
        wait_for(locked, seconds=10)
        send('commit;\n\\q')
        locker.wait(timeout=5)
        assert locker.returncode == 0
        results = [f.result(timeout=15) for f in futures]
        assert all(x[0] == 200 for x in results), [x[0] for x in results]
        assert sorted(len(x[1]) for x in results) == [0, 1]
        print('PASS: two proven concurrent REST CAS statements, one winner')
        return results
    finally:
        if locker.poll() is None:
            locker.kill()
            locker.wait(timeout=3)
        reader.shutdown(wait=True)
        pool.shutdown(wait=True)


assert int(sql('show server_version_num')) // 10000 == 17
sql("""
create role authenticator login noinherit password 'fixture-rest-only';
grant anon,authenticated to authenticator;
alter role authenticator set statement_timeout='12s';
create function public.fixture_claims() returns void language plpgsql
security invoker set search_path='' as $$
declare c jsonb:=coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb;
begin
 perform set_config('request.jwt.claim.sub',coalesce(c->>'sub',''),true);
 perform set_config('test.allowed_apps',coalesce(c->>'allowed_apps',''),true);
end;$$;
revoke all on function public.fixture_claims() from public;
grant execute on function public.fixture_claims() to anon,authenticated;
""")
def start_postgrest():
    return sp.check_output(['docker', 'run', '--rm', '-d', '--network', 'host',
        '-e', 'PGRST_DB_URI=postgres://authenticator:fixture-rest-only@127.0.0.1:5432/guard_fixture',
        '-e', 'PGRST_DB_SCHEMAS=public', '-e', 'PGRST_DB_ANON_ROLE=anon',
        '-e', 'PGRST_DB_PRE_REQUEST=public.fixture_claims',
        '-e', 'PGRST_DB_POOL=4', '-e', 'PGRST_SERVER_HOST=127.0.0.1',
        '-e', 'PGRST_SERVER_PORT=3000', '-e', 'PGRST_JWT_SECRET=' + JWT_SECRET,
        IMAGE], text=True, timeout=90).strip()


def ready():
    try:
        return call('GET', path())[0] == 200
    except (OSError, urllib.error.URLError, json.JSONDecodeError):
        return False


container = None
try:
    container = start_postgrest()
    wait_for(ready, seconds=30)
    assert_sequence_range(FIRST, FIRST_END)

    assert row()['revision'] == 1
    assert call('GET', path(owner=U2)) == (200, [])
    assert call('PATCH', path(owner=U2), {'payload': backup(2)}) == (200, [])
    assert call('DELETE', path(owner=U2)) == (200, [])
    assert call('GET', path(), apps='miau-croche') == (200, [])
    assert call('GET', path(), role='anon')[0] in (401, 403)
    assert call('POST', '/miau_backups', {'user_id': U2, 'app_id': 'miau-notas',
        'payload': backup(1)}, apps='miau-notas')[0] == 403
    print('PASS: owner, restrictive app scope and anonymous ACL')

    a, b = race(lambda: patch(1, 1, [{'id': 'A'}]),
                lambda: patch(1, 1, [{'id': 'B'}]))
    winner = a if a[1] else b
    original = rev(winner)
    assert row()['payload'] == winner[1][0]['payload']
    assert patch(1, 1) == (200, [])
    assert call('DELETE', path(1)) == (200, [])
    a, b = race(lambda: patch(original, 1, [{'id': 'update'}]),
                lambda: call('DELETE', path(original)))
    if a[1]:
        current = rev(a)
        assert row()['revision'] == current
        assert len(call('DELETE', path(current))[1]) == 1
    else:
        assert call('GET', path()) == (200, [])
    recreated = rev(call('POST', '/miau_backups', {'user_id': U1,
        'app_id': APP, 'payload': backup(1)}))
    assert recreated > original
    assert patch(original, 1) == (200, [])
    assert call('DELETE', path(original)) == (200, [])
    assert patch(1, 1) == (200, [])
    print('PASS: explicit delete/recreate cannot revive stale revisions')

    history = [{'id': 'modern', 'performedSets': [{'measured': True, 'reps': 0}]}]
    promoted = rev(patch(recreated, 2, history))
    assert promoted > recreated and row()['payload']['data']['history'] == history
    assert patch(recreated, 1) == (200, [])
    code, err = patch(promoted, 1)
    assert code >= 400 and err['code'] == '23514'
    sticky = rev(patch(promoted, 2))
    assert row()['payload'] == backup(2)
    code, err = patch(sticky, 1)
    assert code >= 400 and err['code'] == '23514'
    code, err = call('POST', '/miau_backups', {'user_id': U1,
        'app_id': APP, 'payload': backup(1)})
    assert code == 409 and err['code'] == '23505'
    assert row()['revision'] == sticky
    print('PASS: V2 promotion, zero, sticky version, duplicate POST')

    aborted = int(sql("begin; update public.miau_backups set payload=payload "
        "where user_id='" + U1 + "' and app_id='miau-treino' "
        "returning revision; rollback"))
    assert aborted > sticky and row()['revision'] == sticky
    committed = rev(patch(sticky, 2))
    assert committed > aborted
    assert row(app='miau-croche')['revision'] == 1
    code, rows = call('PATCH', path(1, app='miau-croche'), {'payload': {'version': 2}})
    assert code == 200 and rows[0]['revision'] == 2
    assert row(U2)['revision'] == 1
    for role in ('anon', 'authenticated', 'service_role'):
        assert sql("select (not has_schema_privilege('" + role +
            "','miau_treino_backup_private','USAGE') and not has_function_privilege('" + role +
            "','miau_treino_backup_private.guard_and_revision()','EXECUTE') and "
            "not has_sequence_privilege('" + role +
            "','miau_treino_backup_private.revision','USAGE'))::int") == '1'
    print('PASS: rollback gap, other app isolation, private ACL')

    committed = check_client_payloads(run_backup_clients(committed))
    committed = run_browser_clients(committed)

    # Snapshot older than later abort/deletes/updates, to prove the cap is the
    # authoritative bound even when restored last_value and rows are stale.
    old_rows, old_sequence = treino_snapshot(), sequence_snapshot()
    original_payload = row()['payload']
    old_revision = row()['revision']
    assert old_revision == committed
    aborted_after_snapshot = int(sql(
        "begin; update public.miau_backups set payload=payload where user_id='"
        + U1 + "' and app_id='miau-treino' returning revision; rollback"))
    assert aborted_after_snapshot > old_revision
    deleted_after_snapshot = rev(call('PATCH', path(old_revision),
        {'payload': original_payload}))
    assert deleted_after_snapshot > aborted_after_snapshot
    old = row()
    assert call('DELETE', path(deleted_after_snapshot)) == (200, [old])
    recreated_after_snapshot = rev(call('POST', '/miau_backups', {
        'user_id': U1, 'app_id': APP, 'payload': original_payload}))
    assert recreated_after_snapshot > deleted_after_snapshot

    # First external reservation is inclusive. Force exhaustion only here.
    sql(f"select setval('{SEQ}',{FIRST_END - 1},true)")
    last = rev(call('PATCH', path(recreated_after_snapshot),
        {'payload': original_payload}))
    assert last == FIRST_END
    exhausted = row()
    code, err = call('PATCH', path(last), {'payload': original_payload})
    assert code >= 400 and err['code'] == '2200H'
    assert row() == exhausted
    u2 = row(U2)
    assert call('DELETE', path(u2['revision'], owner=U2), owner=U2) == (200, [u2])
    code, err = call('POST', '/miau_backups', {
        'user_id': U2, 'app_id': APP, 'payload': u2['payload']}, owner=U2)
    assert code >= 400 and err['code'] == '2200H'
    assert call('GET', path(owner=U2), owner=U2) == (200, [])
    print('PASS: reserved first-block cap rejects UPDATE and INSERT without mutation')

    # Fence fixture REST before simulating the loss/restoration of older data.
    sp.run(['docker', 'rm', '-f', container], check=True,
           stdout=sp.DEVNULL, timeout=15)
    container = None
    restore_fixture_snapshot(old_rows, old_sequence)
    assert_sequence_range(FIRST, FIRST_END)

    # Model independent ledger history. The old restored sequence cannot reveal
    # aborted/recreated/deleted revisions or the exhausted high-water value.
    # Without the ledger, the procedure refuses to perform recovery.
    try:
        reserve_fixture_range(None, FIRST_END)
    except ValueError:
        pass
    else:
        raise AssertionError('recovery without external reservation')
    assert treino_snapshot() == old_rows and sequence_snapshot() == old_sequence

    terminal = [JS_MAX]
    try:
        reserve_fixture_range(terminal, JS_MAX)
    except ValueError:
        pass
    else:
        raise AssertionError('reservation beyond JS-safe range')
    assert terminal == [JS_MAX]

    reserved = [FIRST_END]
    # Simulate a reservation durable before a failed/uncertain DDL attempt.
    # Discard that entire block too; never retry using the same block.
    unused_lower, unused_upper = reserve_fixture_range(reserved, FIRST_END)
    assert unused_lower == FIRST_END + 1
    try:
        reserve_fixture_range(reserved, FIRST_END)
    except ValueError:
        pass
    else:
        raise AssertionError('stale reservation CAS accepted')
    lower, upper = reserve_fixture_range(reserved, unused_upper)
    assert lower == unused_upper + 1 > FIRST_END
    reissue_restored_revisions(lower, upper)
    restored = treino_snapshot()
    assert [(r['user_id'], r['payload']) for r in restored] == [
        (r['user_id'], r['payload']) for r in old_rows]
    assert {r['revision'] for r in restored} == set(range(lower, lower + len(restored)))
    assert all(lower <= r['revision'] <= upper <= JS_MAX for r in restored)
    assert sequence_snapshot() == {'last_value': lower + len(restored) - 1, 'is_called': True}

    # Only after reconciliation and checks, reopen the disposable API.
    container = start_postgrest()
    wait_for(ready, seconds=30)
    assert call('GET', path(owner=U2)) == (200, [])
    assert call('GET', path(), apps='miau-croche') == (200, [])
    assert call('GET', path(), role='anon')[0] in (401, 403)
    current = row()['revision']
    assert current >= lower > last
    assert row()['payload'] == original_payload
    for stale in (old_revision, aborted_after_snapshot, deleted_after_snapshot,
                  recreated_after_snapshot, last, unused_upper):
        assert call('PATCH', path(stale), {'payload': backup(1)}) == (200, [])
        assert call('DELETE', path(stale)) == (200, [])
    code, err = patch(current, 1)
    assert code >= 400 and err['code'] == '23514'
    assert row()['revision'] == current and row()['payload'] == original_payload
    new_revision = rev(call('PATCH', path(current), {'payload': original_payload}))
    assert current < new_revision <= upper
    assert row(app='miau-croche')['revision'] == 2
    assert row(U2)['revision'] >= lower
    print('PASS: simulated old restore retires exhausted/uncertain blocks, preserves payload and rejects stale CAS')
    sql("delete from auth.users where id='" + U1 + "'")
    assert call('GET', path()) == (200, [])
    assert call('GET', path(app='miau-croche')) == (200, [])
    assert lower <= row(U2)['revision'] <= upper
    print('PASS: account FK cascade preserved after simulated restore')
finally:
    if container:
        sp.run(['docker', 'rm', '-f', container], check=True,
               stdout=sp.DEVNULL, timeout=15)
