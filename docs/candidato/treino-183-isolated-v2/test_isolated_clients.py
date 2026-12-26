"""Focused disposable PG17/PostgREST integration of pinned real Dart clients.
No DSN, JWT or production credentials accepted from outside this fixture.
"""
import base64
import hashlib
import hmac
import http.client
import json
import os
from pathlib import Path
import secrets
import subprocess as sp
import tempfile
import time
import urllib.error
import urllib.request

HERE = Path(__file__).resolve().parent
U1 = '11111111-1111-1111-1111-111111111111'
U2 = '22222222-2222-2222-2222-222222222222'
APP = 'miau-treino'
BASE = 'http://127.0.0.1:3000'
IMAGE = ('ghcr.io/postgrest/postgrest:v16.8@'
         'sha256:5098cf05ce4a0fbbccff855f8d3c05238187db1698267e5d8af0281e24533337')
JWT_SECRET = secrets.token_hex(32)
PSQL = ['psql', '-X', '-qAt', '-v', 'ON_ERROR_STOP=1']
assert tuple(os.environ.get(k) for k in ('PGHOST', 'PGPORT', 'PGDATABASE', 'PGUSER', 'PGPASSWORD')) == (
    '127.0.0.1', '5432', 'guard_fixture', 'postgres', 'fixture-only')

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None

OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())

def sql(query):
    return sp.check_output(PSQL + ['-c', query], text=True, timeout=15).strip()

def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b'=')

def jwt(owner, apps=APP):
    raw = b'.'.join(b64(json.dumps(x, separators=(',', ':')).encode()) for x in (
        {'alg': 'HS256', 'typ': 'JWT'},
        {'role': 'authenticated', 'sub': owner, 'allowed_apps': apps, 'exp': int(time.time()) + 600}))
    return (raw + b'.' + b64(hmac.new(JWT_SECRET.encode(), raw, hashlib.sha256).digest())).decode()

def ready():
    req = urllib.request.Request(BASE + '/miau_treino_backups_v2',
                                 headers={'Authorization': 'Bearer ' + jwt(U1)})
    try:
        with OPENER.open(req, timeout=3) as response:
            return response.status == 200
    except (OSError, urllib.error.URLError):
        return False

def check_preflight():
    connection = http.client.HTTPConnection('127.0.0.1', 3000, timeout=5)
    try:
        connection.request('OPTIONS', '/miau_treino_backups_v2', headers={
            'Origin': 'http://localhost:9876',
            'Access-Control-Request-Method': 'PATCH',
            'Access-Control-Request-Headers': 'authorization,content-type,prefer',
        })
        res = connection.getresponse()
        assert res.status in (200, 204)
        assert res.getheader('Access-Control-Allow-Origin') in ('*', 'http://localhost:9876')
        assert 'PATCH' in res.getheader('Access-Control-Allow-Methods', '')
        assert {'authorization', 'content-type', 'prefer'} <= {
            x.strip().lower() for x in res.getheader('Access-Control-Allow-Headers', '').split(',')}
        res.read()
    finally:
        connection.close()

def lane_rows(table, where):
    assert table in ('miau_backups', 'miau_treino_backups_v2')
    return json.loads(sql(
        f"select coalesce(jsonb_agg(to_jsonb(b) order by user_id),'[]'::jsonb) "
        f"from public.{table} b where {where}"))

LEGACY = f"user_id='{U1}' and app_id='{APP}'"
MODERN = f"user_id='{U1}'"

def run_client(checkout, phase, web, revision=''):
    workspace = Path(os.environ['ISOLATED_CLIENT_WORKSPACE'])
    assert checkout in ('isolated-v1', 'isolated-v2')
    script = 'isolated_legacy_test.dart' if checkout == 'isolated-v1' else 'isolated_modern_test.dart'
    defines = {'ISOLATED_PHASE': phase, 'ISOLATED_WEB': str(web).lower(),
               'ISOLATED_JWT': jwt(U1), 'ISOLATED_OTHER_JWT': jwt(U2),
               'ISOLATED_OTHER_APP_JWT': jwt(U1, 'miau-croche'),
               'ISOLATED_REVISION': revision}
    with tempfile.NamedTemporaryFile(mode='w', suffix='.json', encoding='utf-8') as config:
        json.dump(defines, config)
        config.flush()
        sp.run(['flutter', 'test', '--no-pub', *(['--platform', 'chrome'] if web else []),
                '--dart-define-from-file=' + config.name, 'test/' + script],
               cwd=workspace / checkout, check=True, timeout=180)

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

container = None
try:
    container = sp.check_output(['docker', 'run', '--rm', '-d', '--network', 'host',
        '-e', 'PGRST_DB_URI=postgres://authenticator:fixture-rest-only@127.0.0.1:5432/guard_fixture',
        '-e', 'PGRST_DB_SCHEMAS=public', '-e', 'PGRST_DB_ANON_ROLE=anon',
        '-e', 'PGRST_DB_PRE_REQUEST=public.fixture_claims',
        '-e', 'PGRST_DB_POOL=4', '-e', 'PGRST_SERVER_HOST=127.0.0.1',
        '-e', 'PGRST_SERVER_PORT=3000', '-e', 'PGRST_JWT_SECRET=' + JWT_SECRET,
        IMAGE], text=True, timeout=90).strip()
    deadline = time.monotonic() + 30
    while not ready():
        assert time.monotonic() < deadline, 'PostgREST readiness failed'
        time.sleep(.2)
    check_preflight()
    untouched = lane_rows('miau_backups', f'not ({LEGACY})')
    for web in (False, True):
        # Reset only the synthetic owner in the disposable DB between platforms.
        sql(f"delete from public.miau_backups where {LEGACY}; "
            f"delete from public.miau_treino_backups_v2 where {MODERN};")
        run_client('isolated-v1', 'legacy-write', web)
        legacy_before = lane_rows('miau_backups', LEGACY)
        assert len(legacy_before) == 1 and legacy_before[0]['payload']['version'] == 1

        run_client('isolated-v2', 'isolated-write', web)
        modern_saved = lane_rows('miau_treino_backups_v2', MODERN)
        assert len(modern_saved) == 1 and modern_saved[0]['payload']['version'] == 2
        history = modern_saved[0]['payload']['data']['history']
        assert [r['id'] for r in history] == ['v2-second', 'v2-first']
        assert history[0]['performedSets'][0]['weight'] == 20.5
        assert history[0]['performedSets'][0]['reps'] == 0
        assert history[0]['performedSets'][0]['measured'] is True
        assert lane_rows('miau_backups', LEGACY) == legacy_before
        assert lane_rows('miau_treino_backups_v2', f"user_id<>'{U1}'") == []

        run_client('isolated-v1', 'legacy-cycle', web)
        assert lane_rows('miau_treino_backups_v2', MODERN) == modern_saved
        [legacy_after] = lane_rows('miau_backups', LEGACY)
        assert legacy_after['payload']['version'] == 1
        assert [r['id'] for r in legacy_after['payload']['data']['history']] == ['legacy-cycle', 'legacy-write']
        assert lane_rows('miau_backups', f'not ({LEGACY})') == untouched

        # Real HTTP denial, not simulated response. PostgREST checks live DB grants.
        sql('revoke select on public.miau_treino_backups_v2 from authenticated;')
        try:
            run_client('isolated-v2', 'denied', web, modern_saved[0]['revision'])
        finally:
            sql('grant select on public.miau_treino_backups_v2 to authenticated;')
        assert lane_rows('miau_treino_backups_v2', MODERN) == modern_saved
        assert lane_rows('miau_backups', LEGACY) == [legacy_after]
        assert lane_rows('miau_backups', f'not ({LEGACY})') == untouched
        print(f"PASS: {'Chromium' if web else 'Dart VM native IO'} pinned V1/V2 isolated on PG17")
finally:
    if container:
        sp.run(['docker', 'rm', '-f', container], check=True,
               stdout=sp.DEVNULL, timeout=15)
