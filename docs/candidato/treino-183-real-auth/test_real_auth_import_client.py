"""Join pinned import planner with the existing local GoTrue stack.

No external credential, target URL, service role, or auth endpoint is accepted
by the client bridge. All outgoing connections originate from the fixture.
"""
import http.client
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import subprocess as sp
import tempfile
import threading
import time
from urllib.parse import parse_qs, urlsplit

import test_real_auth as auth

OWNER = re.compile(r"^[0-9a-f-]{36}$")
ORIGIN = re.compile(r"^http://(?:localhost|127\.0\.0\.1):[0-9]{1,5}$")
MAX = 128 * 1024
ROUTES = {
    "/miau_backups": {"GET", "POST"},
    "/miau_treino_backups_v2": {"GET"},
    "/rpc/treino_import_v1_once": {"POST"},
}


def bridge(token, owner):
    assert OWNER.fullmatch(owner) and auth.claims(token)['sub'] == owner

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def origin_ok(self):
            origin = self.headers.get('Origin')
            return not origin or ORIGIN.fullmatch(origin)

        def reply(self, status, body=b'', content_type='application/json'):
            self.send_response(status)
            origin = self.headers.get('Origin')
            if origin and self.origin_ok():
                self.send_header('Access-Control-Allow-Origin', origin)
                self.send_header('Vary', 'Origin')
                self.send_header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
                self.send_header('Access-Control-Allow-Headers', 'authorization, content-type, prefer')
            self.send_header('Content-Type', content_type)
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def route(self):
            if not self.path.startswith('/') or self.path.startswith('//'):
                return None
            url = urlsplit(self.path)
            if url.scheme or url.netloc or url.fragment or url.path not in ROUTES:
                return None
            return url

        def do_OPTIONS(self):
            if not self.origin_ok() or not self.route():
                self.reply(403)
                return
            self.reply(204)

        def do_GET(self):
            self.forward()

        def do_POST(self):
            self.forward()

        def forward(self):
            url = self.route()
            if (not url or not self.origin_ok() or self.command not in ROUTES[url.path]
                    or self.headers.get('Authorization') != 'Bearer ' + token):
                self.reply(403)
                return
            query = parse_qs(url.query, keep_blank_values=True)
            expected = {'user_id': ['eq.' + owner]}
            if url.path == '/miau_backups':
                expected['app_id'] = ['eq.miau-treino']
            if self.command == 'GET' and query != expected:
                self.reply(403)
                return
            try:
                size = int(self.headers.get('Content-Length', '0'))
                if not 0 <= size <= MAX or self.headers.get('Transfer-Encoding'):
                    raise ValueError()
                body = self.rfile.read(size)
                if self.command == 'POST':
                    assert not url.query
                    obj = json.loads(body)
                    if url.path == '/miau_backups':
                        assert set(obj) == {'user_id', 'app_id', 'payload'}
                        assert obj['user_id'] == owner and obj['app_id'] == 'miau-treino'
                    else:
                        assert set(obj) == {'expected_revision', 'expected_updated_at',
                                            'expected_payload', 'confirm_import'}
                        assert obj['confirm_import'] is True
                else:
                    assert size == 0
            except (ValueError, AssertionError, TypeError):
                self.reply(403)
                return
            host, port = auth.ENDPOINTS['rest']
            conn = http.client.HTTPConnection(host, port, timeout=12)
            try:
                headers = {'Authorization': 'Bearer ' + token}
                for name in ('Content-Type', 'Prefer'):
                    if self.headers.get(name):
                        headers[name] = self.headers[name]
                conn.request(self.command, self.path, body=body or None, headers=headers)
                res = conn.getresponse()
                raw = res.read(MAX+1)
                if len(raw) > MAX or 300 <= res.status < 400:
                    self.reply(502)
                    return
                self.reply(res.status, raw, res.getheader('Content-Type', 'application/json'))
            except (OSError, http.client.HTTPException):
                self.reply(502)
            finally:
                conn.close()

    return ThreadingHTTPServer(('127.0.0.1', 3000), Handler)


def client(web, owner, token, revoked):
    assert auth.claims(token)['exp'] > time.time() + 30
    workspace = Path(os.environ['GITHUB_WORKSPACE']) / 'auth-client'
    defines = {'ISOLATED_OWNER': owner, 'ISOLATED_JWT': token,
               'ISOLATED_WEB': str(web).lower(), 'FIXTURE_REVOKED': str(revoked).lower()}
    # Test-only session passes the genuine access token directly. No persisted
    # token or production API key. The runner's temporary build data dies with it.
    with tempfile.NamedTemporaryFile(mode='w', suffix='.json', encoding='utf-8') as f:
        json.dump(defines, f)
        f.flush()
        cmd = ['flutter', 'test', '--no-pub', *(['--platform', 'chrome'] if web else []),
               '--dart-define-from-file=' + f.name, 'test/real_auth_import_test.dart']
        result = sp.run(cmd, cwd=workspace, capture_output=True, text=True, timeout=180)
        if result.returncode:
            # The token is synthetic, but never print it or compiler invocations.
            safe = (result.stdout + result.stderr).replace(token, '[redacted]')
            print(safe[-5000:])
            raise RuntimeError('Pinned Dart client failed')
    print(f"PASS: {'Chromium' if web else 'Dart VM'} {'revoked' if revoked else 'valid'} session")


def combined_verify():
    treino = auth.register(auth.fixture_admin(), 'Fixture Treino client', auth.REDIRECT_TREINO)
    auth.sql('insert into miau_oauth_private.clients values ('
             + auth.literal(treino) + ",'miau-treino',true)")
    previous = set()
    for web in (False, True):
        owner, ordinary = auth.create_user('client-web' if web else 'client-native')
        token = auth.oauth(ordinary, treino, auth.REDIRECT_TREINO)['access_token']
        assert owner not in previous
        previous.add(owner)
        server = bridge(token, owner)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            client(web, owner, token, False)
            owner_filter = auth.literal(owner)
            legacy = auth.sql("select payload from public.miau_backups where user_id="
                              + owner_filter + " and app_id='miau-treino'")
            modern = auth.sql('select payload from public.miau_treino_backups_v2 where user_id=' + owner_filter)
            assert json.loads(legacy)['version'] == 1
            assert json.loads(modern) == {**json.loads(legacy), 'version': 2}
            assert json.loads(legacy)['data']['history'][0]['id'] == 'real-auth-workout'
            assert auth.sql('select count(*) from miau_treino_lane_candidate.import_receipt where user_id='
                            + owner_filter) == '1'
            auth.ok(auth.call('auth', 'DELETE', '/user/oauth/grants?client_id='+treino, ordinary), 204)
            client(web, owner, token, True)
            assert auth.claims(token)['exp'] > time.time(), 'revoked token expired during test'
            assert auth.sql("select payload from public.miau_backups where user_id="
                            + owner_filter + " and app_id='miau-treino'") == legacy
            assert auth.sql('select payload from public.miau_treino_backups_v2 where user_id='
                            + owner_filter) == modern
            assert auth.sql('select count(*) from miau_treino_lane_candidate.import_receipt where user_id='
                            + owner_filter) == '1'
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=5)
    assert auth.sql('select count(*) from public.miau_treino_backups_v2') == '2'


if __name__ == '__main__':
    # Reuse the exact pinned local network, Auth, SQL, signing and cleanup.
    # Original standalone gate remains unchanged.
    auth.verify = combined_verify
    auth.main()
