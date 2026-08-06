# Short links on techheart.life

The documented install command is:

```bash
curl -fsSL techheart.life/arch | bash
```

That works because `techheart.life/arch` **redirects** to the raw file in this
repo. Nothing is copied to the web server — GitHub stays the single source of
truth, so pushing here is all it takes to update what users get.

## Why a redirect and not a copy

Three options were on the table:

| | Command | Downside |
|---|---|---|
| **Redirect** ✅ | `curl -fsSL techheart.life/arch \| bash` | needs `-L` (already in `-fsSL`) |
| Proxy (`proxy_pass`) | `curl -fsS techheart.life/arch \| bash` | nginx resolves GitHub's IP at start-up and caches it; a GitHub IP change silently breaks the install until nginx is reloaded |
| Copy the file to the web root | `curl -fsS techheart.life/arch \| bash` | two copies to keep in sync — the exact failure mode this project has already hit |

The redirect saves two characters over the proxy and cannot go stale. nginx
never talks to GitHub at all.

## nginx / openresty

techheart.life runs a Next.js app behind openresty. Next.js is a catch-all
prefix location, so these use `location =` (exact match), which nginx always
matches **before** any prefix location regardless of order in the file.

Add inside the `server { }` block for techheart.life:

```nginx
# ── TechHeart Arch installer short links ────────────────────────────────
# Single source of truth is GitHub; these are redirects, not copies.
set $th_arch "https://raw.githubusercontent.com/Paulie420/2027-arch_with_sauce/main";

location = /arch {
    return 302 $th_arch/techheart-arch-install.sh;
}

location = /arch-post {
    return 302 $th_arch/techheart-arch-postinstall.sh;
}

location = /arch/guide {
    return 302 $th_arch/docs/TechHeart-Arch-Guide.pdf;
}
```

Then:

```bash
sudo nginx -t && sudo systemctl reload nginx    # or: openresty -t && openresty -s reload
```

**302, not 301.** A 301 is permanent and gets cached by browsers and proxies
more or less forever — if the repo ever moves or is renamed, a cached 301
keeps sending people to a dead URL with no way to fix it from your end.

## Verifying

```bash
curl -sS -o /dev/null -w '%{http_code} -> %{redirect_url}\n' techheart.life/arch
# expect: 301 -> https://techheart.life/arch      (the http->https hop)

curl -sSL -o /dev/null -w '%{url_effective}\n' techheart.life/arch
# expect: .../main/techheart-arch-install.sh

curl -fsSL techheart.life/arch | head -3
# expect: the script's shebang and comment header

curl -fsSL techheart.life/arch | bash -s -- --help
# expect: the flag list — proves the whole pipeline end to end
```

The last one is the real test: if it prints the usage block, the command in
the README works exactly as written.

## If you would rather not touch nginx

GitHub Pages on this repo with a `CNAME` of `arch.techheart.life` would give
`curl -fsSL arch.techheart.life | bash` with no server config — but it needs
a DNS record and a `gh-pages` setup, and it is two characters longer. The
nginx block above is less work.
