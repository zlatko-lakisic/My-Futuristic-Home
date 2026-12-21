# Wireless infrastructure (UniFi APs)

Access points are Ubiquiti UniFi, managed by UniFi OS Server. Controller, inform, Traefik, FreeIPA Identity, and HA: [infrastructure/unifi.md](../infrastructure/unifi.md).

## Access point inventory

All APs are wired to CSS326 ports 13–16 on AP management VLAN 30 (`10.0.30.0/28`), with reservations on the MikroTik hAP ac. Wi-Fi client traffic stays tagged on VLANs 2 and 4 and reaches the router over the SFP1 trunk. The CSS326 has no PoE, so AP power stays on the midspan.

| AP | MAC | Address | CSS326 port |
| :--- | :--- | :--- | :--- |
| **Bottom Floor** | `78:45:58:80:78:EE` | `10.0.30.5` | 13 |
| **Backyard** | `F4:E2:C6:19:BF:A2` | `10.0.30.3` | 14 |
| **Top Floor** | `78:45:58:80:7F:6C` | `10.0.30.4` | 15 |

Port 16 is open for another AP. An older inventory listed nanoHDs in the Basement, Office and Top Hallway, plus a UAP-AC-M-US in the Backyard. Only the three APs above were on the network on 2026-11-08.

## Blagaj

**Blagaj Nano HD** (`D0:21:F9:BA:D1:AF`, `192.168.87.254`) is on ether5 of the Blagaj MikroTik and belongs to the separate UniFi site **Blagaj**. It broadcasts `Kuca-Blagaj` on VLAN 10 and `Kuca-NYC` on VLAN 20. Details: [infrastructure/mikrotik_blagaj_wifi.md](../infrastructure/mikrotik_blagaj_wifi.md).

## Inform

Live inform is `http://10.0.10.21:8080/inform`. Kuca `ap-*` rules allow VLAN 30 to that host on TCP 8080 and UDP 3478. The old Beelink inform `192.168.89.6:8080` is still allowed for rollback.
