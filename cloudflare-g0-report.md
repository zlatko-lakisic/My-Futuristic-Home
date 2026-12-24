# Cloudflare Tunnel G0 report (read only)

Date: 2026-12-24. Scope: Phase G0 only. Nothing was changed on the gateway, the MikroTik, or Cloudflare. Cloudflare MCP was used for GET-style reads only (`whoami`, `execute` GET). This file is a G0 snapshot.

Labels: **verified** (with the command or call) or **assumed**. Internal IPs, internal hostnames, the home WAN address, tokens, and passwords are omitted.

## Mismatches (plan rule 7)

These do not match a simple reading of git, or are incomplete. G1 was not started.

1. Live Traefik YAML on the gateway defines `www` routers for all three tour sites, plus `unifi` and `warpgate` files. A live Traefik API dump of 100 HTTP routers contained **no** router name containing `www`, `unifi`, or `warpgate`. Apex, alias, deny-comments, and gateway-copies routers for the tour sites *were* present. Cause not confirmed (load error vs naming). Traefik logs were not tailed.
2. The plan’s “if the resolver uses ClouDNS, renewals break once DNS moves to Cloudflare” does **not** apply to the current resolver. `omegaresolver` is HTTP-01 on the `web` entrypoint, not a ClouDNS DNS-01 provider. See item 4.
3. Cloudflare `GET /zones` returned an empty list with `success: true`. That can mean no zones, or a token that cannot see zones. See item 21.
4. Jetson SSH timed out, so the git k8s CronJob for AO Quill was not checked live. The live worker is an LXC on the storage hypervisor. See item 18.

---

## Traefik

### 1. Version, how it runs, Docker networks

**Verified.** `docker inspect traefik`, `docker exec traefik traefik version`, `docker network inspect traefik_main-net`, live `docker-compose.yaml`.

- Image/version: `traefik:3.7.10` (Codename langres).
- Not host networking. Docker **bridge** network `traefik_main-net` only (compose name `main-net`). Prefix length **/16**.
- Ports published on the host, including `80` and `443` (and mail/AO ports that are out of G5 scope).
- G2 note: attaching Traefik to an extra `edge` network is compatible with this setup. The edge subnet must not overlap this Docker /16, the LAN, or the VPN ranges. The actual Docker prefix is omitted here.

### 2. Entrypoints, forwardedHeaders, proxyProtocol

**Verified.** Live and git `traefik.yaml` (`grep forwardedHeaders|proxyProtocol|httpChallenge`).

HTTP/HTTPS:

- `web` `:80` — `forwardedHeaders.trustedIPs` is loopback plus the same seven private /24s used by `local_only` (LAN, three house VLANs, three tunnel/peer subnets). Permanent redirect to `websecure` (ACME HTTP-01 on `/.well-known/acme-challenge/` still served on `web`).
- `websecure` `:443` — same `forwardedHeaders.trustedIPs`. Default middleware `access-start-log@file`.
- No `proxyProtocol` on `web` / `websecure` (commented elsewhere for mail).
- `insecure: true` is **not** set on `web` / `websecure`.

Other entrypoints (not 80/443, listed for completeness): `smtp`, `smtps`, `imap`, `imaps`, `msa`, `influxdb2` have `forwardedHeaders.insecure: true` and commented `proxyProtocol`. `ao8765` / `ao30765` have no forwardedHeaders block.

### 3. Routers for the three tour domains

**Verified.** Live YAML on the gateway (`grep` of the three site files plus `gateway-copies-tourguide.yml`) and live Traefik API (`wget` `http://127.0.0.1:8080/api/http/routers`). Git matches the live YAML.

Per site (Sarajevo / Medjugorje / Mostar), same shape:

| Router (YAML key) | Rule | Priority | Middlewares | Service | certresolver |
|---|---|---|---|---|---|
| `<site>-deny-comments-php` | Host apex, www, .net, .info, .org AND `comments.php` | 10000 | `deny-comments-php-<site>@file` | `noop@internal` | `tls: {}` |
| `<site>.com` | `Host(<apex>)` | default | `crowdsec-bouncer@file` | site backend (HTTPS to that site’s WordPress host, `insecureSkipVerify`) | `omegaresolver` (SAN includes `www`) |
| `www.<site>.com` | `Host(www)` | default | `crowdsec-bouncer@file`, `www-to-apex-...` | same backend | `tls: {}` |
| `<site>.net` / `.info` / `.org` | `Host(alias)` | default | `crowdsec-bouncer@file`, `alias-to-com-...` | `noop@internal` (redirect) | `omegaresolver` |
| `<site>-gateway-copies` | `Host(apex)` AND `/robots.txt` or `/ads.txt` | **100001** | none | failover static copies, then WordPress | `tls: {}` |

Live API **did** list deny-comments, apex, .net/.info/.org, and gateway-copies for all three. Live API **did not** list any `www.*` router name. YAML still has those routers (mismatch 1).

### 4. ACME challenge and ClouDNS

**Verified.** `traefik.yaml` `certificatesResolvers.omegaresolver`.

- Only resolver: `omegaresolver`.
- Challenge: **HTTP-01** on entrypoint `web`.
- Not TLS-ALPN. Not DNS-01. **Not ClouDNS** as an ACME DNS provider.
- Let’s Encrypt storage: `/letsencrypt/acme.json` (NFS bind).

**What this means for the move:** pointing the domains’ nameservers at Cloudflare does **not** by itself break HTTP-01, as long as WAN port 80 still reaches Traefik. HTTP-01 **will** break once the origin is only reachable through the tunnel and/or G5 closes port 80. The plan’s G2.1 Cloudflare DNS-01 resolver is still required for the tunnel path. The plan sentence “if the resolver uses ClouDNS, renewals break once it moves to Cloudflare” does **not** apply to `omegaresolver`.

### 5. Middlewares that use a client IP

**Verified.** Grep of `traefik/config/traefik/dynamic` for `rateLimit`, `inFlightReq`, `ipStrategy`, `ipAllowList`, `ipWhiteList`; live `_global-middlewares.yml`, `_crowdsec-bouncer.yml`, `_deny-scanners.yml`, site YAML.

| Middleware | Who uses it | Ranges / behaviour |
|---|---|---|
| `local_only` (`ipAllowList`) | LAN-only routers (Traefik dashboard, UniFi, AO UIs, arrs, NAS, Pi-hole, Passbolt, FreeIPA, ERP, Kong, Frigate, qBittorrent, Grafana is **not** in this list, etc.) | Seven private /24s (LAN, three VLANs, three tunnel/peer). Exact CIDRs omitted. |
| `deny-comments-php-*` (`ipAllowList`) | comments.php routers on the three tour sites and omegacms | `192.0.2.1/32` (TEST-NET; nothing real matches → 403) |
| `deny-scanners` (`ipAllowList`) | `deny-scanners-websecure` (prio 100000) and `deny-scanners-plain` | same TEST-NET allowlist; router also matches two specific public `ClientIP()`s plus UA `ChatGLM-Spider` / `DuckAssistBot`, excluding RFC1918 from the UA match |
| `crowdsec-bouncer` `clientTrustedIPs` | tour apex/www/alias routers (and most other public routers) | same seven /24s as `local_only` (skip bounce, not an allowlist of visitors) |
| `forwardedHeaders.trustedIPs` | entrypoints `web` / `websecure` | loopback plus those seven /24s |
| `rateLimit` | **none** in Traefik YAML | — |
| `inFlightReq` | **none** | — |
| `ipStrategy` | **none** in Traefik YAML | G2.3 has nothing to set today unless a rate limit is added later |

Related, not Traefik middleware: fail2ban `ignoreip` is all RFC1918. CrowdSec parser whitelist is the standard private ranges (see item 10). G2.3 warning still applies: if `forwardedHeaders.trustedIPs` later includes `cloudflared` and a visitor sends `X-Forwarded-For` equal to a LAN/VPN range, they would look local.

### 6. All hostnames on ports 80 and 443 (public vs LAN only)

**Verified** from live Traefik API names plus git/live YAML `Host(` / `local_only`. Port 80 globally redirects to 443 except ACME. Table at the end of this file.

**G5:** ports 80 and 443 **cannot** be closed. Many non-tour public hostnames use them (Grafana, Home Assistant, Nextcloud, Plex, mail web, git, omega-it.solutions, omegacms.io, Comstar, Audiobookshelf, and others).

### 7. robots.txt and ads.txt routers

**Verified.** Live `gateway-copies-tourguide.yml` and live API names `tourguidesarajevo-gateway-copies@file`, `tourguidemedjugorje-gateway-copies@file`, `tourguidemostar-gateway-copies@file`.

- Host: apex `.com` only (not `www`, not aliases).
- Path: `/robots.txt` or `/ads.txt`.
- Priority: 100001 (above deny-scanners 100000).
- No CrowdSec middleware.
- Service: failover static nginx copies, then the site’s WordPress service.

---

## CrowdSec

### 8. How it runs, logs, bouncers

**Verified.** `docker inspect crowdsec` / `fail2ban-traefik`, `docker exec crowdsec cscli version`, `cscli bouncers list`, `cscli collections list`, compose `crowdsec` / `fail2ban` services, `config/crowdsec/acquis.d/traefik.yaml`.

- CrowdSec: Docker on `traefik_main-net`, image `crowdsecurity/crowdsec:latest` (not pinned). `cscli version` **v1.8.3**.
- Logs: `/var/log/traefik/access.log` (also bind-mounted from the host access log), acquis `type: traefik`.
- Collections: `crowdsecurity/traefik` 0.2, `http-cve` 3.0, `http-dos` 0.3, `base-http-scenarios` 1.4, `linux` 0.4, `sshd` 0.9, `whitelist-good-actors` 0.4.
- Traefik plugin bouncer: **v1.7.1** (local plugin `github.com/maxlerebourg/crowdsec-bouncer-traefik-plugin`, `version.go` and LAPI `cscli bouncers list`). Mode: `stream`. Many duplicate LAPI bouncer registrations for the same plugin (hygiene, not a G0 blocker). One stale `1.5.0` row.
- **No** CrowdSec firewall bouncer. **No** MikroTik CrowdSec bouncer.
- Other (not CrowdSec): fail2ban `crazymax/fail2ban:latest`, `network_mode: host`, jail `traefik-reqrate` on the same access log, iptables `DOCKER-USER`, TGM 401/403/404 only (`ClientAddr`).

### 9. How each bouncer gets the client IP

**Verified.** Plugin README + `bouncer.go` `GetRemoteIP`; Traefik entrypoint `forwardedHeaders`; CrowdSec parser `traefik-logs.yaml`; fail2ban filter.

- **Traefik plugin:** `ip.GetRemoteIP(req, forwardedHeadersTrustedIPs, forwardedHeadersCustomName)`. Default header `X-Forwarded-For`. Current YAML does **not** set `forwardedHeadersTrustedIPs`, so the plugin uses the **connecting** address. `clientTrustedIPs` (the seven /24s) skip remediation for those connecting IPs. Options available for G2.4: `forwardedHeadersTrustedIPs`, `forwardedHeadersCustomName`, `clientTrustedIPs`.
- **Traefik access log:** `ClientHost` / `ClientAddr` follow entrypoint `forwardedHeaders.trustedIPs` (LAN ranges today, not `cloudflared`).
- **CrowdSec parser:** `ClientHost`; if comma-separated, **last** element (`Split(...)[-1]`).
- **fail2ban:** `ClientAddr` (`ip:port`). `ignoreip` is all RFC1918, so a Docker `cloudflared` address in 172.16/12 would be ignored by fail2ban.
- **MikroTik / firewall CrowdSec bouncer:** none. They cannot see tunnel visitors. The Traefik plugin already exists (G2.4 does not need to *add* a Traefik bouncer; it needs to point it at the real visitor IP and allowlist `cloudflared`).

### 10. Allowlists

**Verified.** `cscli allowlists list` (empty table); `cat` live `whitelists.yaml`, `public-dns-allowlist.yaml`; `ls` postoverflows `s01-whitelist`; fail2ban `ignoreip`.

- CrowdSec **allowlists API:** empty.
- Parser `crowdsecurity/whitelists`: loopback, `10/8`, `172.16/12`, `192.168/16` (standard private). A `cloudflared` address in 172.16/12 would **not** generate log-based decisions. Plugin decisions on that address would still apply unless it is in `clientTrustedIPs`.
- `public-dns-allowlist.yaml`: public resolvers (Cloudflare, Google, Quad9, etc.).
- Postoverflows: `cdn-whitelist`, `google-special-crawlers-whitelist`, `seo-bots-whitelist` (collection `whitelist-good-actors`).
- fail2ban `ignoreip`: loopback + all RFC1918.

---

## Monitoring

### 11. Who reads the Traefik access log, and which IP field

**Verified.** `telegraf.conf`, `crowdsec_edge.yaml`, fail2ban jail/filter, CrowdSec acquis/parser.

| Consumer | Field |
|---|---|
| CrowdSec | `ClientHost` (last of a comma list) |
| Telegraf → Influx (`traefik_access`) | `ClientAddr` tagged as `client_addr` |
| Telegraf → MQTT `traefik/access` | full JSON line |
| Home Assistant `sensor.traefik_last_denial_client` | `ClientAddr` (fallback `client_addr`) on 401/403/429 |
| HA host / status / denial sensors | same MQTT JSON (`RequestHost`, `DownstreamStatus`) |
| fail2ban `traefik-reqrate` | `ClientAddr` |

### 12. Uptime checks and alerts for the three sites

**Verified.** HA MCP `ha_list_entities` search `tourguide` (0), `uptime`, `http`, `ping`, `traefik_mostardesigns`. No HA YAML wget/curl of the three sites.

- **No** Home Assistant HTTP check of tourguidesarajevo.com, tourguidemedjugorje.com, or tourguidemostar.com (including `/ig-latest`).
- `binary_sensor.traefik_mostardesigns_com_status` is Portainer **Docker host** health, not HTTPS of a tour site.
- Edge sensors (CrowdSec decisions, Traefik denials) exist; they are not site uptime.
- MSN switch pings the gateway hardware, not the sites.
- **Assumed:** no Uptime Kuma / Blackbox URL checks for these three sites (none found in HA). Grafana/Influx has Traefik access metrics, not a dedicated public probe.

---

## MikroTik

### 13. RouterOS and the named areas

**Verified.** REST GET `system/resource`, `system/identity`, `ip/cloud`, `ip/dns`, `ip/dhcp-client`, `ipv6/*`, `routing/rule`, `ip/firewall/{address-list,nat,filter,mangle,raw}`, `ip/route`, `ip/dns/static`, `system/scheduler`, `system/script`, `system/clock`. Masked dump: `g0_mikrotik_raw.txt` / `g0_mikrotik_more.txt`.

- RouterOS **7.25.2**, board hAP ac. Clock `America/New_York`.
- **NAT:** WAN dstnat 80 and 443 to the gateway; hairpin dstnat + masquerade (item 14); WAN masquerade; mail 25/587/993; other disabled or unrelated forwards. No 7844 rule.
- **Filter:** 73 rules. Fasttrack/accept established; various LAN/AP/camera/VPN/AWS accepts; no final forward drop (default accept). Input default drop. No dest-port 7844 block.
- **Raw:** 3 rules (fasttrack dummy + two disabled notrack).
- **Mangle:** hairpin-traefik mark; torrent client → `torrent_over_mostar`; disabled living-room-over-Mostar set.
- **Routing rules:** empty.
- **Address lists:** include Local, not-wan-ip, support, bogons, Port_Scanner, Syn_Flooder, spammers, AWS CIDR, and others. CIDRs omitted.
- **Static DNS:** 39 names. Among tour domains: **`tourguidemostar.com` only** (plus `staging.dev.tgm.omega-it.solutions`). No `www`, no Sarajevo, no Medjugorje. Do not delete the existing Mostar entry (G1).
- **Scripts:** EnableDns, DisableDns, cloudns-update, recreate-traefik-docker, DnsFailover, comstar-terminal-client, livingroom-over-mostar-on/off. Script bodies contain secrets; not quoted here.
- **Scheduler:** Dynamic DNS Update (1h → `cloudns-update`); Daily Reboot 03:00 local (08:00 UTC); DNS Failover 30s; traefik-watchdog 5m; ping_proxmox_stack disabled.
- **IP Cloud:** `ddns-enabled: auto`, `ddns-update-interval: none`. No `dns-name` field in the filtered response.
- **IPv6:** `disable-ipv6: true`. IPv6 filter empty. Only a link-local on a tunnel, marked invalid.

### 14. 80/443 forwards, hairpin, real source IP

**Verified.** NAT ids commented `Public Traefik Access` / `hairpin-traefik`; mangle `hairpin-traefik: mark LAN to public IP`.

- WAN TCP 80 → gateway:80. WAN TCP 443 → gateway:443. No inbound srcnat on that path.
- Hairpin: LAN to the public IP on 80/443 is dstnatted to the gateway and **masqueraded**, so Traefik sees the router, not the LAN client.
- Internet visitors keep the real source IP on the way to the gateway. **Verified** by rule shape (dstnat only). Not packet-captured.

### 15. Gateway outbound vs Mostar VPN

**Verified.** Gateway `ip route` default via the LAN NIC toward the home router. Router DHCP client on WAN adds the main default route. `torrent_over_mostar` is a **separate table** for a specific torrent-client source, not the gateway. Routing rules empty. Living-room-over-Mostar mangle is disabled.

The gateway’s outbound traffic goes to the ISP via the home WAN. It does **not** use the Mostar tunnel.

### 16. Dynamic home IP and what updates DNS

**Verified.** `ip/dhcp-client` bound with expiry (dynamic WAN). Scheduler `cloudns-update` hourly. Public A records for the three apex names and sampled www/aliases are the home WAN address (`dns.google` HTTPS).

- **cloudns-update:** `/tool fetch` of a ClouDNS ipv4 `dynamicURL` (token not recorded here). The script does not name the record. A ClouDNS dynamic URL usually updates **one** A record.
- **Assumed:** that job is what keeps the home A at ClouDNS in sync. After cutover it must not overwrite root/`www` of a proxied zone (plan C4 / G5).
- **IP Cloud:** auto DDNS, interval none; not used as the tour-site updater (no `dns-name` in the filtered GET).
- **MikroTik static DNS** is LAN-only and is not the public updater.

### 17. Gateway reachable over IPv6 from the internet?

**Verified.** Router IPv6 disabled. Gateway `ip -6 addr` no global addresses. Public DNS: no AAAA for the three apex names. **No.**

---

## Traffic inside the house

### 18. How the AO Quill worker reaches each site

**Verified** (worker LXC). `pct list` / `pct exec` on the storage hypervisor. Jetson SSH **timed out** (k8s CronJob in git was not checked live).

- Live worker is an LXC on the storage hypervisor, not a hosts-file override (`grep` `/etc/hosts` empty for tourguide).
- `resolv.conf`: PVE-managed, `nameserver` on the LAN.
- `getent hosts` for all three apex names and all three `www` names → **the gateway’s LAN address**.
- Git k8s CronJob has no `hostAliases` (**assumed** unused if the LXC is the live worker).
- MikroTik static DNS already has `tourguidemostar.com`. Sarajevo, Medjugorje, and `www` are **not** in MikroTik static. Pi-hole files on the gateway mention `tourguidemostar.com`. Router `DnsFailover` prefers FreeIPA DNS, then Pi-hole. **Assumed:** LAN DNS (FreeIPA/Pi-hole) holds the other names. After Cloudflare cutover, this LAN DNS path is what G1 wants to keep so the worker does not go through Cloudflare.

### 19. WordPress loopback to its public domain

**Verified** (DNS). Same three WordPress LXCs: no `/etc/hosts` tourguide lines; same LAN `getent` as item 18. `wp-config.php` was **not** in `/var/www/html` or Bitnami default paths, so `WP_HOME` / `WP_SITEURL` were not read.

**Assumed:** each site’s canonical URL is the public HTTPS apex (normal WordPress). Loopback therefore uses LAN DNS → Traefik, not a public hairpin and not Cloudflare (today).

---

## Outbound test

### 20. Tunnel port TCP 7844

**Verified.** On the gateway:

`nc -vz region1.v2.argotunnel.com 7844` → succeeded  
`nc -vz region2.v2.argotunnel.com 7844` → succeeded  

UDP 7844 was **not** tested. No MikroTik filter/NAT looks like it would block outbound UDP 7844 from the gateway (LAN sources are accepted in forward). **Assumed** UDP is open. G1: add nothing unless a later UDP test fails.

---

## Cloudflare (MCP, read only)

### 21. Zones the token can see

**Verified.** MCP `whoami`; `execute` `GET /zones?per_page=50`; `GET /accounts`; `GET /zones?name=` for each tour domain.

- Authenticated as the operator Cloudflare user (`whoami`).
- One account (`GET /accounts` success, count 1). Account id not recorded here.
- `GET /zones` **success: true, count 0**. Named lookups for the three tour domains: success, count 0.
- Empty + success can mean **no zones in the account**, or **missing Zone:Read** that still returns an empty list. Do not treat this as a proven “none” of either kind. Plan C1 cannot run until a zone exists and is readable.

### 22. DNS records vs public DNS (tour domains already in Cloudflare)

**Verified.** No tour zone is visible to this token, so there are **no Cloudflare DNS records to compare**.

Public DNS today (`dns.google` HTTPS JSON), nameservers **ClouDNS** (`ns*.cloudns.net` / `pns*.cloudns.net`) for all three `.com` zones:

| Name | Public result (masked) |
|---|---|
| apex A, all three `.com` | home WAN |
| `www` A, all three `.com` | home WAN |
| sampled aliases `.net` / `.info` (all three) and Mostar `.org` | home WAN |
| AAAA | none |
| Proxied | n/a (not on Cloudflare) |

**Assumed:** remaining `.org` aliases follow the same A. Missing/extra/different vs Cloudflare: **not comparable** until zones are added.

### 23. DNSSEC, MX, TXT, CAA

**Verified.** `dns.google` type DS, MX, TXT, CAA, plus `_dmarc` TXT.

| | Sarajevo | Medjugorje | Mostar |
|---|---|---|---|
| DS (DNSSEC) | none | none | none |
| MX | `10 mail.mostardesigns.com` | same | same |
| TXT | SPF (`a:mail.mostardesigns.com` + smtp2go, `~all`) and Google site verification | same shape | **Google site verification only (no SPF TXT)** |
| CAA | none | none | none |
| `_dmarc` | `v=DMARC1; p=none; ...` | same | same |

### 24. Tunnels, cache rules, firewall, SSL / HTTPS / Rocket Loader

**Verified.** `GET /accounts/{id}/cfd_tunnel` success, count **0**. `GET /accounts/{id}/gateway/rules` success, count 0. `GET /accounts/{id}/rulesets` **HTTP 403** (missing permission; not reported as “none”). Zone SSL / Always Use HTTPS / Rocket Loader / cache rules / zone firewall: **cannot be read** without a zone. No tour-site tunnel named `tour-sites`.

---

## Table: hostnames on 80 and 443

Port 80: HTTP → HTTPS except ACME. LAN only = Traefik `local_only`. Public = reachable from WAN 80/443 if DNS points at the home IP (auth/CrowdSec may still apply). Live API missing `www` / `unifi` / `warpgate` names is noted.

### Public (G5 cannot close 80/443 while these remain)

| Hostname | Notes |
|---|---|
| tourguidesarajevo.com | WordPress. CrowdSec. |
| www.tourguidesarajevo.com | YAML redirect to apex. Not in live API name list. |
| tourguidesarajevo.net / .info / .org | Redirect to .com |
| tourguidemedjugorje.com | WordPress. CrowdSec. |
| www.tourguidemedjugorje.com | YAML redirect to apex. Not in live API name list. |
| tourguidemedjugorje.net / .info / .org | Redirect to .com |
| tourguidemostar.com | WordPress. CrowdSec. |
| www.tourguidemostar.com | YAML redirect to apex. Not in live API name list. |
| tourguidemostar.net / .info / .org | Redirect to .com |
| omega-it.solutions | CrowdSec. www YAML redirect; www not in live API names. |
| omegacms.io | CrowdSec. www YAML redirect; www not in live API names. |
| git.omega-it.solutions | CrowdSec |
| grafana.mostardesigns.com | CrowdSec (not `local_only`) |
| ha.mostardesigns.com | CrowdSec |
| mcp.ha.mostardesigns.com | CrowdSec |
| nextcloud.mostardesigns.com | CrowdSec |
| plex.mostardesigns.com | CrowdSec |
| mail.mostardesigns.com | CrowdSec. Also Host imap/smtp on 443. |
| mcp.mail.mostardesigns.com | path on mail host |
| comstar.mostardesigns.com | CrowdSec |
| stocks.comstar.mostardesigns.com | CrowdSec |
| audiobookshelf.mostardesigns.com | CrowdSec |
| warpgate.mostardesigns.com | YAML public. File present live. **Not** in live API names. |

### LAN only (`local_only`)

traefik.mostardesigns.com; unifi.mostardesigns.com (file live, **not** in API names); jetson.ao.mostardesigns.com; ada.ao.mostardesigns.com; searxng.mostardesigns.com; frigate.mostardesigns.com; lidarr / listenarr / radarr / sonarr / prowlarr / jackett / qbittorrent; ai.mostardesigns.com; ai-orchestrator.mostardesigns.com; kong.mostardesigns.com; proxmox.mostardesigns.com; pihole.mostardesigns.com; passbolt.mostardesigns.com; freeipa.mostardesigns.com; os.freeipa.mostardesigns.com; erp.mostardesigns.com; perimiter.switch.mostardesigns.com; lan.plex.mostardesigns.com; nas.mostardesigns.com; nas2.mostardesigns.com.

AO TCP routers (`ao-tcp`) and `influxdb2.ha.mostardesigns.com` are **not** on 80/443.

`staging.dev.tgm.omega-it.solutions` YAML is disabled (comment only).

---

## STOP G0

Findings above. No gateway, MikroTik, or Cloudflare writes. G1 not started.

G5 preview: **keep** the 80/443 port forwards. Other public services still use them.

G1 preview (not executed): TCP 7844 from the gateway already works; no new outbound rule unless UDP fails. Gateway is not routed via Mostar. MikroTik static DNS already has `tourguidemostar.com`; do not delete it. Prefer hosts entries on the AO Quill worker LXC only.
