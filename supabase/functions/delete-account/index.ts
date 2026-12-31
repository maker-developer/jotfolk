// Deletes the caller's Jotfolk account and everything the server keeps for it.
//
// POST /functions/v1/delete-account   (Authorization: Bearer <the person's session token>)
// Body: {"confirm": "delete"}, so a stray request can't do it.
//
// Removing the user from Supabase Auth removes, by ON DELETE CASCADE, every row that belongs
// to it (profile, Jot usage, synced records). Files in Storage don't cascade, so what they
// published and the user's folders are emptied first. Answers 200 {"deleted": true}, or an error in the same
// shape as the jot function's.

import { createClient } from "npm:@supabase/supabase-js@2";

const url = Deno.env.get("SUPABASE_URL")!;
const secretKey = readKey("SUPABASE_SECRET_KEYS") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const publishableKey = readKey("SUPABASE_PUBLISHABLE_KEYS") ?? Deno.env.get("SUPABASE_ANON_KEY")!;
const admin = createClient(url, secretKey, { auth: { persistSession: false, autoRefreshToken: false } });
const auth = createClient(url, publishableKey, { auth: { persistSession: false, autoRefreshToken: false } });

/// Storage buckets where files are kept under a folder named after the user's id.
const USER_BUCKETS: string[] = ["user-files"];

function readKey(name: string): string | undefined {
  try {
    return JSON.parse(Deno.env.get(name) ?? "{}")["default"];
  } catch {
    return undefined;
  }
}

function failure(code: number, status: string, message: string): Response {
  return Response.json({ error: { code, message, status } }, { status: code });
}

async function emptyFolder(bucket: string, folder: string) {
  // Lists and removes in pages until the folder is empty.
  for (;;) {
    const { data, error } = await admin.storage.from(bucket).list(folder, { limit: 1000 });
    if (error) throw error;
    if (!data || data.length === 0) return;
    const files = data.filter((item) => item.id).map((item) => `${folder}/${item.name}`);
    const folders = data.filter((item) => !item.id).map((item) => `${folder}/${item.name}`);
    for (const sub of folders) await emptyFolder(bucket, sub);
    if (files.length > 0) {
      const { error: removeError } = await admin.storage.from(bucket).remove(files);
      if (removeError) throw removeError;
    } else if (folders.length === 0) {
      return;
    }
  }
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return failure(405, "INVALID_ARGUMENT", "Use POST.");

  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return failure(401, "UNAUTHENTICATED", "Sign in again.");
  const { data: claimsData, error: claimsError } = await auth.auth.getClaims(token);
  const claims = claimsData?.claims;
  if (claimsError || !claims?.sub || claims.role !== "authenticated") {
    return failure(401, "UNAUTHENTICATED", "Sign in again.");
  }
  const userId = String(claims.sub);

  let body: { confirm?: unknown } = {};
  try {
    body = await req.json();
  } catch {
    // Handled below.
  }
  if (body.confirm !== "delete") return failure(400, "INVALID_ARGUMENT", "Confirm the deletion.");

  try {
    // Pages they published are kept by their link's name, not in a folder of theirs, and anyone
    // can open them: they go first.
    const { data: pages, error: pagesError } = await admin.from("published_pages").select("slug").eq("owner_id", userId);
    if (pagesError) throw pagesError;
    const copies = (pages ?? []).map((page) => `${page.slug}.html`);
    for (let at = 0; at < copies.length; at += 500) {
      const { error: copiesError } = await admin.storage.from("published").remove(copies.slice(at, at + 500));
      if (copiesError) throw copiesError;
    }
    for (const bucket of USER_BUCKETS) await emptyFolder(bucket, userId);
  } catch (error) {
    console.error("storage", error);
    return failure(500, "DELETE_FAILED", "The account couldn't be deleted. Try again in a minute.");
  }

  const { error } = await admin.auth.admin.deleteUser(userId);
  if (error) {
    // Already gone counts as done.
    if (error.status === 404) return Response.json({ deleted: true });
    console.error("delete", error);
    return failure(500, "DELETE_FAILED", "The account couldn't be deleted. Try again in a minute.");
  }
  return Response.json({ deleted: true });
});
