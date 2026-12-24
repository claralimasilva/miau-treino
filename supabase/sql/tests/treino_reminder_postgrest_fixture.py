"""Disposable CI PostgREST fixture; hard-coded loopback and synthetic identities."""
import base64
import concurrent.futures
import datetime as dt
import hashlib
import hmac
import json
import os
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from zoneinfo import ZoneInfo

BASE = "http://127.0.0.1:3000"
SECRET = os.environ["PGRST_JWT_SECRET"].encode()
assert len(SECRET) >= 32
USER_A = "00000000-0000-0000-0000-000000000001"
USER_B = "00000000-0000-0000-0000-000000000002"


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def token(role):
    header = b64url(json.dumps({"alg": "HS256", "typ": "JWT"}).encode())
    payload = b64url(json.dumps({"role": role, "sub": USER_A, "exp": int(time.time()) + 300}).encode())
    signed = f"{header}.{payload}".encode()
    return f"{header}.{payload}.{b64url(hmac.new(SECRET, signed, hashlib.sha256).digest())}"


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


OPENER = urllib.request.build_opener(NoRedirect())


def request(path, role="service_role", method="POST", body=None, *, invalid=False):
    assert path.startswith("/") and not path.startswith("//")
    headers = {"Prefer": "return=representation", "Accept": "application/json"}
    if role:
        signed = token(role)
        if invalid:
            signed = signed.rsplit(".", 1)[0] + ".invalid"
        headers["Authorization"] = "Bearer " + signed
    payload = None
    if method in ("POST", "PATCH"):
        headers["Content-Type"] = "application/json"
        payload = json.dumps(body if body is not None else {}).encode()
    req = urllib.request.Request(BASE + path, data=payload, headers=headers, method=method)
    try:
        with OPENER.open(req, timeout=10) as response:
            raw = response.read()
            return response.status, json.loads(raw) if raw else None
    except urllib.error.HTTPError as error:
        return error.code, None


def ok(path, role="service_role", method="POST", body=None):
    status, result = request(path, role, method, body)
    assert 200 <= status < 300, f"{path.split('?')[0]}: HTTP {status}"
    return result


REGISTER = "/rpc/miau_treino_register_push_with_revision"
CLAIM = "/rpc/miau_treino_claim_push_with_day"
TABLE = "/miau_treino_web_push"
# Same date and schedule, rapid repeated registration must rotate revision.
now = dt.datetime.now(dt.timezone.utc) + dt.timedelta(hours=1)
minute = now.hour * 60 + now.minute
day = now.isoweekday()
payload = {
    "actor": USER_A, "ep": "https://web.push.apple.com/fixture-postgrest-a",
    "pk": "A" * 87, "ak": "B" * 22, "workout_minute": minute,
    "workout_days": [day], "timezone_name": "UTC",
}
# Explicit denial with valid inputs via actual REST JWT role switching.
for role in (None, "anon", "authenticated"):
    for path, method, body in ((CLAIM, "POST", {}), (REGISTER, "POST", payload), (TABLE, "GET", None)):
        status, _ = request(path, role=role, method=method, body=body)
        assert status in (401, 403, 404), (role, path, status)
assert request(CLAIM, invalid=True)[0] in (401, 403)

first = ok(REGISTER, body=payload)
second = ok(REGISTER, body=payload)
assert first["id"] == second["id"]
old_revision = str(uuid.UUID(first["registration_revision"]))
new_revision = str(uuid.UUID(second["registration_revision"]))
assert old_revision != new_revision
assert request(REGISTER, body={**payload, "actor": USER_B})[0] in (401, 403)

legacy = ok(REGISTER, body={**payload, "actor": USER_B, "ep": "https://web.push.apple.com/fixture-postgrest-legacy"})
legacy_id = legacy["id"]
# Simulate an existing pre-migration registration; trigger excludes direct
# registration_revision, so this local service-only patch emulates null.
ok(TABLE + "?id=eq." + legacy_id, method="PATCH", body={"registration_revision": None})
rest = ok(REGISTER, body={**payload, "ep": "https://web.push.apple.com/fixture-postgrest-rest",
                          "workout_days": [day % 7 + 1]})
fortaleza_now = now.astimezone(ZoneInfo("America/Fortaleza"))
fortaleza = ok(REGISTER, body={
    **payload, "ep": "https://web.push.apple.com/fixture-postgrest-fortaleza",
    "workout_minute": fortaleza_now.hour * 60 + fortaleza_now.minute,
    "workout_days": [fortaleza_now.isoweekday()], "timezone_name": "America/Fortaleza",
})
due = {second["id"], legacy_id, fortaleza["id"]}
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
    responses = list(pool.map(lambda _: ok(CLAIM), range(2)))
claimed = [row for response in responses for row in response if row["id"] in due]
assert len(claimed) == 3 and {row["id"] for row in claimed} == due
assert not any(row["id"] == rest["id"] for response in responses for row in response)
for row in claimed:
    local = fortaleza_now if row["id"] == fortaleza["id"] else now
    assert row["workout_day"] == local.date().isoformat()
    end = dt.datetime.fromisoformat(row["workout_day_end"].replace("Z", "+00:00"))
    assert end == dt.datetime.combine(local.date() + dt.timedelta(days=1), dt.time(), tzinfo=local.tzinfo)
    expected = {second["id"]: new_revision, legacy_id: None, fortaleza["id"]: fortaleza["registration_revision"]}
    assert row["registration_revision"] == expected[row["id"]]
assert not any(row["id"] in due for row in ok(CLAIM))
assert not any(row["id"] in due for row in ok("/rpc/miau_treino_claim_push"))

# A delayed cleanup after renewal cannot delete a renewed row.
third = ok(REGISTER, body=payload)
assert third["id"] == second["id"] and third["registration_revision"] != new_revision
params = urllib.parse.urlencode({"id": "eq." + third["id"], "registration_revision": "eq." + new_revision})
assert ok(TABLE + "?" + params, method="DELETE") == []
rows = ok(TABLE + "?id=eq." + third["id"] + "&select=id,registration_revision", method="GET")
assert rows == [{"id": third["id"], "registration_revision": third["registration_revision"]}]
legacy_new = ok(REGISTER, body={**payload, "actor": USER_B, "ep": "https://web.push.apple.com/fixture-postgrest-legacy"})
assert legacy_new["id"] == legacy_id and legacy_new["registration_revision"]
assert ok(TABLE + "?id=eq." + legacy_id + "&registration_revision=is.null", method="DELETE") == []
# Owner explicit disable remains bounded; unlike automatic cleanup it uses owner.
assert ok(TABLE + "?id=eq." + third["id"] + "&user_id=eq." + USER_B, method="DELETE") == []
assert len(ok(TABLE + "?id=eq." + third["id"] + "&user_id=eq." + USER_A, method="DELETE")) == 1
print("PostgREST isolated fixture passed: role ACL, JWT, registration revision, concurrent claim, rest day, expiry, CAS and explicit owner removal.")
