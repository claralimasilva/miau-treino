"""Real local GoTrue OAuth PKCE + disposable PG17/PostgREST. No external Auth."""
import base64
import hashlib
import hmac
import http.client
import ipaddress
import json
from pathlib import Path
import secrets
import subprocess as sp
import time
from urllib.parse import urlencode, urlsplit, parse_qs
from uuid import UUID

HERE = Path(__file__).resolve().parent
AUTH_IMAGE = ('ghcr.io/supabase/gotrue:v2.200.0@'
              'sha256:b782026e322b3a6926c36cf2037b3d68e2a821f76e0c3fc5548d9cef47f395dd')
REST_IMAGE = ('ghcr.io/postgrest/postgrest:v16.8@'
              'sha256:5098cf05ce4a0fbbccff855f8d3c05238187db1698267e5d8af0281e24533337')
SECRET = secrets.token_hex(32)
DB_PASSWORD = secrets.token_hex(24)
AUTH_PASSWORD = secrets.token_hex(24)
REST_PASSWORD = secrets.token_hex(24)
NETWORK = 'treino-auth-fixture-' + secrets.token_hex(8)
DB = 'treino-auth-pg-' + secrets.token_hex(8)
AUTH = 'treino-auth-gotrue-' + secrets.token_hex(8)
REST = 'treino-auth-rest-' + secrets.token_hex(8)
SITE = 'http://127.0.0.1:3999'
REDIRECT_TREINO = SITE + '/treino-callback'
REDIRECT_OTHER = SITE + '/croche-callback'
RUNNING = []
ENDPOINTS = {}


def run(args, stdin=None):
    # Never print token-bearing requests or environment.
    result = sp.run(args, input=stdin, capture_output=True, text=True, timeout=120)
    if result.returncode:
        raise RuntimeError('Fixture command failed: ' + ' '.join(args[:2]))
    return result.stdout.strip()


def docker_start(name, args, image):
    run(['docker', 'run', '--rm', '-d', '--name', name, '--network', NETWORK, *args, image])
    RUNNING.append(name)
    info = json.loads(run(['docker', 'inspect', name]))[0]
    networks = info['NetworkSettings']['Networks']
    assert set(networks) == {NETWORK}, 'unexpected container network'
    assert not info['HostConfig']['PortBindings'], 'no published ports allowed'
    addr = ipaddress.ip_address(networks[NETWORK]['IPAddress'])
    assert addr.version == 4 and addr.is_private and not addr.is_loopback
    return str(addr)


def sql(statement):
    return run(['docker', 'exec', '-i', DB, 'psql', '-X', '-qAt',
                '-v', 'ON_ERROR_STOP=1', '-U', 'postgres', '-d', 'guard_fixture'], statement)


def literal(value):
    return "'" + str(value).replace("'", "''") + "'"


def uid(value):
    return str(UUID(value))


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b'=').decode()


def fixture_admin():
    # Only this administrative token is signed by the fixture: user tokens must
    # originate from real GoTrue signup/authorization-code/refresh endpoints.
    head = b64(b'{"alg":"HS256","typ":"JWT"}')
    claims = b64(json.dumps({'role':'service_role', 'aud':'authenticated',
                             'exp':int(time.time())+900}).encode())
    msg = head + '.' + claims
    return msg + '.' + b64(hmac.new(SECRET.encode(), msg.encode(), hashlib.sha256).digest())


def call(service, method, path, token=None, payload=None, form=False):
    assert service in ENDPOINTS and path.startswith('/') and not path.startswith('//')
    host, port = ENDPOINTS[service]  # exact inspected internal-container IP
    conn = http.client.HTTPConnection(host, port, timeout=12)
    try:
        headers = {}
        if token:
            headers['Authorization'] = 'Bearer ' + token
        body = None
        if payload is not None:
            body = urlencode(payload) if form else json.dumps(payload)
            headers['Content-Type'] = ('application/x-www-form-urlencoded' if form else 'application/json')
        conn.request(method, path, body=body, headers=headers)
        res = conn.getresponse()
        raw = res.read(128 * 1024 + 1)
        assert len(raw) <= 128 * 1024
        # Redirects are never followed. OAuth callback URI is only parsed.
        data = json.loads(raw) if raw and 'json' in res.getheader('Content-Type','') else None
        return res.status, data, res.getheader('Location')
    finally:
        conn.close()


def wait_ready(service, path, token=None, expected=(200,)):
    deadline = time.monotonic() + 60
    while True:
        try:
            result = call(service,'GET',path,token)
            if result[0] in expected:
                return
        except (OSError, http.client.HTTPException):
            pass
        assert time.monotonic() < deadline, f'{service} did not start'
        time.sleep(.5)


def ok(result, code=200):
    assert result[0] == code, ('unexpected status', result[0], code)
    return result[1]


def denied(result):
    assert result[0] in (401,403), ('authorization should be denied', result[0])


def claims(token):
    # Inspect issued JWT locally without trusting its contents for authorization.
    part = token.split('.')[1]
    return json.loads(base64.urlsafe_b64decode(part + '=' * (-len(part) % 4)))


def create_user(label):
    creds = {'email':f'{label}@example.test','password':secrets.token_urlsafe(32)}
    data = ok(call('auth','POST','/signup',payload=creds))
    token = data['access_token']
    owner = uid(claims(token)['sub'])
    assert not claims(token).get('client_id')
    return owner, token


def register(admin, name, redirect):
    data = ok(call('auth','POST','/admin/oauth/clients',admin,{
        'client_name':name,'redirect_uris':[redirect],
        'client_type':'public','token_endpoint_auth_method':'none',
        'grant_types':['authorization_code','refresh_token'],'response_types':['code'],
    }),201)
    return uid(data['client_id'])


def oauth(user_token, client, redirect, wrong_verifier=False):
    verifier = secrets.token_urlsafe(48)
    state = secrets.token_urlsafe(24)
    query = urlencode({'response_type':'code','client_id':client,
        'redirect_uri':redirect,'scope':'email','state':state,
        'code_challenge':b64(hashlib.sha256(verifier.encode()).digest()),
        'code_challenge_method':'S256'})
    code,_,location = call('auth','GET','/oauth/authorize?' + query)
    assert code == 302 and location
    loc = urlsplit(location)
    assert (loc.scheme,loc.netloc,loc.path) == ('http','127.0.0.1:3999','/authorize')
    aid = parse_qs(loc.query)['authorization_id'][0]
    assert aid and len(aid) < 256
    # ID from verified local Auth redirect only; no arbitrary path fragments.
    assert all(c.isalnum() or c in '-_' for c in aid)
    # GoTrue v2.200.0 associates a pending authorization with the signed-in
    # user in GET authorization details. POST consent alone must not claim it.
    authorization_path = '/oauth/authorizations/'+aid
    details = ok(call('auth','GET',authorization_path,user_token))
    assert details['authorization_id'] == aid and details['redirect_uri'] == redirect
    assert uid(details['client']['id']) == client
    assert uid(details['user']['id']) == uid(claims(user_token)['sub'])
    assert details['scope'] == 'email' and not details.get('redirect_url')
    consent = ok(call('auth','POST',authorization_path+'/consent',
                      user_token,{'action':'approve'}))
    callback = urlsplit(consent['redirect_url'])
    target = urlsplit(redirect)
    assert (callback.scheme,callback.netloc,callback.path) == (target.scheme,target.netloc,target.path)
    params = parse_qs(callback.query)
    assert params['state'] == [state]
    result = call('auth','POST','/oauth/token',payload={
        'grant_type':'authorization_code','client_id':client,
        'redirect_uri':redirect,'code':params['code'][0],
        'code_verifier':secrets.token_urlsafe(48) if wrong_verifier else verifier,
    },form=True)
    if wrong_verifier:
        assert result[0] in (400,401), 'wrong PKCE verifier must fail'
        return None
    data = ok(result)
    c = claims(data['access_token'])
    assert uid(c['sub']) == uid(claims(user_token)['sub'])
    assert uid(c['client_id']) == client and uid(c['session_id'])
    assert c['role'] == 'authenticated'
    return data


def prepare_schema():
    # Reuse exact existing fixture's backup table, trigger and policies.
    # Exclude its synthetic Auth tables/GUCs and hard-coded seed owners.
    raw = (HERE.parent/'treino-181-v2-guard'/'fixture.sql').read_text()
    start, end = 'create table public.miau_backups(', 'insert into auth.users values'
    assert raw.count(start) == raw.count(end) == 1
    sql((HERE/'auth_scope_candidate.sql').read_text())
    sql(raw[raw.index(start):raw.index(end)])
    # The read-only hosted catalog confirmed V1 service_role CRUD/TRUNCATE,
    # BYPASSRLS and non-forced RLS. Default ACL for newly created tables is
    # intentionally adversarial here, not claimed to match hosted defaults.
    sql("""
        grant truncate on public.miau_backups to service_role;
        alter default privileges for role postgres in schema public
          grant select, insert, update, delete, truncate on tables to service_role;
        create table public.fixture_default_acl_probe(id int);
    """)
    for privilege in ('SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE'):
        for table in ('miau_backups', 'fixture_default_acl_probe'):
            assert sql("select has_table_privilege('service_role','public."
                       + table + "'," + literal(privilege) + ")") == 't'
    sql('drop table public.fixture_default_acl_probe;')
    sql((HERE.parent/'treino-183-isolated-v2'/'ISOLATION_CANDIDATE.sql').read_text())
    sql((HERE.parent/'treino-183-import-once'/'IMPORT_ONCE_CANDIDATE.sql').read_text())
    verify_service_acl()


def verify_service_acl():
    assert sql("select rolbypassrls from pg_roles where rolname='service_role'") == 't'
    assert sql('begin; set local role service_role; '
               'select count(*) from public.miau_backups; rollback;') == '0'
    assert sql("select relrowsecurity and not relforcerowsecurity from pg_class "
               "where oid='public.miau_backups'::regclass") == 't'
    for privilege in ('SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE'):
        # V1 must remain accessible to its existing service role.
        assert sql("select has_table_privilege('service_role','public.miau_backups',"
                   + literal(privilege) + ")") == 't'
        assert sql("select has_table_privilege('service_role',"
                   "'public.miau_treino_backups_v2'," + literal(privilege) + ")") == 'f'
    # Direct table access, not merely a REST denial by pre_request. No real
    # rows are required: each statement demands SQL permission even if empty.
    # Every statement must fail specifically with insufficient_privilege.
    # Unexpected success raises outside the nested exception handler.
    for statement in (
        'select * from public.miau_treino_backups_v2',
        'insert into public.miau_treino_backups_v2(user_id,payload) '
        "select null::uuid,'{}'::jsonb where false",
        'update public.miau_treino_backups_v2 set payload=payload where false',
        'delete from public.miau_treino_backups_v2 where false',
        'truncate public.miau_treino_backups_v2',
    ):
        sql("begin; set local role service_role; do $acl$ begin "
            "  begin execute " + literal(statement) + "; "
            "  exception when insufficient_privilege then return; end; "
            "  raise exception 'V2 direct service operation unexpectedly succeeded'; "
            "end $acl$; rollback;")
    print('PASS: adversarial default ACL, service bypassRLS direct V2 CRUD/TRUNCATE denied')


def verify():
    admin = fixture_admin()
    a, a_password = create_user('owner-a')
    b, b_password = create_user('owner-b')
    assert a != b
    treino = register(admin,'Fixture Treino',REDIRECT_TREINO)
    other = register(admin,'Fixture Croche',REDIRECT_OTHER)
    assert treino != other
    sql('insert into miau_oauth_private.clients values '
        f"({literal(treino)},'miau-treino',true),({literal(other)},'miau-croche',true)")
    # Wrong-verifier negative on independent user/client pair; do not reuse its code.
    oauth(b_password,other,REDIRECT_OTHER,wrong_verifier=True)
    a_session = oauth(a_password,treino,REDIRECT_TREINO)
    b_session = oauth(b_password,treino,REDIRECT_TREINO)
    other_session = oauth(a_password,other,REDIRECT_OTHER)
    at,bt,ot = (x['access_token'] for x in (a_session,b_session,other_session))
    for token in (at,bt,ot):
        c = claims(token)
        assert sql('select count(*) from auth.sessions where id=' + literal(uid(c['session_id']))
                   + ' and oauth_client_id=' + literal(uid(c['client_id']))
                   + ' and user_id=' + literal(uid(c['sub']))) == '1'

    legacy='/miau_backups'
    v2='/miau_treino_backups_v2'
    rpc='/rpc/treino_import_v1_once'
    legacy_path=legacy+'?'+urlencode({'user_id':'eq.'+a,'app_id':'eq.miau-treino'})
    v2_path=v2+'?'+urlencode({'user_id':'eq.'+a})
    payload={'format':'miau-treino-backup','version':1,'data':{'history':[]}}
    sql(f"insert into public.miau_backups(user_id,app_id,payload) values "
        f"({literal(a)},'miau-treino',{literal(json.dumps(payload))}::jsonb),"
        f"({literal(b)},'miau-treino',{literal(json.dumps(payload))}::jsonb),"
        f"({literal(a)},'miau-croche','{{\"version\":1}}')")
    [source] = ok(call('rest','GET',legacy_path,at))
    assert source['payload']==payload and source['user_id']==a
    assert ok(call('rest','GET',legacy_path,a_password)) == [source]
    assert ok(call('rest','GET',legacy_path,bt)) == []
    assert ok(call('rest','GET',legacy_path,ot)) == []
    consent={'expected_revision':source['revision'],'expected_updated_at':source['updated_at'],
             'expected_payload':source['payload'],'confirm_import':True}
    for token in (a_password,ot,admin,None):
        denied(call('rest','GET',v2_path,token))
        denied(call('rest','POST',rpc,token,consent))
        denied(call('rest','POST',v2,token,{'user_id':a,'payload':{**payload,'version':2}}))
    assert ok(call('rest','GET',v2_path,bt)) == []
    # Corrupt the signature of an actually-issued user JWT (no signing substitute).
    prefix, signature = at.rsplit('.',1)
    invalid = prefix + '.' + ('A' if signature[0] != 'A' else 'B') + signature[1:]
    denied(call('rest','GET',v2_path,invalid))
    denied(call('rest','POST',v2,bt,{'user_id':a,'payload':{**payload,'version':2}}))
    receipt=ok(call('rest','POST',rpc,at,consent))
    assert receipt['status']=='imported'
    [row] = ok(call('rest','GET',v2_path,at))
    assert row['revision']==receipt['initial_revision'] and row['payload']=={**payload,'version':2}
    assert ok(call('rest','POST',rpc,at,consent)) == {
        'status':'already_imported','initial_revision':row['revision']}
    assert ok(call('rest','GET',legacy_path,at)) == [source]
    assert ok(call('rest','GET',v2_path,bt)) == []

    # Registry disable, actual refresh, actual OAuth grant revoke and local logout.
    sql('update miau_oauth_private.clients set enabled=false where client_id='+literal(treino))
    denied(call('rest','GET',v2_path,at))
    denied(call('rest','POST',rpc,at,consent))
    sql('update miau_oauth_private.clients set enabled=true where client_id='+literal(treino))
    refreshed=ok(call('auth','POST','/oauth/token',payload={
        'grant_type':'refresh_token','client_id':treino,'refresh_token':a_session['refresh_token'],
    },form=True))
    new_token=refreshed['access_token']
    assert uid(claims(new_token)['client_id'])==treino and uid(claims(new_token)['sub'])==a
    assert ok(call('rest','GET',v2_path,new_token)) == [row]
    ok(call('auth','DELETE','/user/oauth/grants?'+urlencode({'client_id':treino}),a_password),204)
    denied(call('rest','GET',v2_path,new_token))
    denied(call('rest','POST',rpc,new_token,consent))
    denied(call('rest','DELETE',v2_path,new_token))
    assert call('auth','POST','/oauth/token',payload={
        'grant_type':'refresh_token','client_id':treino,'refresh_token':refreshed['refresh_token'],
    },form=True)[0] in (400,401)
    # OAuth access tokens cannot call GoTrue's ordinary /logout endpoint.
    # v2.200.0 LogoutOthers deletes every other session of the authenticated
    # ordinary user's owner, but leaves that ordinary session intact.
    b_v2 = v2+'?'+urlencode({'user_id':'eq.'+b})
    b_sid = uid(claims(bt)['session_id'])
    b_password_sid = uid(claims(b_password)['session_id'])
    assert b_sid != b_password_sid and claims(bt)['exp'] > time.time()
    assert ok(call('rest','GET',b_v2,bt)) == []
    assert sql('select count(*) from auth.sessions where id='+literal(b_sid)) == '1'
    assert call('auth','POST','/logout?scope=local',bt)[0] == 403
    # The denied OAuth logout is not itself revocation.
    assert ok(call('rest','GET',b_v2,bt)) == []
    assert sql('select count(*) from auth.sessions where id='+literal(b_sid)) == '1'

    a_other_sid = uid(claims(ot)['session_id'])
    a_password_sid = uid(claims(a_password)['session_id'])
    a_sessions = ('select count(*) from auth.sessions where user_id='+literal(a)
                  +' and id in ('+literal(a_other_sid)+','+literal(a_password_sid)+')')
    a_other_v1 = legacy+'?'+urlencode({'user_id':'eq.'+a,'app_id':'eq.miau-croche'})
    b_legacy = legacy+'?'+urlencode({'user_id':'eq.'+b,'app_id':'eq.miau-treino'})
    assert sql(a_sessions) == '2'
    a_croche_before = ok(call('rest','GET',a_other_v1,ot))
    b_v1_before = ok(call('rest','GET',b_legacy,b_password))
    assert len(a_croche_before)==1 and len(b_v1_before)==1
    ok(call('auth','POST','/logout?scope=others',b_password),204)
    assert claims(bt)['exp'] > time.time(), 'stale OAuth JWT must not be expired'
    assert sql('select count(*) from auth.sessions where id='+literal(b_sid)) == '0'
    assert sql('select count(*) from auth.sessions where id='+literal(b_password_sid)) == '1'
    assert sql('select count(*) from auth.oauth_consents where user_id='+literal(b)
               +' and client_id='+literal(treino)+' and revoked_at is null') == '1'
    denied(call('rest','GET',b_v2,bt))
    denied(call('rest','POST',rpc,bt,consent))
    assert ok(call('rest','GET',b_legacy,b_password)) == b_v1_before
    # Unrelated owner A's ordinary and other-client sessions are unaffected.
    assert sql(a_sessions) == '2'
    assert ok(call('rest','GET',legacy_path,a_password)) == [source]
    assert ok(call('rest','GET',a_other_v1,ot)) == a_croche_before
    assert sql('select count(*) from public.miau_treino_backups_v2') == '1'
    assert sql('select count(*) from miau_treino_lane_candidate.import_receipt') == '1'
    assert sql("select has_table_privilege('authenticated','miau_treino_lane_candidate.import_receipt','SELECT')"
               " or has_table_privilege('service_role','public.miau_treino_backups_v2','INSERT')")=='f'
    assert sql("select count(*) from pg_roles where rolname in ('authenticated','anon','service_role') and rolcanlogin")=='0'
    print('PASS: genuine GoTrue PKCE, owner/app filtering, refresh, grant revocation and logout')


def main():
    try:
        run(['docker','network','create','--internal',NETWORK])
        assert json.loads(run(['docker','network','inspect',NETWORK]))[0]['Internal'] is True
        docker_start(DB,['--network-alias','db','-e','POSTGRES_PASSWORD='+DB_PASSWORD,
                         '-e','POSTGRES_DB=guard_fixture'],'postgres:17')
        deadline=time.monotonic()+60
        while True:
            ready=sp.run(['docker','exec',DB,'pg_isready','-h','127.0.0.1','-U','postgres','-d','guard_fixture'],
                         capture_output=True,timeout=5)
            if ready.returncode==0: break
            assert time.monotonic()<deadline
            time.sleep(.5)
        assert int(sql('show server_version_num'))//10000==17
        sql(f"""
          create role supabase_auth_admin noinherit createrole login password {literal(AUTH_PASSWORD)};
          create schema auth authorization supabase_auth_admin;
          grant create on database guard_fixture to supabase_auth_admin;
          alter role supabase_auth_admin set search_path='auth';
          create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
          create role authenticator noinherit login password {literal(REST_PASSWORD)};
          grant anon,authenticated,service_role to authenticator;
          alter role authenticator set statement_timeout='12s';
        """)
        auth_ip=docker_start(AUTH,[
            '--network-alias','auth','-e','GOTRUE_API_HOST=0.0.0.0','-e','GOTRUE_API_PORT=9999',
            '-e','API_EXTERNAL_URL=http://127.0.0.1:9999',
            '-e','GOTRUE_DB_DRIVER=postgres',
            '-e','GOTRUE_DB_DATABASE_URL=postgres://supabase_auth_admin:'+AUTH_PASSWORD+'@db:5432/guard_fixture',
            '-e','GOTRUE_SITE_URL='+SITE,'-e','GOTRUE_URI_ALLOW_LIST='+SITE+'/**',
            '-e','GOTRUE_JWT_ADMIN_ROLES=service_role','-e','GOTRUE_JWT_AUD=authenticated',
            '-e','GOTRUE_JWT_DEFAULT_GROUP_NAME=authenticated','-e','GOTRUE_JWT_SECRET='+SECRET,
            '-e','GOTRUE_JWT_EXP=600','-e','GOTRUE_EXTERNAL_EMAIL_ENABLED=true',
            '-e','GOTRUE_MAILER_AUTOCONFIRM=true','-e','GOTRUE_DISABLE_SIGNUP=false',
            '-e','GOTRUE_OAUTH_SERVER_ENABLED=true','-e','GOTRUE_OAUTH_SERVER_AUTHORIZATION_PATH=/authorize',
            '-e','GOTRUE_OAUTH_SERVER_ALLOW_DYNAMIC_REGISTRATION=false',
        ],AUTH_IMAGE)
        ENDPOINTS['auth']=(auth_ip,9999)
        wait_ready('auth','/health')
        prepare_schema()
        rest_ip=docker_start(REST,[
            '--network-alias','rest','-e','PGRST_DB_URI=postgres://authenticator:'+REST_PASSWORD+'@db:5432/guard_fixture',
            '-e','PGRST_DB_SCHEMAS=public','-e','PGRST_DB_ANON_ROLE=anon',
            '-e','PGRST_DB_PRE_REQUEST=miau_oauth_private.pre_request',
            '-e','PGRST_DB_POOL=4','-e','PGRST_SERVER_HOST=0.0.0.0','-e','PGRST_SERVER_PORT=3000',
            '-e','PGRST_JWT_SECRET='+SECRET,
        ],REST_IMAGE)
        ENDPOINTS['rest']=(rest_ip,3000)
        wait_ready('rest','/miau_treino_backups_v2',expected=(401,403))
        verify()
    finally:
        for name in reversed(RUNNING):
            sp.run(['docker','rm','-f',name],capture_output=True,timeout=15)
        sp.run(['docker','network','rm',NETWORK],capture_output=True,timeout=15)


if __name__=='__main__':
    main()
