# Cloudflare M3 results — tourguidemostar.com

Date: 2026-12-24. Home WAN, LAN addresses, tokens, and passwords are omitted. Sarajevo and Medjugorje were not changed.

Rollback for apex/`www` (DNS-only A to the current home IP) is saved at `.cursor/secrets/cloudflare-m1/m3-dns-rollback.json`. It was **not** used. Mail/smtp/link/MX were not changed.

**Step 10 is still open.** AO Quill was publishing Mostar (`--site main language-site` `https://tourguidemostar.com/ko/` `ko_KR`) for the whole cutover. Traefik was not restarted. Origin Let’s Encrypt YR1 is still valid to 2027-01-25. No MR (step 14 only if step 10 is done).

---

# PART A leftovers applied on continue

SPF: no `v=spf1` TXT existed on `tourguidemostar.com`. Added one DNS-only TXT, same as the other two sites:

`v=spf1 a:mail.mostardesigns.com include:spf.smtp2go.com ~all`

After add: **one** SPF record. Google site verification TXT left in place.

---

# 8. Zone and Cloudflare certificate (before any proxy)

All four Mostar zones **active**.

Cloudflare Universal SSL probed with SNI against Cloudflare anycast (no DNS change yet). All issued Let’s Encrypt, SAN apex + wildcard:

| Hostname | Edge cert |
|---|---|
| `tourguidemostar.com` | YE2, to 2027-03-24 |
| `tourguidemostar.net` | YE1, to 2027-03-24 |
| `tourguidemostar.org` | YE2, to 2027-03-24 |
| `tourguidemostar.info` | YE2, to 2027-03-24 |

Certificate packs API remains 403 for this token. Handshake is the check.

---

# 9. M2 Part 1 for Mostar

## Connectors, origin cert, CrowdSec

| Check | Result |
|---|---|
| Both `tour-sites` connectors | **healthy** (`running`, healthcheck ready) |
| Origin cert before cutover | Let’s Encrypt YR1, CN `tourguidemostar.com`, SAN apex+www, 2026-10-27 → 2027-01-25 |
| CrowdSec decisions vs Cloudflare | 100 decisions, **0** Cloudflare addresses. **Nothing deleted.** Connectors: no active decisions. |
| AO worker LAN pin | still present for all three tour sites |

## Tunnel ingress

Remotely managed `tour-sites`. Sarajevo and Medjugorje kept. Mostar added **above** the catch-all, each its own `originServerName`, TLS verification on, no `httpHostHeader` rewrite:

1. `www.tourguidesarajevo.com` → `https://traefik:443`
2. `tourguidesarajevo.com` → `https://traefik:443`
3. `www.tourguidemedjugorje.com` → `https://traefik:443`
4. `tourguidemedjugorje.com` → `https://traefik:443`
5. `www.tourguidemostar.com` → `https://traefik:443`
6. `tourguidemostar.com` → `https://traefik:443`
7. catch-all `http_status:404`

## DNS cutover

`www` then apex: deleted leftover A/AAAA, proxied CNAME to `ccae9225-d5a8-46be-9054-2e3e4ab49c3c.cfargotunnel.com`.

| Name | After | Comment |
|---|---|---|
| `www.tourguidemostar.com` | proxied CNAME | `M3 www via tour-sites tunnel` |
| `tourguidemostar.com` | proxied CNAME | `M3 apex via tour-sites tunnel` |
| leftover A/AAAA at root/`www` | **0** | |
| mail, smtp, link | DNS-only CNAME, unchanged | mail.mostardesigns.com / nyc / smtp2go |
| MX | `10 mail.mostardesigns.com.` unchanged | |

`www` test (DoH + `--resolve`): **301** `Location: https://tourguidemostar.com/`, `Server: cloudflare`, `CF-RAY` present. No rollback.

## Verify through Cloudflare (DoH + `--resolve`)

UA `m3-cutover-20261224T2157`. Homepages, one post, and one tour in en/ba/de/ar: **200**, `CF-RAY`, `cf-cache-status: DYNAMIC`.

| Check | Result |
|---|---|
| `/robots.txt` | **200** `text/plain; charset=utf-8`, SHA256 **byte-identical** to pre-cutover (`7c70ca7613e5…`) |
| `/ads.txt` | **200** `text/plain; charset=utf-8`, SHA256 **byte-identical** (`331ace0d7ef5…`) |
| uploads image | `/wp-content/uploads/2026/11/tgm-site-icon-512-1-32x32.png` **200 HIT** on first and repeat |
| `/ig-latest` | **302** DYNAMIC (nginx MISS expected) |
| `/transport/` | **200** DYNAMIC at Cloudflare (nginx HIT expected) |
| `/checkout/`, `/my-account/`, `/wp-json/` | **200** DYNAMIC, **never HIT** |
| mail/smtp/link/MX | unchanged (see table above) |
| SPF | public TXT includes the new record |
| Sarajevo | **200**, `CF-RAY`. `www` **301** to apex, `CF-RAY`. |
| Medjugorje | **200**, `CF-RAY`. `www` **301** to apex, `CF-RAY`. |

No Part 1 check failed. No DNS rollback.

---

# 10. Traefik / Cloudflare DNS-01 resolver — **open**

Skipped. AO Quill held `run.lock` on Mostar `ko_KR` (`--site main`) throughout. Job was not interrupted. Live `tourguidemostar.com.yml` still has apex `certresolver: omegaresolver`. No `--no-deps` recreate. Watchdog and recovery timer were not paused. No git / glab.

---

# 11. Aliases

Each alias zone was **active** with a live Universal SSL cert before proxying. Replaced DNS-only A with **proxied CNAME → `tourguidemostar.com`**.

Path `/travel-services/herzegovina-tour/?utm=m3&x=1` → `Location: https://tourguidemostar.com/travel-services/herzegovina-tour/?utm=m3&x=1`, **301**, `CF-RAY` on:

- `tourguidemostar.net` and www
- `tourguidemostar.org` and www
- `tourguidemostar.info` and www

HTTPS did not fail. Nothing set back to DNS-only.

---

# 12. Last ClientHost on connector lines

UA `m3-cutover-20261224T2157` in Traefik `access.log`:

| Slice | Count | Last ClientHost |
|---|---|---|
| Connector **complete** lines | 22 | **home WAN (real visitor)** on all 22 |
| Connector **start** lines | same requests | connector address (access-start-log logs `RemoteAddr` before XFF; expected) |
| Connector complete last ≠ visitor | **0** | |

A few complete lines had `ClientAddr` in Cloudflare space (`/ba/`, `/de/`, one `/`). Same orange-to-origin residue as M2/G3; **not** connector lines. Not treated as a fail.

Sarajevo and Medjugorje connector completes in the same UA also had last ClientHost = visitor.

---

# 13. fail2ban vs CrowdSec (read only, nothing changed)

`traefik-reqrate` matches `ClientAddr` on `tourguidemostar.com` 401/403/404. After the tunnel that address is a connector (`172.30.0.10` / `.11`). Those connectors sit inside fail2ban `ignoreip` `172.16.0.0/12`. The jail **no longer sees Mostar visitors**. Confirmed.

CrowdSec **does** cover Mostar:

- Mostar routers still use `crowdsec-bouncer@file`.
- Acquis is Traefik `access.log` (`type: traefik`).
- Parser `crowdsecurity/traefik-logs` sets `source_ip` to **last `ClientHost`**.
- On connector **complete** lines that is the real visitor (step 12).
- Collections enabled: `crowdsecurity/traefik`, `http-cve`, `http-dos`, `base-http-scenarios`.
- `cscli explain` of a synthetic Mostar 404 `/wp-login.php` with visitor `ClientHost` and connector `ClientAddr` parsed as Traefik and matched `http-probing`, `http-wordpress-scan`, `http-admin-interface-probing`, `http-crawl-non_statics`.
- Bouncer last_pull current. No CrowdSec decisions on the connectors.

Gap vs the old jail: CrowdSec does not copy the exact “120 × 401/403/404 in 60s” threshold. It covers probing, WordPress scans, and HTTP DoS, not that one rate.

**Proposed replacement (not applied):** a CrowdSec scenario on complete Traefik events only, `RequestHost` Mostar, status 401/403/404, leaky bucket ~120/60s, using parser `source_ip` (last ClientHost). Alternative: fail2ban filter on last `ClientHost` instead of `ClientAddr`, still ignoring start lines. Do **not** add Cloudflare ranges to Traefik `trustedIPs`.

---

# 14. Git

Not done. Step 10 still open.
