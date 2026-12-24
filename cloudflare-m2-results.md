# Cloudflare M2 results — tourguidemedjugorje.com

Date: 2026-12-24. Home WAN, LAN addresses, tokens, and passwords are omitted. Sarajevo and Mostar were not changed.

Rollback for apex/`www` (DNS-only A to the current home IP) is saved at `.cursor/secrets/cloudflare-m1/m2-dns-rollback.json`. It was **not** used. Mail/imap/smtp/link/MX were not changed.

---

# PART 1. Cutover

## 1. Connectors, origin cert, rollback save

| Check | Result |
|---|---|
| Both `tour-sites` connectors | **healthy** (`running`, healthcheck ready). Still healthy after the Traefik recreate. |
| Origin cert before cutover | Let’s Encrypt YR2, CN `tourguidemedjugorje.com`, SAN apex+www, 2026-11-14 → 2027-02-12 |
| Rollback file | Saved. Pre-cutover apex/`www` were A to home IP (orange cloud). Rollback instruction: same A, **DNS only**, not proxied. |

## 2. CrowdSec vs Cloudflare

74 decisions on the bouncer at cutover. **0** were Cloudflare addresses. **Nothing deleted.**

After traffic: `cscli decisions list` on both connector addresses: **No active decisions**.

## 3. Tunnel ingress

Remotely managed `tour-sites`. Sarajevo rules kept. Medjugorje added **above** the catch-all, each its own `originServerName`, TLS verification on, no `httpHostHeader` rewrite:

1. `www.tourguidesarajevo.com` → `https://traefik:443`
2. `tourguidesarajevo.com` → `https://traefik:443`
3. `www.tourguidemedjugorje.com` → `https://traefik:443` (`originServerName` www)
4. `tourguidemedjugorje.com` → `https://traefik:443` (`originServerName` apex)
5. catch-all `http_status:404`

`warp-routing` left disabled. Mostar is not on this tunnel.

## 4–5. DNS cutover

`www` then apex: deleted leftover A/AAAA, proxied CNAME to `ccae9225-d5a8-46be-9054-2e3e4ab49c3c.cfargotunnel.com`.

| Name | After | Comment |
|---|---|---|
| `www.tourguidemedjugorje.com` | proxied CNAME | `M2 www via tour-sites tunnel` |
| `tourguidemedjugorje.com` | proxied CNAME | `M2 apex via tour-sites tunnel` |
| leftover A/AAAA at root/`www` | **0** | |
| mail, imap, smtp, link | DNS-only CNAME, unchanged | nyc / smtp2go |
| MX | `10 mail.mostardesigns.com.` unchanged | |

`www` test (DoH + `--resolve`): **301** `Location: https://tourguidemedjugorje.com/`, `Server: cloudflare`, `CF-RAY` present. No rollback.

## 6. Verify through Cloudflare (DoH + `--resolve`)

UA `m2-cutover-20261224T2112`. Homepages, one post, and one tour in en/ba/de/ar/it: **200**, `CF-RAY`, `cf-cache-status: DYNAMIC`.

| Check | Result |
|---|---|
| `/robots.txt` | **200** `text/plain; charset=utf-8` (MISS then HIT on later fetch) |
| `/ads.txt` | **200** `text/plain; charset=utf-8` DYNAMIC |
| uploads image | `/wp-content/uploads/2026/11/tgme-site-icon-512-1-32x32.png` **200 HIT** on repeat |
| `/ig-latest` | **302** DYNAMIC (not HIT) |
| `/checkout/`, `/my-account/`, `/wp-json/` | **200** DYNAMIC, **never HIT** |
| Traefik `ClientHost` last address | Visitor restored as home WAN on 17 origin 200/301/302 lines. 9 lines showed a Cloudflare IPv4 (same XFF-last-hop mix as G3.1; not treated as a fail). Connector TCP lines are the edge hop. LAN lines are the AO worker. |
| Origin nginx first field | 17/30 hits home WAN; remainder Cloudflare IPv4 |
| CrowdSec on connectors | none |
| mail/imap/smtp/link/MX | unchanged (see table above) |
| AO Quill worker | LAN pin still in place. `GET https://tourguidemedjugorje.com/` from the worker: **200**, `server: nginx/1.24.0 (Ubuntu)`, **no** `CF-RAY`. `run.sh --site tgme check` **skipped** (flock) because a Mostar `language-site` (tr_TR) holds the lock; that job was **not** interrupted. Same binary with `tgme.env`: `wordpress ok`, AO reachable, search ok, languages `en, bs, de, ar, it`. |
| Sarajevo | **200**, `CF-RAY`. `www` **301** to apex, `CF-RAY`. |
| Mostar | still origin (home IP, no `CF-RAY`), **200** / www **301**. Untouched. |

No Part 1 check failed for 5 minutes. No DNS rollback.

---

# PART 2. Certificate

UTC blackout windows were clear (apply ~21:08 UTC).

## 7. Staging

Temporary router `acme-test.tourguidemedjugorje.com`, `certresolver: cloudflare-staging`, **no DNS record**, probed with SNI + `127.0.0.1:443` (`--resolve`).

Issued: Let’s Encrypt **(STAGING) Dastardly Durum YR1**, CN `acme-test.tourguidemedjugorje.com`, 2026-12-24 → 2027-02-26.

The DNS token **can** write this zone. Test YAML deleted (`_acme-test*` gone).

## 8. Production resolver

1. Paused MikroTik `traefik-watchdog` and `traefik-recovery.timer`.
2. Live `tourguidemedjugorje.com.yml`: apex `certresolver` `omegaresolver` → `cloudflare` only. Aliases still `omegaresolver`. www still `tls: {}`.
3. Backed up `/nfs/letsencrypt/acme.json` → `acme.json.m2-before-cloudflare-1798146532`.
4. Removed **only** omega certificate `main=tourguidemedjugorje.com` SAN www. Omega store then 52 certs.
5. `docker compose up -d --no-deps --force-recreate traefik` once. Started in ~12s.
6. Resumed timer (**active** / enabled) and watchdog (`disabled=false`).

No `git pull` / `git checkout` on the gateway. YAML was copied onto the live file.

## 9. New cert and recheck

Origin/SNI `tourguidemedjugorje.com`:

- Issuer Let’s Encrypt **YR1** (not staging)
- CN `tourguidemedjugorje.com`
- SAN `tourguidemedjugorje.com`, `www.tourguidemedjugorje.com`
- 2026-12-24 20:11:04 GMT → 2027-03-24 20:11:03 GMT

Public HTTPS probe: all listed hostnames answered (Sarajevo still Cloudflare, Medjugorje apex 200, aliases 301, Mostar unchanged). `grafana.mostardesigns.com` **502** is the existing comstar backend health miss, not this change.

Mail TCP 25/587/993: **listening** on the gateway after recreate. This workstation’s connect to the public mail names is `ConnectionRefused` (hairpin), same as G2; not a Traefik bind failure.

Repeat Cloudflare matrix: homepages/posts/tours 200, robots HIT, ads DYNAMIC, image HIT, ig 302, checkout/account/wp-json DYNAMIC, mail DNS unchanged, Sarajevo 200+RAY.

No 3-minute failure. No cert rollback.

---

# PART 3. Aliases

All four Medjugorje zones are **active** (`.org` is no longer pending).

Live apex/`www` on `.net`, `.org`, and `.info` were already **proxied CNAME → `tourguidemedjugorje.com`** (comments still say `M1 DNS-only A during NS switch`). This session did **not** convert those records; it tested them one zone at a time.

Path `/travel-services/herzegovina-tour/?utm=m2&x=1` → `Location: https://tourguidemedjugorje.com/travel-services/herzegovina-tour/?utm=m2&x=1`, **301**, `CF-RAY` on:

- `tourguidemedjugorje.net` and www
- `tourguidemedjugorje.org` and www
- `tourguidemedjugorje.info` and www

HTTPS did not fail. Nothing set back to DNS-only.

---

# PART 4. Git

Worktree `D:\Projects\docker-infrastructure-m2` from `origin/main`. One file: apex `certresolver: cloudflare`.

- Branch: `feat/medjugorje-cloudflare-resolver`
- Commit: `e8080da` — *Move the Medjugorje apex router onto the Cloudflare DNS-01 resolver.*
- MR **!45** opened, **not merged**: https://git.omega-it.solutions/omegait/docker-infrastructure/-/merge_requests/45

Gateway git was not fetched, checked out, or pulled. Local `fix/fail2ban-tgm-4xx-only` leftovers were not committed.
