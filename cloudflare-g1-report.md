# Cloudflare Tunnel G1 report

Date: 2026-12-24. Scope: Phase G1 only. No Cloudflare writes. Port forwards 80/443 were not touched. G2 not started.

Backups and the worker hosts file contain internal addresses. They live outside git (`.cursor/secrets/`, gitignored). This report is a G1 snapshot.

## 1. MikroTik backup

**Verified.**

- Binary: `cf-g1-20261224-154522.backup` (238383 bytes)
- Text export: `cf-g1-20261224-154522.rsc` (53226 bytes)
- Copies on the router under those names, and locally under `.cursor/secrets/mikrotik-g1/`

REST cannot download `.backup` / `.rsc` bodies. FTP was **disabled** beforehand. It was enabled only for this workstation (`address=/32`), the two files were pulled, then FTP was disabled again. Confirmed `ftp` `disabled=true` after.

RouterOS Safe Mode is a Winbox/SSH session flag. This REST session cannot enter it. The only service change was that FTP window, now reverted.

**Rollback (router config):** none needed for G1 (no NAT/filter/routing/DNS edits). To restore the snapshot later: `/system backup load name=cf-g1-20261224-154522` then reboot (not done).

## 2. Outbound 7844

**Added nothing.** G0 TCP 7844 succeeded both regions. No filter/NAT looks like it blocks UDP 7844 from the gateway. LAN sources are accepted in forward.

## 3. Routing vs Mostar

**Added nothing.** G0: gateway default is the home WAN, not the Mostar table.

## 4. AO Quill LAN path

**Verified.** Hosts file on the AO Quill worker LXC only (not MikroTik static DNS for the other names).

Pinned to the gateway LAN address:

- tourguidesarajevo.com, www.tourguidesarajevo.com
- tourguidemedjugorje.com, www.tourguidemedjugorje.com
- tourguidemostar.com, www.tourguidemostar.com

Marker: `cf-g1-cloudflare-tunnel-lan-pin`. Backup of the previous hosts file: `/etc/hosts.cf-g1-pre` on that LXC.

`getent hosts` for all six names returns the gateway LAN address. Worker `HEAD/GET` of the three apex names and `www.tourguidesarajevo.com` returned **200** (`nginx/1.24.0`).

**Existing MikroTik static DNS (left in place, not deleted):** `tourguidemostar.com` (and unrelated names). No static entries for Sarajevo, Medjugorje, or any `www`.

**Rollback (worker):** copy `/etc/hosts.cf-g1-pre` over `/etc/hosts` on the AO Quill worker LXC.

## 5. Port forwards

**Not touched.**

## Public services after G1

From this workstation (old path, no `cf-ray`):

| URL | Status |
|---|---|
| https://tourguidesarajevo.com/ | 200 |
| https://tourguidemedjugorje.com/ | 200 |
| https://tourguidemostar.com/ | 200 |
| https://ha.mostardesigns.com/ | 200 |
| https://omega-it.solutions/ | 200 |
| https://git.omega-it.solutions/ | 302 |
| https://nextcloud.mostardesigns.com/ | 302 |
| https://mail.mostardesigns.com/ | 200 |
| https://grafana.mostardesigns.com/ | **502** |

Grafana 502 is unrelated to G1 (no forward or Traefik change). It was not investigated further.

---

## STOP G1

Waiting on approval before G2 (Sarajevo zone must be active and DNS-only first).
