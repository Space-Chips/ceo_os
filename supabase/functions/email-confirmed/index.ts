// Public, unauthenticated landing page shown when a user taps the "confirm
// your email" link from the signup email. Supabase verifies the token
// server-side and 302-redirects the browser here with the session in the
// URL fragment (never sent to this server — client-side JS below forwards it
// into the app via the `ceoos://` custom scheme).
//
// Deployed with --no-verify-jwt (see deploy command) since this is hit
// directly by an anonymous browser tab, not an authenticated API caller.

const html = `<!doctype html>
<html lang="fr">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>WakeApp — Email vérifié</title>
<style>
  :root { color-scheme: dark; }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    min-height: 100vh;
    display: flex;
    align-items: center;
    justify-content: center;
    background: #0b0d11;
    color: #f5f7fa;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
    padding: 24px;
  }
  .card {
    max-width: 420px;
    width: 100%;
    text-align: center;
  }
  .check {
    font-size: 56px;
    margin-bottom: 20px;
  }
  h1 {
    font-size: 24px;
    font-weight: 800;
    margin: 0 0 12px;
    letter-spacing: -0.4px;
  }
  p {
    font-size: 16px;
    line-height: 1.5;
    color: #b9c0cc;
    margin: 0 0 28px;
  }
  a.button {
    display: inline-block;
    width: 100%;
    padding: 15px 18px;
    border-radius: 16px;
    background: #ff8a3d;
    color: #14171c;
    font-weight: 700;
    font-size: 16px;
    text-decoration: none;
  }
  .hint {
    margin-top: 18px;
    font-size: 13px;
    color: #6c7482;
  }
</style>
</head>
<body>
  <div class="card">
    <div class="check">✅</div>
    <h1>Email vérifié !</h1>
    <p>Ton compte WakeApp est activé. Retourne dans l'app pour continuer ta configuration.</p>
    <a class="button" id="openApp" href="#">Ouvrir WakeApp</a>
    <p class="hint">L'app devrait s'ouvrir automatiquement dans un instant.</p>
  </div>
  <script>
    (function () {
      var fragment = window.location.hash || '';
      var deepLink = 'ceoos://auth/callback' + fragment;
      var link = document.getElementById('openApp');
      link.href = deepLink;
      // Best-effort auto-redirect; falls back to the manual button tap above
      // on browsers that block scripted navigation to a custom scheme.
      window.location.href = deepLink;
    })();
  </script>
</body>
</html>`;

Deno.serve(() => {
  return new Response(html, {
    headers: { 'Content-Type': 'text/html; charset=utf-8' },
  });
});
