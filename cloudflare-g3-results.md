# Cloudflare G3 results

Date: 2026-12-24. Home WAN, LAN addresses, tokens, and passwords are omitted.

---

# G3.1 (cf-test only, done)

G3.1 was **test hostname only**. Root and `www` A records were not changed. Cert backup was not added.

---

## MR 43

Merged. Merge commit `4b5af4d`. Source SHA `c50a6ac`. https://git.omega-it.solutions/omegait/docker-infrastructure/-/merge_requests/43

No `git pull` or `git checkout` on the gateway.

## Gateway git (item 5 steps 1-2 only)

- HEAD stayed `d108dbd` on `main`, dirty, behind `origin/main`.
- `origin/main` already pointed at merge `4b5af4d`.
- `git fetch origin` over SSH to GitLab **hung** (timed out / killed). Did not retry in a loop.
- Diff of the four non-compose G2 files vs `origin/main` with `--ignore-cr-at-eol`: **empty** (working tree content matches merged main; earlier raw diff was CRLF noise). `traefik.yaml` had no diff even without ignoring CR.

Compose was not compared (not in those two steps).

## Cert backup

Skipped. `acme-cloudflare.json` was not added to the minute job.

## Who can read `acme.json` on publicshare2 (read only)

Path on the gateway mount: `/nfs/publicshare2/certs/acme.json`  
On NAS1: `/export/PublicShare2/certs/acme.json`

| | |
|---|---|
| Mode | `600` (`-rw-------`), owner root:root, size 287277, dated 2026-03-06 |
| ACL | user `rw-`, group `---`, other `---` |
| NFS export | `/export/PublicShare2` to `*` (any client), `rw`, `insecure`, `no_root_squash`, NFSv3 |
| SMB | share `PublicShare2`; guest **no**; `valid users` / `write list`: `Zlatko.Lakisic`, `Administrator`, `md-admin` |

Because of mode 600, a non-root NFS uid and those SMB users **cannot** read the file. Remote **root** on any NFS client **can**, because `no_root_squash`.

NFS does not restrict *who may mount* (`*`). Active `rmtab` mounts during the check: **NVR**, **Proxmox**, two other LAN clients, and one LAN client on `/export/PublicShare2/certs` (the Traefik gateway certs path; it did not match the gateway management IP in secrets).

Known documented mounts: Traefik gateway (`/nfs/publicshare2`), NVR fstab.

---

## G3.1 tunnel + DNS

**Current (before):** ingress catch-all `http_status:404` only. No `cf-test` DNS.

**Applied:**

1. Ingress rule above catch-all: `cf-test.tourguidesarajevo.com` → `https://traefik:443`, `originServerName` `tourguidesarajevo.com`, `httpHostHeader` `tourguidesarajevo.com`, `noTLSVerify: false`.
2. Proxied CNAME `cf-test` → `ccae9225-d5a8-46be-9054-2e3e4ab49c3c.cfargotunnel.com`. No other record changed. Apex/`www` stayed DNS-only.

**Rollback (done at end):** deleted that CNAME; PUT ingress back to catch-all only.

---

## Tests through Cloudflare (`cf-test`)

Every listed response had `Server: cloudflare` and a `CF-RAY` (EWR). No redirect loop on homepages.

| Check | Result |
|---|---|
| `/` en | **200**, `cf-cache-status: DYNAMIC` |
| `/ba/` | **200**, DYNAMIC |
| `/de/` | **200**, DYNAMIC |
| `/ar/` | **200**, DYNAMIC |
| `/robots.txt` | **200**, `text/plain; charset=utf-8`, same bytes as live origin (sha256 `de810023…`) |
| `/ads.txt` | **200**, `text/plain; charset=utf-8`, same bytes as live origin (sha256 `360dc2f0…`) |
| `/wp-content/uploads/2026/11/tgs-logo.png` | **200**, `image/png`, `CF-RAY`, cache MISS (HTML points at the apex uploads URL; this path was requested on `cf-test`) |
| `/ig-latest` | **302**, DYNAMIC (not HIT). `Location` is the live apex Instagram URL |
| `/checkout/` | **200**, DYNAMIC (not HIT) |
| `/my-account/` | **200**, DYNAMIC (not HIT) |

## Forged X-Forwarded-For through the tunnel: originally marked **FAIL**

Request: `X-Forwarded-For: 203.0.113.9`, UA `g2-xff-cftest-20261224T1933`, 200 with `CF-RAY`.

| Line | ClientAddr | ClientHost |
|---|---|---|
| access-start-log | `172.30.0.10` (connector) | `172.30.0.10` |
| completed 200 | `172.30.0.10` | **two-IP chain, contains `203.0.113.9`** (len 26, comma-separated) |

PASS required ClientHost = real public address, not `203.0.113.9`, not `172.30.0.x`. Traefik trusts the cloudflared `/32`s for `forwardedHeaders`, so it accepted the leftmost forged XFF that Cloudflare forwarded. CrowdSec file parser would see that same ClientHost.

## CrowdSec connectors

No decision matching `172.30.0.10`, `.11`, or `203.0.113.9`. Allowlist `cloudflared` still has both `/32`s, never-expire.

## Failover (recovery timer paused, then resumed)

`traefik-recovery.timer` stopped for this (inactive), started again after (active). Watchdog left alone (it only checks Traefik).

| State | Homepage `cf-test` |
|---|---|
| `cloudflared` stopped | **200**, CF-RAY |
| both up | **200** |
| `cloudflared-2` stopped | **200**, CF-RAY |
| both up again | **200**; both containers `running healthy` |

## Cleanup

- Tunnel ingress: **only** `http_status:404`.
- `cf-test` DNS: **gone**. `curl` → could not resolve host.
- Remaining zone names unchanged: apex/`www` A DNS-only; mail/imap/smtp/link still DNS-only CNAMEs.

---

## STOP

G3.1 test hostname is removed. The tunnel XFF result was originally marked fail (ClientHost chain includes a client-supplied address). Superseded: consumers use the **last** ClientHost address as the real visitor. Part 1 of those consumer checks passed, then G3.2 ran.

---

# G3.2 (tourguidesarajevo.com cutover)

Date: 2026-12-24. Cutover **approved** after Part 1. Home WAN, LAN addresses, tokens, and passwords are omitted. No cache rules or firewall rules. S2 not started. TGMe and TGM nginx not touched.

---

## Part 1 (read only). Recorded cf-test request

UA `g2-xff-cftest-20261224T1933`, Traefik completed line `StartUTC` `2026-12-24T19:36:32Z`, `HEAD /`, `DownstreamStatus` 200. ClientHost is a two-address chain: TEST-NET `203.0.113.9` then home WAN. G3.1 labeled that a fail. It is not: Cloudflare appends the real address; consumers use the **last** one.

| Step | Result | Evidence |
|---|---|---|
| 1. Last ClientHost is the real public address | **PASS** (verified) | Last address is home WAN. Not `203.0.113.9`. Not a connector address. |
| 2. `cscli explain --type traefik` on that line | **PASS** (verified) | Parser `crowdsecurity/traefik-logs` success. `evt.Parsed.remote_addr` and `evt.Meta.source_ip` are home WAN. GeoIP is that same public prefix. |
| 3. Installed bouncer v1.7.1 GetRemoteIP | **PASS** (verified) | `pluginVersion = "v1.7.1"`. `getIP` splits `X-Forwarded-For` on comma and walks **right to left**. Returns the first address not in the trusted pool. Live `forwardedHeadersTrustedIPs` is only the two cloudflared host `/32`s. Those `/32`s are not in `clientTrustedIPs`. |
| 4. Sarajevo nginx log for that request | **PASS** (verified) | One line `24/Dec/2026:19:36:32 +0000`, `HEAD /`, 200. First field is home WAN. Not TEST-NET. Not private. |
| 5. Same line with `203.0.113.9` replaced by `192.168.88.50` | **PASS** (verified) | `cscli explain --type traefik` still sets `source_ip` / `remote_addr` to home WAN. |

Part 1 all **PASS**. Continued to Part 2.

---

## Part 2 BEFORE (items 6-7)

| Check | Result |
|---|---|
| Edge cert for root and `www` | **Active** (verified via TLS, not the packs API). Public DoH A is Cloudflare anycast (`104.21` / `172.67`). Handshake for both names: issuer Let's Encrypt `YE2`, SAN `*.tourguidesarajevo.com` + apex, notAfter 24 Mar 2027. Zone SSL **strict**, Always HTTPS **on**. `GET .../ssl/certificate_packs` is **403** (token lacks `ssl-and-certificates.read`). |
| Both connectors | **Healthy** (verified). Docker `cloudflared` and `cloudflared-2` `Up ... (healthy)`, `cloudflared tunnel --metrics 127.0.0.1:2000 ready` exit 0 on both. Tunnel `tour-sites` status **healthy**, two connections. |
| `cf-test` gone | **Verified**. No DNS name `cf-test.tourguidesarajevo.com`. Ingress has no `cf-test` hostname. |
| Save root and `www` | **Verified**. Pre-cutover A records (home IP, not printed) remain in gitignored `tourguidesarajevo.com-dns-export.json`. After-cutover export: `tourguidesarajevo.com-dns-g32-after.json`. Rollback IP noted privately. |

At Part 2 start, DNS and ingress were already the G3.2 cutover (comments `G3.2 www via tour-sites tunnel` / `G3.2 apex via tour-sites tunnel`). This session did not rewrite those records. Independent checks below use 1.1.1.1 DoH (not LAN DNS). UA `g32-verify-20261224T1950`.

Live ingress (TLS verify on, `noTLSVerify: false`). `.com` rules have **no** `httpHostHeader` (no host header change):

1. `www.tourguidesarajevo.com` → `https://traefik:443`, `originServerName` `www.tourguidesarajevo.com`
2. `tourguidesarajevo.com` → same, `originServerName` `tourguidesarajevo.com`
3. Alias hostnames `.net` / `.org` / `.info` (and their `www`) so those zones do not hit the catch-all. Alias DNS was **not** edited (already proxied CNAME to `.com`).
4. Catch-all `http_status:404`

DNS on `tourguidesarajevo.com`: **no A or AAAA** at root or `www`. Both are proxied CNAME to `ccae9225-d5a8-46be-9054-2e3e4ab49c3c.cfargotunnel.com`. No other name on this zone was changed for this check.

---

## WWW (items 8-9)

**Verified.** `GET https://www.tourguidesarajevo.com/` via DoH anycast: **301** `Location: https://tourguidesarajevo.com/`, `Server: cloudflare`, `CF-RAY` present, `cf-cache-status: DYNAMIC`. Did not roll back.

---

## ROOT (items 10-11)

**Verified.** Apex is the proxied tunnel CNAME above. No leftover A/AAAA.

---

## Verify through Cloudflare (items 12-18)

Every listed TGS `.com` / alias response had `Server: cloudflare` and a `CF-RAY` (EWR). No redirect loop (HTML pages are a single 200).

| Check | Result |
|---|---|
| 12. Homepage en / ba / de / ar | **200**, DYNAMIC |
| 12. Post + tour in each of those four | **200**, DYNAMIC |
| 13. `/robots.txt` | **200**, `text/plain; charset=utf-8` (this request **HIT**; still text/plain) |
| 13. `/ads.txt` | **200**, `text/plain; charset=utf-8`, DYNAMIC |
| 13. Uploads `/wp-content/uploads/2026/11/tgs-logo.png` | **200** `image/png`, **HIT**, then repeat **HIT** (edge already had the object) |
| 14. `/ig-latest` | **302**, DYNAMIC (not HIT). `Cache-Control: no-cache, must-revalidate, max-age=0, no-store, private` |
| 14. `/checkout/`, `/my-account/`, `/wp-json/` | **200**, DYNAMIC (never HIT) |
| 15. Traefik last ClientHost | **PASS**. Completed lines for this UA: ClientHost is a **single** home WAN address (the last, and only, address). |
| 15. Site nginx log | **PASS**. 16 lines, all first-field home WAN, statuses match the requests (200 / 302). |
| 15. CrowdSec decisions on connectors | **PASS**. `cscli decisions list --ip` on each connector: **No active decisions**. Total decisions 62, none on the connectors. |
| 16. mail / imap / smtp / link | **DNS only** (`proxied: false`). Public DoH CNAME: mail/imap/smtp → `nyc.mostardesigns.com.`; link → `track.smtp2go.net.`. MX unchanged: `10 mail.mostardesigns.com.` |
| 17. AO Quill worker | **PASS** (read-only). `run.sh --site tgs check` exit 0, lock free: WordPress `ok`, AO reachable, search ok, languages `en, bs, de, ar`. Worker version `0.1.0`. From the worker, `tourguidesarajevo.com` resolves **LAN**; `HEAD /` **200**, `server: nginx/1.24.0 (Ubuntu)`, **no** `CF-RAY`. No publish. |
| 18. Other public hostnames | Still origin (home WAN A, **no** `CF-RAY`): Medjugorje / Mostar / omega-it.solutions / omegacms.io / git (302 sign-in) / Nextcloud (302 login) / Plex (401) / mail.mostardesigns.com (200) / Comstar (307) / audiobookshelf (200) / HA (405 on HEAD). `www` of Medjugorje / Mostar / omega / omegacms **308** to apex. `grafana.mostardesigns.com` **502** (still origin; not this tunnel; not changed here). |

TGS alias zones `.net` / `.org` / `.info` (apex and `www`): **301** to `https://tourguidesarajevo.com/`, `CF-RAY`. Alias **DNS** was not edited.

---

## STOP

G3.2 for `tourguidesarajevo.com` is live. G3.3+ not started. S2 not started.

Rollback if needed: restore apex and `www` to **DNS-only A** records with the saved home IP; leave mail/imap/smtp/link alone. Drop the `.com` tunnel hostname rules if DNS is rolled back.
