# Short links on techheart.life

The documented install command is:

```bash
curl -fsSL techheart.life/arch | bash
```

37 characters, against 105 for the raw GitHub URL it replaces.

## How it works

`techheart.life/arch` is a **307 redirect** to the raw file in this repo.
Nothing is copied to the web server — GitHub stays the single source of truth,
so pushing here is all it takes to change what users get.

techheart.life is a Next.js app, so the redirect lives in its `next.config.ts`
(**not** in nginx, and not in `src/proxy.ts`):

```ts
const archRepoRaw =
  "https://raw.githubusercontent.com/Paulie420/2027-arch_with_sauce/main";

async redirects() {
  return [
    { source: "/arch",       destination: `${archRepoRaw}/techheart-arch-install.sh`,     permanent: false },
    { source: "/arch-post",  destination: `${archRepoRaw}/techheart-arch-postinstall.sh`, permanent: false },
    { source: "/arch/guide", destination: `${archRepoRaw}/docs/TechHeart-Arch-Guide.pdf`, permanent: false },
  ];
}
```

Three details that matter:

- **Config redirects run before middleware** in Next's routing pipeline, so the
  onboarding gate in `src/proxy.ts` never sees these paths. No exclusion needed.
- **`permanent: false` gives a 307, not a 308.** A 308 is cached by clients
  semi-permanently; if the repo is ever renamed there would be no way to fix it
  from the server side.
- **`-L` is required**, and it is already in `-fsSL`. Port 80 on techheart.life
  redirects to HTTPS, so the `https://` prefix can be dropped from the command
  as well — `-L` follows both hops.

## Why a redirect and not a copy

| | Command | Downside |
|---|---|---|
| **Redirect** ✅ | `curl -fsSL techheart.life/arch \| bash` | needs `-L`, already present |
| Proxy / rewrite | `curl -fsS techheart.life/arch \| bash` | the site fetches from GitHub on every hit — a GitHub outage becomes a techheart.life outage, for two saved characters |
| Copy into `public/` | `curl -fsS techheart.life/arch \| bash` | two copies to keep in sync — the exact failure mode this project has already hit once |

## Deploying a change

The website is a separate repo (`Paulie420/techheart.life-new2026`) with its
own flow: edit on the Mac → push → pull on the LXC → rebuild.

```bash
# on the techheart.life LXC
cd ~/techheart.life && git pull
docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d --build
```

Note that a local `next build` on the Mac fails at the Tailwind/lightningcss
step — `node_modules` holds only the linux-x64 native binaries, because deps
are installed for the Docker target. That is expected and unrelated to these
redirects; the build that counts happens in Docker on the LXC.

## Verifying after deploy

```bash
curl -sS -o /dev/null -w '%{http_code} -> %{redirect_url}\n' techheart.life/arch
# expect: 307 -> https://raw.githubusercontent.com/.../techheart-arch-install.sh
#         (or 301 -> https://techheart.life/arch first, if you omit the scheme)

curl -fsSL techheart.life/arch | head -3
```

The second one is the real test: if it prints the script's shebang and banner
comment, the command in the README works exactly as written.
