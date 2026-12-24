// Only this function handles Miau Treino reminders. No arbitrary push payloads.
import webpush from "npm:web-push@3.6.7";

const base = Deno.env.get("SUPABASE_URL")!;
const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const publicKey = Deno.env.get("MIAU_TREINO_VAPID_PUBLIC") ?? "";
const privateKey = Deno.env.get("MIAU_TREINO_VAPID_PRIVATE") ?? "";
const subject = Deno.env.get("MIAU_TREINO_VAPID_SUBJECT") ?? "";
const cronSecret = Deno.env.get("MIAU_TREINO_PUSH_CRON_SECRET") ?? "";
const enabled = Deno.env.get("MIAU_TREINO_PUSH_ENABLED") === "true" &&
  !!publicKey && !!privateKey && !!subject && cronSecret.length >= 32;
const origins = new Set([
  "https://miau-treino.vercel.app",
  "https://claralimasilva.github.io",
]);

function responseHeaders(origin: string | null): Headers {
  const headers = new Headers({"Cache-Control": "no-store", "Vary": "Origin"});
  if (origin !== null && origins.has(origin)) {
    headers.set("Access-Control-Allow-Origin", origin);
    headers.set("Access-Control-Allow-Headers", "authorization, apikey, content-type, prefer");
    headers.set("Access-Control-Allow-Methods", "GET, POST, OPTIONS");
  }
  return headers;
}
const admin = {apikey: service, Authorization: "Bearer " + service, "Content-Type": "application/json"};
const table = base + "/rest/v1/miau_treino_web_push";
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
// Dated/interactive reminders remain OFF unless a small explicit server-side
// pilot allowlist is valid. No general-enable mode in this release.
const pilotValue = Deno.env.get("MIAU_TREINO_ATTENDANCE_PILOT_UIDS") ?? "";
const pilotIds = pilotValue.split(",").map(value => value.trim().toLowerCase());
const pilotEnabled = Deno.env.get("MIAU_TREINO_ATTENDANCE_MODE") === "pilot" &&
  pilotIds.length <= 8 && pilotIds.every(value => uuid.test(value));
const pilotAllowlist = new Set(pilotEnabled ? pilotIds : []);

type Job = {id: string; endpoint: string; p256dh: string; auth_key: string; workout_day: string; workout_day_end?: string; registration_revision: string | null};

function safeEndpoint(value: unknown): value is string {
  if (typeof value !== "string" || value.length > 2048) return false;
  try {
    const u = new URL(value);
    const host = u.hostname;
    return u.protocol === "https:" && !u.username && !u.password && !u.port &&
      !u.hash && !u.search && u.pathname.length > 1 &&
      (host === "fcm.googleapis.com" ||
       host === "updates.push.services.mozilla.com" ||
       host === "web.push.apple.com" || host.endsWith(".push.apple.com"));
  } catch { return false; }
}
function equalSecret(a: string, b: string) {
  if (a.length !== b.length || !b.length) return false;
  let diff = 0;
  for (let i = 0; i < b.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
async function rpc(name: string, payload: Record<string, unknown>) {
  const response = await fetch(base + "/rest/v1/rpc/" + name, {
    method: "POST", headers: admin, body: JSON.stringify(payload),
    signal: AbortSignal.timeout(10000),
  });
  if (!response.ok) throw new Error("rpc failed");
  return response.json();
}
// Explicit owner removal differs from automatic cleanup of a failed claim.
// The latter must never delete a renewed subscription sharing the same ID.
async function remove(id: string, selector: {owner: string} | {revision: string | null}) {
  const url = new URL(table);
  url.searchParams.set("id", "eq." + id);
  if ("owner" in selector) url.searchParams.set("user_id", "eq." + selector.owner);
  else url.searchParams.set("registration_revision", selector.revision === null ? "is.null" : "eq." + selector.revision);
  const response = await fetch(url, {method: "DELETE", headers: admin, signal: AbortSignal.timeout(10000)});
  if (!response.ok) throw new Error("delete failed");
}
// Call only AFTER Auth has verified the same bearer token and returned its user.
function isTraditionalSession(authorization: string, userId: string): boolean {
  try {
    const parts = authorization.slice(7).split('.');
    if (parts.length !== 3) return false;
    const base64 = parts[1].replace(/-/g, '+').replace(/_/g, '/');
    const payload = JSON.parse(atob(base64.padEnd(Math.ceil(base64.length / 4) * 4, '=')));
    return payload.sub === userId && payload.client_id == null;
  } catch { return false; }
}

async function actor(request: Request): Promise<string | null> {
  const authorization = request.headers.get("Authorization") ?? "";
  if (!authorization.startsWith("Bearer ") || authorization.length > 8192) return null;
  const response = await fetch(base + "/auth/v1/user", {
    headers: {apikey: service, Authorization: authorization},
    signal: AbortSignal.timeout(10000),
  });
  if (!response.ok) return null;
  const user = await response.json();
  return typeof user.id === "string" && uuid.test(user.id) && isTraditionalSession(authorization, user.id) ? user.id : null;
}
async function dispatch() {
  const jobs = await rpc("miau_treino_claim_push_with_day", {}) as Job[];
  let sent = 0, failed = 0;
  for (let i = 0; i < jobs.length; i += 5) {
    await Promise.all(jobs.slice(i, i + 5).map(async job => {
      try {
        if (!safeEndpoint(job.endpoint)) throw new Error("invalid endpoint");
        if (job.registration_revision !== null && (typeof job.registration_revision !== "string" || !uuid.test(job.registration_revision))) throw new Error("invalid registration revision");
        // Recheck existence immediately before sending; deletion may race
        // the request, so the service worker independently checks consent.
        const url = new URL(table);
        url.searchParams.set("id", "eq." + job.id);
        url.searchParams.set("expires_at", "gt." + new Date().toISOString());
        url.searchParams.set("registration_revision", job.registration_revision === null ? "is.null" : "eq." + job.registration_revision);
        url.searchParams.set("select", pilotEnabled ? "id,user_id" : "id");
        const active = await fetch(url, {headers: admin, signal: AbortSignal.timeout(10000)});
        if (!active.ok) return;
        const rows = await active.json();
        if (!Array.isArray(rows) || rows.length !== 1 || rows[0]?.id !== job.id) return;
        const owner = rows[0].user_id;
        const dated = !!job.registration_revision && pilotEnabled &&
          typeof owner === "string" && pilotAllowlist.has(owner.toLowerCase());
        // Never expose the pilot UID in payloads or logs. Non-pilot, gate-off,
        // legacy rows and unrecognized configuration always get plain reminders.
        await webpush.sendNotification(
          {endpoint: job.endpoint, keys: {p256dh: job.p256dh, auth: job.auth_key}},
          JSON.stringify({kind: "miau-treino-reminder", id: job.id, ...(dated ? {attendanceDay: job.workout_day,
            attendanceExpiry: job.workout_day_end, registrationRevision: job.registration_revision} : {})}),
          {vapidDetails: {subject, publicKey, privateKey}, TTL: 600, urgency: "normal", timeout: 8000},
        );
        sent++;
      } catch (error) {
        failed++;
        const status = (error as {statusCode?: number})?.statusCode;
        if (status === 404 || status === 410) {
          try { await remove(job.id, {revision: job.registration_revision}); } catch { /* expires automatically */ }
        }
      }
    }));
  }
  return {sent, failed};
}

Deno.serve(async request => {
  const origin = request.headers.get("Origin");
  const headers = responseHeaders(origin);
  const reply = (data: unknown, status = 200) => Response.json(data, {status, headers});
  const allowedOrigin = origin !== null && origins.has(origin);
  if (origin !== null && !allowedOrigin) return reply({error: "forbidden"}, 403);
  if (request.method === "OPTIONS") {
    return new Response(null, {status: 204, headers});
  }
  if (!enabled) return reply({error: "unavailable"}, 503);
  if (request.method === "GET") return reply({publicKey});
  if (request.method !== "POST") return reply({error: "method"}, 405);
  try {
    const cron = request.headers.get("x-miau-treino-push-cron");
    if (cron !== null) {
      if (!equalSecret(cron, cronSecret)) return reply({error: "forbidden"}, 403);
      return reply(await dispatch());
    }
    if (!allowedOrigin) return reply({error: "forbidden"}, 403);
    const user = await actor(request);
    if (!user) return reply({error: "unauthorized"}, 401);
    // Bound even chunked requests; never log or echo subscription secrets.
    const reader = request.body?.getReader();
    if (!reader) return reply({error: "invalid"}, 400);
    let size = 0;
    const chunks: Uint8Array[] = [];
    while (true) {
      const {done, value} = await reader.read();
      if (done) break;
      size += value.length;
      if (size > 8192) {
        await reader.cancel();
        return reply({error: "too-large"}, 413);
      }
      chunks.push(value);
    }
    const bytes = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.length; }
    const body = JSON.parse(new TextDecoder().decode(bytes));
    if (body.expected_user !== user) return reply({error: "forbidden"}, 403);
    if (body.operation === "disable" && typeof body.id === "string" && uuid.test(body.id)) {
      await remove(body.id, {owner: user});
      return reply({ok: true});
    }
    const s = body.subscription;
    const days = body.days;
    if (body.operation !== "register" || !safeEndpoint(s?.endpoint) ||
        typeof s?.keys?.p256dh !== "string" || !/^[A-Za-z0-9_-]{87}$/.test(s.keys.p256dh) ||
        typeof s?.keys?.auth !== "string" || !/^[A-Za-z0-9_-]{22}$/.test(s.keys.auth) ||
        !Number.isInteger(body.minute) || body.minute < 0 || body.minute > 1439 ||
        !Array.isArray(days) || !days.length || days.length > 7 ||
        new Set(days).size !== days.length ||
        days.some((d: unknown) => typeof d !== "number" || !Number.isInteger(d) || d < 1 || d > 7) ||
        typeof body.timezone !== "string" || body.timezone.length > 100) {
      return reply({error: "invalid"}, 400);
    }
    return reply(await rpc("miau_treino_register_push_with_revision", {
      actor: user, ep: s.endpoint, pk: s.keys.p256dh, ak: s.keys.auth,
      workout_minute: body.minute, workout_days: days, timezone_name: body.timezone,
    }));
  } catch {
    return reply({error: "request_failed"}, 400);
  }
});
