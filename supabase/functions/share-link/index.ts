// The link someone sends to share a page: opens it in Jotfolk.
//
// GET /functions/v1/share-link?t=<token>   (no session: anyone can open the link)
//
// Answers a redirect to jotfolk://share/<token>, which the app takes (it asks the server to
// join with that token, so the link only works for someone signed in to Jotfolk). Supabase
// serves functions' HTML as plain text on its own domain, so this is a redirect, not a page.
// Deployed with verify_jwt = false. Reads nothing: whether the token is good is the app's
// call to share_join.

Deno.serve((request) => {
  const token = new URL(request.url).searchParams.get("t") ?? "";
  if (!/^[A-Za-z0-9]{1,128}$/.test(token)) {
    return new Response("This link isn't right. Ask for a new one.", {
      status: 400,
      headers: { "Content-Type": "text/plain; charset=utf-8" },
    });
  }
  return new Response(null, {
    status: 302,
    headers: { Location: `jotfolk://share/${token}`, "Cache-Control": "no-store" },
  });
});
