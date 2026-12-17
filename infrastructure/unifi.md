# UniFi OS Server (Wi-Fi controller)

Cut over from linuxserver UniFi Network Application in Docker on the Beelink to **UniFi OS Server** in a privileged Proxmox LXC. APs were moved with Layer-3 inform. Docker UniFi is stopped; host data was left on the Beelink for rollback.

## Runtime

| | |
| :--- | :--- |
| **Host** | Proxmox LXC **CT 195** (privileged, UniFi OS Server) |
| **IP** | `10.0.10.21` |
| **Console UI** | `https://10.0.10.21:11443` |
| **Public name** | `https://unifi.mostardesigns.com` (Traefik on `10.0.10.6`, `local_only`, backend `https://10.0.10.21:11443`) |
| **Device inform** | `http://10.0.10.21:8080/inform` |
| **STUN** | UDP `3478` |
| **Local owner** | `md-admin` (break-glass and Home Assistant UniFi API). Not an IPA user. |

Do not factory-wipe the OS to "fix" login lockouts. Traefik hostname logins can 429 while the IP still works.

## Access points

Inventory and CSS326 ports: [services/unifi.md](../services/unifi.md). Management VLAN is `10.0.30.0/28`.

Kuca `ap-*` filter: `10.0.30.0/28` may reach **both**:

- `10.0.10.21` TCP `8080` and UDP `3478` (live controller)
- `192.168.89.6` TCP `8080` / `8880` and UDP `3478` (old Docker inform, kept for rollback)

Adopt or recover an AP with:

```text
set-inform http://10.0.10.21:8080/inform
```

## Home Assistant

The `unifi` integration talks to UniFi OS at **`10.0.10.21:11443`** as **`md-admin`**. That lives in HA `.storage`, not YAML. After an OS password change, patch the entry while Core is down or HA will save the old secret on shutdown.

## Identity (FreeIPA LDAP)

UniFi OS Server has no OIDC/SAML/Kerberos SSO. House directory sync is **UniFi Identity LDAP** against FreeIPA.

| | |
| :--- | :--- |
| **Directory** | `10.0.10.10:389` (simple bind; LDAPS skipped because house httpd is LE, not the IPA CA) |
| **Bind DN** | `uid=unifi,cn=users,cn=accounts,dc=mostardesigns,dc=com` |
| **User base** | `cn=users,cn=accounts,dc=mostardesigns,dc=com` |
| **Group base** | `cn=groups,cn=accounts,dc=mostardesigns,dc=com` |
| **Unique id** | `ipaUniqueID` |
| **User class** | `inetorgperson` |
| **Group class** | `ipausergroup` |

Bind password is gitignored (docker-infrastructure `.cursor/secrets/.unifi-ldap`). Do not commit it.

**Import policy:** IPA group `admins` only, not all of `cn=users` (service accounts live there). Household members imported:

- Zlatko Lakisic (`zlatko.lakisic@mostardesigns.com`) — UniFi **Super Admin**
- Adna Lakisic (`adna.lakisic@mostardesigns.com`) — UniFi **Super Admin**

IPA `admin` and `freeradius` are in `admins` but must not stay as UniFi users.

**Console login** at `https://unifi.mostardesigns.com`: Email or Username = IPA mail, Password = IPA password. LDAP delegate auth is on. `md-admin` remains the local owner.

## Identity LDAP UI proxy

UniFi OS Server nginx sends `/proxy/users/` to ulp-go (`9080`). Identity LDAP admin APIs live on directory (`127.0.0.1:13080`). Without a longer prefix location, the Identity Directory screens 404.

Canonical snippet: [unifi-os/shared-runnable-directory-admin.conf](unifi-os/shared-runnable-directory-admin.conf). On the LXC it must exist as:

`/data/unifi-core/config/http/shared-runnable-directory-admin.conf`

inside the `uosserver` container (included via `shared-runnable-*.conf`). Copy it in and `nginx -s reload` (do not restart APs). Re-apply after a UniFi OS upgrade if Identity LDAP UI 404s again.

## Cached firmware downloads (`pasta` MTU and inform timeout)

Because VLAN 30 APs have no direct internet access, firmware updates are served from the controller cache on port `8080` (`/dl/firmware-cached/...`). With `pasta`'s default tap MTU (`65520`, MSS `61440`) and Tomcat's 5-second write timeout, slower AP transfers can stall with heavy internal retransmits and abort with `ClientAbortException: java.net.SocketTimeoutException` (`Unable to prepare download`).

Two host/container settings on CT 195 resolve this without replacing the bundled `pasta` binary (`2026_10_02.cba3570`):

1. **Set `pasta` tap MTU to `1500`** in `/home/uosserver/.config/containers/containers.conf` (keep `0600 uosserver:uosserver`):

   ```toml
   [network]
   pasta_options = ["--mtu", "1500"]
   ```

2. **Raise the port `8080` write timeout to 60 s** in `/data/unifi/data/system.properties` (host volume path `/home/uosserver/.local/share/containers/storage/volumes/uosserver_data/_data/unifi/data/system.properties`):

   ```properties
   inform.timeout=60000
   ```

Stop `uosserver.service` before editing `system.properties` so `ace.jar` does not overwrite it on shutdown, then start the service again and verify `pasta` runs with `--mtu 1500` and container `eth0` reports `mtu 1500`. Re-check after a CT 195 rebuild or UniFi OS Server reinstall.

## Rollback (Docker)

Compose UniFi services on the Beelink are commented out. Data left at `/var/unifi-network-application/`. Traefik already points at the LXC; switching back means Traefik + inform + Kuca rules, not a factory reset of the APs.

## Related

- [FreeIPA](freeipa.md)
- [Proxmox](proxmox.md) (CT 195)
- [Network controller / Traefik](network_controller.md)
- docker-infrastructure: `traefik/config/traefik/dynamic/unifi.mostardesigns.com.yml`
