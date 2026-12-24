# Cloudflare G2 proposal (tourguidesarajevo.com)

Date: 2026-12-24. Home WAN, LAN addresses, internal hostnames, tokens, and passwords are omitted.

G2.1–G2.4 plus the two-connector protections are **applied**. G2.5 (Telegraf MQTT / HA sensors) is **not** applied. The five-file G2 commit is GitLab **!43** (merged).

Permanent: `mail`, `imap`, `smtp`, and `link` on tourguidesarajevo.com stay DNS-only. Never proxy them, including in a rollback.

Do not restart Traefik between **04:30–06:30**, **07:45–08:30**, or **08:45–09:30 UTC**.

---

## Applied on GO (2026-12-24, ~18:55–19:20 UTC)

Healers were paused, then resumed. Public HTTPS that worked before still works (32/32 at the end, including `.info`). Direct-path TGS is **200**, issuer **Let’s Encrypt YR2**, notBefore **2026-12-24** (new DNS-01 cert). `www` is **301**. No `Server: cloudflare` on the `.com` apex (still the origin). Mail **25 / 587 / 993** listen on the gateway. Workstation-to-public-hostname mail was connection-refused at baseline (no hairpin); that is not used as a rollback signal.

### Connectors

| | Address | Restart | Health |
|---|---|---|---|
| `cloudflared` | 172.30.0.10 | `always` | `cloudflared tunnel --metrics 127.0.0.1:2000 ready` → 0, Docker **healthy** |
| `cloudflared-2` | 172.30.0.11 | `always` | same |

Same image `cloudflare/cloudflared:2026.12.2`, same `./secrets/cloudflared.env`. Recreate used `docker compose up -d --no-deps traefik cloudflared cloudflared-2`.

Tunnel `tour-sites` **healthy**. Failover: stop `cloudflared` → tunnel **healthy**, 1 connection, `cloudflared-2` ready; start it; stop `cloudflared-2` → tunnel **healthy**, 1 connection, `cloudflared` ready; start it. Both ready again.

Traefik default route stayed on `main-net` (`gw_priority: 1`). Edge is the extra `/24`.

### ACME

Staging on throwaway `Host(acme-test.tourguidesarajevo.com)` issued **(STAGING) Ersatz Emmer YR2**. YAML deleted afterwards. Production `certresolver: cloudflare` on Sarajevo apex/`www` SAN only. Aliases still `omegaresolver`. Empty `acme-cloudflare.json` blocked obtain until the file was removed and Traefik recreated; then the store gained `tourguidesarajevo.com` + `www`. The old HTTP-01 leaf was dropped from `acme.json` (backup on the gateway) so DNS-01 would run.

### CrowdSec

`forwardedHeadersTrustedIPs`: 172.30.0.10/32 and .11/32. **Not** in `clientTrustedIPs`. Allowlist `cloudflared` has both `/32`.

### Secrets

Copied to the gateway `traefik/secrets/` mode **600**. Not printed. `CF_DNS_API_TOKEN` is present in the Traefik container env.

### Docker on boot

`docker.service` is **enabled** and **active**.

### What can remove or restart the two connectors

| Actor | Same compose file? | Git pull? | `--remove-orphans`? | Effect |
|---|---|---|---|---|
| `restart: always` | n/a | no | no | Restarts a crashed container. `docker stop` stays stopped until start or daemon reboot. |
| `traefik-recovery.timer` (2 min) | **Yes** (`WorkingDirectory` the Traefik stack). `ensure-traefik-stack-up.sh` → `docker compose up -d` (full stack) and may `--force-recreate traefik`. | **No** | **No**. `lib-compose-recovery.sh` only `docker rm -f` unlabeled `ai-orchestrator-proxy` / `ada-ao-proxy` / `stocks-comstar-proxy`. | If compose on disk still has the two services, a heal **starts** them. If git checkout reverts compose, a heal will **not** delete running connectors (no orphans flag) but **will** recreate Traefik **without** `edge`. |
| `traefik-stack-boot.service` | **Yes**, same directory | **No** | **No** | Boot `docker compose up -d` of the stack. |
| `docker-compose-trigger` (MikroTik watchdog webhook) | **Yes** | **No** `git`. Mentions `compose up`, not `pull` or orphans. 52-line script. | **No** | If Traefik is down, watchdog POSTs this. Can `up` the project. |
| Portainer Edge Agent | Can manage this Docker host from Portainer | n/a | possible from UI | A stack update or “remove unused” from Portainer could recreate or remove containers. |
| Watchtower / Shepherd / Ouroboros | none running | | | |
| Root crontab | acme.json rsync every minute (not Docker). Comment only for stack maintenance. | | | |
| `/etc/cron.d/traefik-stack-reboot` | `graceful-scheduled-reboot.sh` at 01:00 local | | | Host reboot; Docker + `restart: always` bring connectors back if compose/images remain. |
| CrowdSec plugin Makefile / nas2 deploy | `--remove-orphans` exists **elsewhere**, not in Traefik boot/recovery. | | | Do not run those against this project. |

**Fix (applied on disk, not committed):** `cloudflared` and `cloudflared-2` are in `REQUIRED_SERVICES` so recovery starts them if they are missing. Keep `restart: always`. Never `up --remove-orphans` on this stack. Do not `git checkout` compose on the gateway until the G2 commit is on `main`.

### G2 git (opened, not merged)

Worktree `D:\Projects\docker-infrastructure-g2` from `origin/main` (`d550c93`). Branch `feat/g2-cloudflare-edge-connectors`, commit `ecea1d3`. Five files only vs `main` (+73 / −2). Original checkout left on `fix/fail2ban-tgm-4xx-only`. **No** `git pull` / `git checkout` on the gateway. **Not merged.**

- MR: https://git.omega-it.solutions/omegait/docker-infrastructure/-/merge_requests/43
- SHA `ecea1d3f04ab9f4e3225f8c634eb9a11e9ce6864`
- Full diff is in the MR body and copied at the bottom of this file.

Recovery and the webhook **read compose from disk**. They do **not** `git pull`. Do not pull or checkout compose on the gateway until this is on `main`.

### Not applied

- G2.5 Telegraf `/ready` MQTT + HA binary sensor + `/ig-latest` checks + denial `ClientHost`
- Alias Single Redirects (still need `dynamic-redirect.write`)
- Telegraf container not yet recreated onto `edge` (compose lists it; live container is still `main-net` only until `docker compose up -d --no-deps telegraf` or a recovery heal)

---

## Done this turn (applied)

### C1. Zone settings (read back after each write)

Zone `tourguidesarajevo.com` is **active**. Nameservers: `howard.ns.cloudflare.com`, `pola.ns.cloudflare.com`.

| Setting | Before | After (GET) |
|---|---|---|
| SSL | `full` | **`strict`** (Full (strict)) |
| Always Use HTTPS | `off` | **`on`** |
| Rocket Loader | `off` | **`off`** (PATCH confirmed) |

Nothing else on the zone was changed.

**C1 rollback:** PATCH SSL `full`, Always Use HTTPS `off`. Leave Rocket Loader `off`.

The six records are still DNS-only (A apex/`www` → home IP; CNAMEs unchanged):

| Name | Type | Proxied | Content |
|---|---|---|---|
| tourguidesarajevo.com | A | false | home IP |
| www.tourguidesarajevo.com | A | false | home IP |
| mail.tourguidesarajevo.com | CNAME | false | nyc.mostardesigns.com |
| imap.tourguidesarajevo.com | CNAME | false | nyc.mostardesigns.com |
| smtp.tourguidesarajevo.com | CNAME | false | nyc.mostardesigns.com |
| link.tourguidesarajevo.com | CNAME | false | track.smtp2go.net |

### C2. Tunnel `tour-sites` (token omitted)

Created a remotely managed Cloudflare Tunnel.

| Field | Value |
|---|---|
| Name | `tour-sites` |
| ID | `ccae9225-d5a8-46be-9054-2e3e4ab49c3c` |
| config_src | `cloudflare` |
| remote_config | true |
| Status | `inactive` (no connector yet) |
| Ingress | catch-all only: `http_status:404` (no hostname) |
| Connections | 0 |

The create response included credential fields. They were not printed, saved, or logged.

**C2 rollback:** delete this tunnel in Zero Trust (or `DELETE /accounts/{account_id}/cfd_tunnel/ccae9225-d5a8-46be-9054-2e3e4ab49c3c`) after confirming it still has no public hostnames. Do **not** proxy `mail` / `imap` / `smtp` / `link` as part of rollback.

### Secret files (empty, gitignored, owner-only ACL)

Created, size 0. Not read after create. Already ignored by `traefik/.gitignore` (`*`). NTFS ACL is this workstation user `(R,W)` only (Windows equivalent of mode 600).

**1. Traefik DNS token**

- Path: `D:\Projects\docker-infrastructure\traefik\secrets\cf-dns.env`
- Format (one line, no quotes, no spaces around `=`):

```
CF_DNS_API_TOKEN=
```

Paste the Zone Read + DNS Edit token after `=`. Traefik/lego reads `CF_DNS_API_TOKEN` from this env file.

**2. cloudflared tunnel token**

- Path: `D:\Projects\docker-infrastructure\traefik\secrets\cloudflared.env`
- Format:

```
TUNNEL_TOKEN=
```

Paste the token from Zero Trust → Networks → Tunnels → `tour-sites`. That is **not** a WordPress API token.

Do not put either value in `traefik/.env` (that file is tracked).

### Alias DNS (applied)

`.net` now matches `.org` / `.info` (GET after POST):

| Name | Type | Proxied | TTL | Content |
|---|---|---|---|---|
| tourguidesarajevo.net | CNAME | true | 1 (Auto) | tourguidesarajevo.com |
| www.tourguidesarajevo.net | CNAME | true | 1 (Auto) | tourguidesarajevo.com |

### Alias redirect rules (not applied)

MCP token cannot read or write Single Redirects.

| | Permission |
|---|---|
| GET `/rulesets/phases/http_request_dynamic_redirect/entrypoint` | **Dynamic URL Redirects Read** |
| PUT same | **Dynamic URL Redirects Write** (`dynamic-redirect.write`) |

Add `dynamic-redirect.write` (and Read) to the token, then the intended rule on **each** of `.net` / `.org` / `.info`:

- expression: `true`
- action: `redirect`
- status: `301`
- target: `concat("https://tourguidesarajevo.com", http.request.uri.path)`
- `preserve_query_string: true`

Page Rules GET works (0 rules) but cannot express that `concat()`. Not substituted.

Zlatko is changing all three alias zones at GoDaddy to **audrey / sean**. Not done here.

---

## 4. Alias TLDs

All three exist in Cloudflare as **pending**, plan Free, type full. Assigned nameservers: **`audrey.ns.cloudflare.com`**, **`sean.ns.cloudflare.com`**.

Public HTTPS of the names still fails until those NS are live. Traefik still 301s apex `.net` / `.org` / `.info` to `https://tourguidesarajevo.com/` if you present that Host on the home IP.

### tourguidesarajevo.net

| | |
|---|---|
| In Cloudflare | Yes, **pending**. Apex/`www` proxied CNAMEs to `.com` (added this turn) |
| Assigned CF NS | audrey / sean |
| Earlier TLD query | `.net` parent still showed ClouDNS. Zlatko reports GoDaddy shows howard/pola and is switching all three to audrey/sean. |
| Public DNS | SERVFAIL at 1.1.1.1 and 8.8.8.8 (before NS cutover) |

### tourguidesarajevo.org / .info

Pending. Assigned audrey/sean. TLD still howard/pola, which **refuse** these zones. Cloudflare already has proxied CNAMEs apex/`www` → `.com`.

---

## 5. CrowdSec vs Cloudflare addresses today

**None.** 50 alerts dated 2026-12-24; zero source IPs in Cloudflare ranges. Nothing deleted.

---

## B. Checks (read only)

### B.1 Traefik API pages

Default listing is **100** routers (G0’s dump). That is page 1, last name `traefik.mostardesigns.com-websocket@file`.

Page 2 (`?page=2&per_page=100`): **9** more, including:

- `www.tourguidesarajevo.com@file`
- `www.tourguidemostar.com@file`
- `www.tourguidemedjugorje.com@file`
- `www.omega-it.solutions@file`
- `www.omegacms.io@file`
- `unifi.mostardesigns.com@file`
- `warpgate.mostardesigns.com@file`
- `traefik.mostardesigns.com@file`
- `web-to-websecure@internal`

`per_page=500` returns **109** HTTP routers. TCP routers: 7 (mail 25/587/993 plus AO 8765/30765). Live YAML on disk has the `www` / `unifi` / `warpgate` Host rules. They are loaded.

### B.2 Running vs disk (what a recreate would also apply)

Traefik container **created 2026-12-18**. Gateway `docker-compose.yaml` mtime **2026-12-21**. Gateway git: branch `main` (`d108dbd`), **dirty**.

File provider already watches YAML, so YAML edits can be live without a recreate. A compose recreate of **the whole stack** (`docker compose up -d`) would also apply the **uncommitted compose working tree**, including:

- UniFi app/DB services commented out (moved to LXC)
- Traefik dashboard bind `8080` changed from a LAN address to loopback
- `gateway-copies` volume + services
- CrowdSec telegraf env, `crowdsec-alerts-dump`, `crowdsec-unban`, `crowdsec-export`
- CrowdSec scenario bind-mount, fail2ban jail/filter diffs
- Tour-site / UniFi / AO YAML diffs vs HEAD (may already be loaded)

**G2 recreate must be** `docker compose up -d traefik cloudflared` **only**, not a full stack up. The host `traefik-recovery.timer` (every 2 minutes) runs a full `docker compose up -d` if it thinks the stack is down — pause it with the MikroTik watchdog.

Local workstation git is `fix/fail2ban-tgm-4xx-only` with unrelated mailserver/passbolt dirt. That is **not** what the gateway will apply.

### B.3 Docker versions and `gw_priority`

| | Live |
|---|---|
| Engine | **29.0.2** (API **1.52**) |
| Compose | **v2.40.3** |

`gw_priority` needs Engine ≥ 28 and Compose ≥ 2.33.1. **Supported.** Field is already present on the endpoint (`GwPriority: 0` today).

### B.4 Traefik default route and network

One network: compose `main-net` / Docker `traefik_main-net` (bridge **/16**). One interface `eth0`. Default route is that bridge gateway. `GwPriority` is 0 (only path). No `edge` network yet.

If `edge` is added without `gw_priority`, Docker picks the default gateway by network name. `traefik_edge` sorts before `traefik_main-net`, so the default route would move onto `edge`. That is why G2 sets `gw_priority: 1` on `main-net`.

### B.5 traefik-watchdog and recreate-traefik-docker

Scheduler `traefik-watchdog` every **5 minutes** runs script `recreate-traefik-docker`.

That script asks the gateway Docker API whether container `traefik` is `running`. If not, it POSTs the compose webhook (LAN listener `docker-compose-trigger`, working directory the Traefik stack). The webhook key is not recorded here.

**Pause (MikroTik):**

```
/system scheduler disable [find name="traefik-watchdog"]
```

**Also pause on the gateway** (full-stack healer):

```
sudo systemctl stop traefik-recovery.timer
```

Do not disable the script object; disabling the scheduler is enough. Leave `docker-compose-trigger` running.

**Resume after Traefik is up:**

```
/system scheduler enable [find name="traefik-watchdog"]
```

```
sudo systemctl start traefik-recovery.timer
```

### B.6 ClouDNS updater record

Script `cloudns-update` is `/tool fetch` of a ClouDNS **ipv4 dynamicURL**. The source **does not name a hostname**. A dynamic URL updates **one A record**.

**`nyc.mostardesigns.com` is not named in that script.** It is the OpenVPN remote in a different script (`comstar-terminal-client`). Its public A currently matches the home IP, but so do other ClouDNS names (`omega-it.solutions`, `omegacms.io`, `tourguidemostar.com`, `tourguidemedjugorje.com`, `mail.mostardesigns.com`). Matching the WAN is not unique. The named record is only visible in the ClouDNS UI for that dynamic URL.

---

## G0 findings (included)

Full write-up: `cloudflare-g0-report.md` (uncommitted). G1: `cloudflare-g1-report.md`.

### Mismatches

1. **Resolved (B.1).** API page size 100 hid `www` / `unifi` / `warpgate`. They exist on page 2; 109 HTTP routers total.
2. `omegaresolver` is **HTTP-01** on `web`, not ClouDNS DNS-01. HTTP-01 still works while WAN 80 hits Traefik. It **will** break on a tunnel-only origin. G2.1 is still required.
3. G0 `GET /zones` empty. **Superseded.**
4. Jetson SSH timed out in G0. Live AO Quill worker is the storage-hypervisor LXC. G1 pinned hosts there.

### Traefik

- 3.7.10, Docker bridge `main-net` **/16**. Extra `edge` network is compatible.
- `web`/`websecure` `forwardedHeaders.trustedIPs`: loopback plus seven private /24s. No `proxyProtocol`. No `insecure: true` on 80/443.
- Tour routers: CrowdSec bouncer; apex `omegaresolver` with SAN `www`; aliases redirect to .com; `gateway-copies` robots.txt/ads.txt priority 100001.
- `local_only` / CrowdSec `clientTrustedIPs`: seven /24s, not whole RFC1918. No Traefik `rateLimit`.
- Many other public hostnames on 80/443. **G5 cannot close 80/443.**

### CrowdSec / fail2ban

- CrowdSec v1.8.3, plugin v1.7.1 stream. No firewall/MikroTik CrowdSec bouncer.
- Plugin `forwardedHeadersTrustedIPs` unset. fail2ban `ClientAddr`; `ignoreip` is RFC1918.

### MikroTik / path

- RouterOS 7.25.2. WAN 80/443 dstnat to the gateway. Hairpin masquerades LAN. Gateway outbound is the home WAN, not Mostar. TCP 7844 OK. No IPv6.

---

## G2.1–G2.5 diffs (applied except G2.5)

Example `edge` `172.30.0.0/24`, `cloudflared` `172.30.0.10`: no overlap with LAN/VPN /24s or live Docker networks. Image **`cloudflare/cloudflared:2026.12.2`**.

`gw_priority` **is supported**. Continue.

Copy secrets onto the gateway only on GO. Never print them.

### Combined G2.1–G2.3 (one Traefik recreate)

**Files:** `traefik/docker-compose.yaml`, `traefik/config/traefik/traefik.yaml`. Staging router is a **separate** file-provider YAML after the recreate (no extra Traefik restart).

Before editing: copy those two files to timestamped backups on the gateway (rollback source). Do **not** `git checkout` compose (it would fight the dirty UniFi/CrowdSec working tree).

**1. Pause healers** (B.5).

**2. Record** HTTPS status of every public hostname from the G0 table, plus TCP **25 / 587 / 993**. Keep the list.

**3. Copy secrets** (mode 600, not printed):

- `D:\Projects\docker-infrastructure\traefik\secrets\cf-dns.env` → gateway `…/traefik/secrets/cf-dns.env`
- `D:\Projects\docker-infrastructure\traefik\secrets\cloudflared.env` → gateway `…/traefik/secrets/cloudflared.env`

**4. Compose diffs** (`env_file` only, no extra volume; `gw_priority: 1` on `main-net`):

```diff
   traefik:
     image: "traefik:3.7.10"
+    env_file:
+      - ./secrets/cf-dns.env
     networks:
-      - main-net
+      main-net:
+        gw_priority: 1
+      edge: {}

+  cloudflared:
+    image: cloudflare/cloudflared:2026.12.2
+    container_name: cloudflared
+    restart: unless-stopped
+    command: tunnel --no-autoupdate --metrics 0.0.0.0:2000 run
+    env_file:
+      - ./secrets/cloudflared.env
+    networks:
+      edge:
+        ipv4_address: 172.30.0.10

 networks:
   main-net:
     driver: bridge
+  edge:
+    driver: bridge
+    ipam:
+      config:
+        - subnet: 172.30.0.0/24
```

No ports on `cloudflared`.

**5. `traefik.yaml` diffs** (keep existing trusted IPs; add `/32` on **websecure** only):

```diff
   websecure:
     forwardedHeaders:
       trustedIPs:
         - "127.0.0.1/32"
         # existing seven /24s unchanged
+        - "172.30.0.10/32"

 certificatesResolvers:
   omegaresolver:
     acme:
       email: zlatko@omega-it.solutions
       storage: /letsencrypt/acme.json
       httpChallenge:
         entryPoint: web
+  cloudflare-staging:
+    acme:
+      email: zlatko@omega-it.solutions
+      caServer: https://acme-staging-v02.api.letsencrypt.org/directory
+      storage: /letsencrypt/acme-cloudflare-staging.json
+      dnsChallenge:
+        provider: cloudflare
+        resolvers:
+          - "1.1.1.1:53"
+          - "8.8.8.8:53"
+  cloudflare:
+    acme:
+      email: zlatko@omega-it.solutions
+      storage: /letsencrypt/acme-cloudflare.json
+      dnsChallenge:
+        provider: cloudflare
+        resolvers:
+          - "1.1.1.1:53"
+          - "8.8.8.8:53"
```

**6. Recreate only Traefik (and start cloudflared):**

```
docker compose up -d traefik cloudflared
```

Not a full stack up.

**7. Staging cert on a throwaway router only.** New file `config/traefik/dynamic/_acme-test-tourguidesarajevo.yml` (file provider, no recreate):

```yaml
http:
  routers:
    acme-test.tourguidesarajevo.com:
      entryPoints:
        - websecure
      rule: "Host(`acme-test.tourguidesarajevo.com`)"
      service: noop@internal
      tls:
        certresolver: cloudflare-staging
        domains:
          - main: "acme-test.tourguidesarajevo.com"
```

Never set `certresolver: cloudflare-staging` on a live router. After Let’s Encrypt staging issues, curl the name (DNS-only A or `--resolve`). Then **delete** that YAML (and any test DNS record).

**8. Production resolver on Sarajevo apex only** (file provider). Leave `www` as `tls: {}` (SAN on apex). Leave aliases on `omegaresolver`.

```diff
       tls:
-        certresolver: omegaresolver
+        certresolver: cloudflare
         domains:
           - main: "tourguidesarajevo.com"
             sans:
               - "www.tourguidesarajevo.com"
```

**9. Re-test** every public hostname and mail ports 25/587/993. If anything that worked before is still down after **3 minutes**, roll back G2.1–G2.3 from the timestamped backups, `docker compose up -d traefik`, remove `cloudflared`, remove `edge`.

**10. Resume** watchdog + `traefik-recovery.timer`.

**Affects:** brief outage of all Traefik ports (including mail) during the one recreate. Default route stays on `main-net`. Staging/production ACME only after that, and only the test name then Sarajevo apex/`www`.

**Traefik restart:** **once**.

**Rollback:** restore the two backed-up files; `docker compose up -d traefik`; `docker compose rm -f cloudflared`; remove `edge` network. Do not proxy `mail`/`imap`/`smtp`/`link`.

### G2.4 CrowdSec (still after G2.1–G2.3, still before public tunnel traffic)

Do **not** add `172.30.0.10/32` to `clientTrustedIPs`.

```diff
           crowdsecLapiKeyFile: /etc/traefik/secrets/crowdsec-bouncer-api-key
+          forwardedHeadersTrustedIPs:
+            - "172.30.0.10/32"
           clientTrustedIPs:
             # existing seven /24s unchanged — no cloudflared /32
```

```
docker exec crowdsec cscli allowlists create cloudflared --description "cloudflared origin, never ban"
docker exec crowdsec cscli allowlists add cloudflared 172.30.0.10/32
```

Test forged `X-Forwarded-For: 203.0.113.9` from outside on the direct path: CrowdSec must log the real address.

**Affects:** routers with `crowdsec-bouncer@file`. **Traefik restart:** no. **Rollback:** revert bouncer YAML; delete allowlist `cloudflared`.

### G2.5 Monitoring (unchanged intent)

Telegraf also on `edge`; GET `http://172.30.0.10:2000/ready` → MQTT; HA binary sensor, 2 minutes. LAN Host-header check vs public `/ig-latest`. Denial-client sensor uses `ClientHost`. **Traefik restart:** no.

---

## Per-diff summary

| Diff | Other services | Traefik restart | Rollback |
|---|---|---|---|
| G2.1–G2.3 combined | `--no-deps` so the rest of the stack is not recreated. Extra Traefik recreates: second connector + ACME store. | **Several** | Restore backup compose + `traefik.yaml`; up `traefik` only; remove both `cloudflared*` / `edge` |
| G2.4 CrowdSec | Public CrowdSec routers | **No** | Revert bouncer YAML; drop allowlist |
| G2.5 MQTT/HA | Sensors / Telegraf | **No** | Revert telegraf/HA |

---

## Read-only checks (after PR, 2026-12-24 ~19:21–19:25 UTC)

Gateway compose was not pulled or checked out. Healers were not changed. G3 was not started.

### 1. Forged `X-Forwarded-For: 203.0.113.9` on the direct path from outside the LAN

**Not proven.** This workstation is on the LAN. Mostar `/tool fetch` reached `https://tourguidesarajevo.com/` (HTTP 200, WordPress HTML, not Cloudflare), but the TCP source Traefik saw was on **`172.16.91.0/24`**, which is already in `websecure.forwardedHeaders.trustedIPs`. That is a trusted hop, not an untrusted public client.

Access log (UA `g2-xff-mostar`, last 8 MiB of the 24 GB JSON log):

| Line | `ClientAddr` (socket) | `ClientHost` | Status | `203.0.113.9` in headers |
|---|---|---|---|---|
| access-start-log | 172.16.91.0/24 | 172.16.91.0/24 (real socket) | none | no |
| completed request | 172.16.91.0/24 | **`203.0.113.9` (forged)** | 200 | yes |

Traefik honored the forged header **because the source /24 is trusted**. That is the opposite of the outside-LAN test.

CrowdSec:

- Bouncer `forwardedHeadersTrustedIPs` is only `172.30.0.10/32` and `.11/32`, so the plugin should **not** trust XFF from 172.16.91.0/24. That /24 **is** in `clientTrustedIPs`, so the bouncer skips remediation for that client.
- File acquisition (`type: traefik` on `/var/log/traefik/access.log`) parses Traefik JSON `ClientHost`. The completed line therefore feeds CrowdSec **`203.0.113.9`**. `cscli decisions` / `cscli alerts --ip 203.0.113.9`: none (a single 200 GET is not a scenario).
- Telegraf Influx tags `ClientAddr` (socket), not `ClientHost`.

Need a client whose source IP is **not** in Traefik’s trusted list (loopback, the seven LAN/VPN /24s, or the two cloudflared /32s). Cellular, not home Wi-Fi and not Mostar VPN:

```bash
curl -svo /dev/null --connect-timeout 20 \
  -H "X-Forwarded-For: 203.0.113.9" \
  -H "User-Agent: g2-xff-phone" \
  https://tourguidesarajevo.com/
```

`.com` is still DNS-only to the origin, so that is the direct path. After it returns, say so and the access log can be grepped for `g2-xff-phone`. Pass = `ClientHost` is the phone’s public address, not `203.0.113.9`.

### 2. What used gateway:8080 before the recreate; did loopback break anything?

G2 did **not** change the 8080 publish. `origin/main` already has `"127.0.0.1:8080:8080"`. Commit `539a195` (2026-12-18, Warpgate SSO) replaced `"10.0.10.6:8080:8080"` with loopback so the perimeter VLAN cannot skip SSO.

What used host **gateway:8080** (Traefik’s insecure API):

- LAN browsers / scripts hitting `10.0.10.6:8080` for the dashboard (intentionally closed 2026-12-18).
- Host healthchecks: `ensure-traefik-up.sh` / `ensure-traefik-stack-up.sh` `http://127.0.0.1:8080/ping` (already loopback).

What did **not** use the host publish, and still does not:

- Warpgate → `http://traefik:8080/` on the Docker network.
- CrowdSec LAPI `crowdsec:8080` (different container).
- Commented UniFi `192.168.89.6:8080` (UniFi inform, not Traefik).

Live Traefik after the G2 recreate (created 2026-12-24 19:15 UTC, **healthy**): `8080/tcp` → `127.0.0.1:8080` only. Healthcheck still hits `/ping` and the CrowdSec middleware API on that loopback. No sign the G2 recreate broke dashboard SSO or ping.

### 3. Next 01:00 reboot and `compose up -d` vs running now

`/etc/cron.d/traefik-stack-reboot`: `CRON_TZ=America/New_York`, `0 1 * * *` → **Friday 2026-12-25 01:00 EST = 06:00 UTC**.

That runs `graceful-scheduled-reboot.sh`: `docker compose stop` of Traefik then the rest of the stack, then `shutdown -r +1`. After boot, `traefik-stack-boot.service` starts crowdsec, then traefik, then full `docker compose up -d`.

`docker compose up -d --dry-run` against **what is running now** (no reboot):

| Container | Dry-run |
|---|---|
| `telegraf-traefik-logs` | **Recreate** (compose lists `main-net` + `edge`; live is `main-net` only, `gwp=0`) |
| `traefik-warpgate-init-1` | **Start** then **Exited** (oneshot `chown`; already exited; boot always runs this) |
| All other compose services, including `traefik`, `cloudflared`, `cloudflared-2` | **Running** (no create, no recreate) |

**Create:** none. **Recreate:** only Telegraf. **Change:** warpgate-init oneshot rerun (normal every boot).

Tonight after `compose stop` + reboot, every `unless-stopped` container stays down until the boot `up -d` **starts** it. That is start-from-stopped, not recreate, except Telegraf, which still **recreates** onto `edge`. `cloudflared` / `cloudflared-2` are `restart: always`, so Docker may bring them up at daemon start; compose then leaves them Running.

**Risk (Telegraf only):** attaching Telegraf to `edge` without `gw_priority`. Docker may pick `traefik_edge` as the default route (`traefik_edge` sorts before `traefik_main-net`). That can break Telegraf’s CrowdSec / MQTT / Influx path on `main-net`. G2.5 (the reason Telegraf is on `edge`) is **not** applied, so this recreate buys nothing tonight.

**Prevent tonight (not done):** drop `- edge` from Telegraf in the live gateway compose so dry-run is a no-op for Telegraf until G2.5. Alternatives: set `gw_priority: 1` on Telegraf `main-net`, or skip one reboot (comment the `cron.d` line). Do not use boot `--no-recreate` globally.

Traefik live `restart=always` vs compose `unless-stopped` did **not** trigger a dry-run recreate.

### 4. Is `acme-cloudflare.json` in the every-minute `acme.json` backup?

**No.** Root crontab:

```
* * * * * flock -n /run/traefik-acme-rsync.lock timeout 45 rsync -a --delete /etc/traefik/letsencrypt/acme.json /nfs/publicshare2/certs/ || true
```

That copies only the **legacy** `/etc/traefik/letsencrypt/acme.json` (287277 bytes) to `/nfs/publicshare2/certs/acme.json`. Dest listing: `acme.json`, `certs/`, `dump/`, `private/` — no `acme-cloudflare.json`.

Live DNS-01 store is `/nfs/letsencrypt/acme-cloudflare.json` (16112 bytes), next to live `acme.json` (666544). `traefik-certs-dumper` watches only `/letsencrypt/acme.json`. Staging `acme-cloudflare-staging.json` is also not in the minute rsync.

---

## STOP

PR **!43** is open with the full five-file diff. Not merged. Gateway git left alone.

Not applied: G2.5 monitoring, alias Single Redirects (`dynamic-redirect.write`). Forged-XFF on a true untrusted path still needs the phone curl above.

**Do not start G3.**

---

## Full diff vs `main` (same as MR !43)

```diff
diff --git a/traefik/config/traefik/dynamic/_crowdsec-bouncer.yml b/traefik/config/traefik/dynamic/_crowdsec-bouncer.yml
index bafba81..61d05c9 100644
--- a/traefik/config/traefik/dynamic/_crowdsec-bouncer.yml
+++ b/traefik/config/traefik/dynamic/_crowdsec-bouncer.yml
@@ -9,7 +9,11 @@ http:
           crowdsecLapiHost: crowdsec:8080
           crowdsecLapiPath: "/"
           crowdsecLapiKeyFile: /etc/traefik/secrets/crowdsec-bouncer-api-key
+          forwardedHeadersTrustedIPs:
+            - "172.30.0.10/32"
+            - "172.30.0.11/32"
           # Match _global-middlewares local_only ranges so LAN/VPN clients skip remediation.
+          # Do not put cloudflared /32 here.
           clientTrustedIPs:
             - "10.0.10.0/24"
             - "192.168.88.0/24"
diff --git a/traefik/config/traefik/dynamic/tourguidesarajevo.com.yml b/traefik/config/traefik/dynamic/tourguidesarajevo.com.yml
index 4a4cb14..38ce4ad 100644
--- a/traefik/config/traefik/dynamic/tourguidesarajevo.com.yml
+++ b/traefik/config/traefik/dynamic/tourguidesarajevo.com.yml
@@ -19,7 +19,7 @@ http:
         - crowdsec-bouncer@file
       rule: "Host(`tourguidesarajevo.com`)"
       tls:
-        certresolver: omegaresolver
+        certresolver: cloudflare
         domains:
           - main: "tourguidesarajevo.com"
             sans:
diff --git a/traefik/config/traefik/traefik.yaml b/traefik/config/traefik/traefik.yaml
index 980ebd0..a5e6de0 100644
--- a/traefik/config/traefik/traefik.yaml
+++ b/traefik/config/traefik/traefik.yaml
@@ -80,6 +80,8 @@ entryPoints:
         - "172.16.89.0/24"
         - "172.16.90.0/24"
         - "172.16.91.0/24"
+        - "172.30.0.10/32"
+        - "172.30.0.11/32"
     http:
       middlewares:
         - access-start-log@file
@@ -136,3 +138,22 @@ certificatesResolvers:
       httpChallenge:
         # used during the challenge
         entryPoint: web
+  cloudflare-staging:
+    acme:
+      email: zlatko@omega-it.solutions
+      caServer: https://acme-staging-v02.api.letsencrypt.org/directory
+      storage: /letsencrypt/acme-cloudflare-staging.json
+      dnsChallenge:
+        provider: cloudflare
+        resolvers:
+          - "1.1.1.1:53"
+          - "8.8.8.8:53"
+  cloudflare:
+    acme:
+      email: zlatko@omega-it.solutions
+      storage: /letsencrypt/acme-cloudflare.json
+      dnsChallenge:
+        provider: cloudflare
+        resolvers:
+          - "1.1.1.1:53"
+          - "8.8.8.8:53"
diff --git a/traefik/docker-compose.yaml b/traefik/docker-compose.yaml
index b12413b..814ff5f 100644
--- a/traefik/docker-compose.yaml
+++ b/traefik/docker-compose.yaml
@@ -69,6 +69,8 @@ services:
   traefik:
     container_name: traefik
     image: "traefik:3.7.10"
+    env_file:
+      - ./secrets/cf-dns.env
     restart: unless-stopped
     stop_grace_period: 60s
     depends_on:
@@ -122,7 +124,9 @@ services:
       # EntryPoints (including web → websecure redirect) come from traefik.yaml only.
       # Do not pass --entryPoints.web.address here: it can replace the web entrypoint and drop HTTP redirects → 404 on :80.
     networks:
-      - main-net
+      main-net:
+        gw_priority: 1
+      edge: {}
     deploy:
       replicas: 1
       restart_policy:
@@ -233,6 +237,7 @@ services:
       - ./config/fail2ban/log:/var/log/fail2ban:ro
     networks:
       - main-net
+      - edge

   # Dump recent CrowdSec alerts (host/path meta) for decisions enrichment.
   crowdsec-alerts-dump:
@@ -598,6 +603,45 @@ services:
     networks:
       - main-net

+  cloudflared:
+    image: cloudflare/cloudflared:2026.12.2
+    container_name: cloudflared
+    restart: always
+    command: tunnel --no-autoupdate --metrics 0.0.0.0:2000 run
+    env_file:
+      - ./secrets/cloudflared.env
+    healthcheck:
+      test: ["CMD", "cloudflared", "tunnel", "--metrics", "127.0.0.1:2000", "ready"]
+      interval: 10s
+      timeout: 5s
+      retries: 3
+      start_period: 20s
+    networks:
+      edge:
+        ipv4_address: 172.30.0.10
+
+  cloudflared-2:
+    image: cloudflare/cloudflared:2026.12.2
+    container_name: cloudflared-2
+    restart: always
+    command: tunnel --no-autoupdate --metrics 0.0.0.0:2000 run
+    env_file:
+      - ./secrets/cloudflared.env
+    healthcheck:
+      test: ["CMD", "cloudflared", "tunnel", "--metrics", "127.0.0.1:2000", "ready"]
+      interval: 10s
+      timeout: 5s
+      retries: 3
+      start_period: 20s
+    networks:
+      edge:
+        ipv4_address: 172.30.0.11
+
 networks:
   main-net:
     driver: bridge
+  edge:
+    driver: bridge
+    ipam:
+      config:
+        - subnet: 172.30.0.0/24
diff --git a/traefik/scripts/ensure-traefik-stack-up.sh b/traefik/scripts/ensure-traefik-stack-up.sh
index 74f9c27..4e0d4e3 100755
--- a/traefik/scripts/ensure-traefik-stack-up.sh
+++ b/traefik/scripts/ensure-traefik-stack-up.sh
@@ -30,6 +30,8 @@ REQUIRED_SERVICES=(
   fail2ban
   gateway-copies-static
   gateway-copies-refresher
+  cloudflared
+  cloudflared-2
 )
```

