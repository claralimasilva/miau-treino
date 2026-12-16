// Invoked by a private pg_cron job. No service key is sent to the app.
import { decode } from "npm:jpeg-js@0.4.4";

const base = Deno.env.get("SUPABASE_URL")!;
const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const auth = { apikey: service, Authorization: "Bearer " + service };
const bucket = "gymiau-posts";
type Task = { id: string; object_path: string; archive_path: string; kind: string; action: "archive" | "delete" };
async function rpc(token: string, operation: string, post_id?: string) {
  const r = await fetch(base + "/rest/v1/rpc/gymiau_maintenance", {
    method: "POST", headers: { ...auth, "Content-Type": "application/json" },
    body: JSON.stringify({ token_arg: token, operation, ...(post_id ? { post_id } : {}) }),
  });
  if (!r.ok) throw new Error("maintenance RPC failed");
  return await r.json();
}
function objectUrl(path: string) {
  if (!/^[0-9a-f-]{36}\/[0-9a-f-]{36}(?:-small)?\.(?:png|jpg)$/.test(path)) throw new Error("invalid object path");
  return base + "/storage/v1/object/" + bucket + "/" + path;
}
async function remove(path: string) {
  const response = await fetch(objectUrl(path), { method: "DELETE", headers: auth });
  if (!response.ok && response.status !== 404) throw new Error("storage delete failed");
}
async function validateArchive(task: Task) {
  const response = await fetch(objectUrl(task.archive_path).replace("/object/", "/object/authenticated/"), { headers: auth });
  if (!response.ok) throw new Error("archive unavailable");
  const bytes = new Uint8Array(await response.arrayBuffer());
  if (bytes.length === 0 || bytes.length > 2 * 1024 * 1024) throw new Error("invalid archive size");
  const image = decode(bytes, { useTArray: true, maxResolutionInMP: 2, maxMemoryUsageInMB: 32 });
  const limit = task.kind === "workout" ? 800 : 480;
  if (!image.width || !image.height || Math.max(image.width, image.height) > limit) throw new Error("invalid archive dimensions");
}
Deno.serve(async (request: Request) => {
  if (request.method !== "POST") return new Response(null, { status: 405 });
  const token = request.headers.get("x-gymiau-maintenance") ?? "";
  if (!/^[0-9a-f-]{72}$/.test(token)) return new Response(null, { status: 403 });
  let tasks: Task[];
  try { tasks = await rpc(token, "list"); }
  catch { return new Response(null, { status: 403 }); }
  let done = 0, failed = 0;
  for (const task of tasks) {
    try {
      if (task.action === "delete") {
        await remove(task.object_path);
        await remove(task.archive_path);
      } else {
        await validateArchive(task);
        const switched = await rpc(token, "switch", task.id);
        if (switched.path !== task.object_path) throw new Error("path mismatch");
        await remove(task.object_path);
      }
      done++;
    } catch { failed++; }
  }
  // Separate bucket; only permanently retired or expired banner versions.
  try {
    const response = await fetch(base + "/rest/v1/rpc/gymiau_banner_cleanup", {
      method: "POST", headers: { ...auth, "Content-Type": "application/json" },
      body: JSON.stringify({ token_arg: token }),
    });
    if (!response.ok) throw new Error("banner cleanup RPC failed");
    const paths: string[] = await response.json();
    for (const path of paths) {
      try {
        if (!/^[0-9a-f-]{36}\\/[0-9a-f-]{36}\\.jpg$/.test(path)) throw new Error("invalid banner path");
        const removed = await fetch(base + "/storage/v1/object/gymiau-banners/" + path, {
          method: "DELETE", headers: auth,
        });
        if (!removed.ok && removed.status !== 404) throw new Error("banner delete failed");
        done++;
      } catch { failed++; }
    }
  } catch { failed++; }
  return Response.json({ done, failed }, { status: failed ? 207 : 200 });
});
