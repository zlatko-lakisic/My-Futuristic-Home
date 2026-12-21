# Blagaj Wi-Fi (Kuca-Blagaj)

MikroTik hEX PoE `Kuca-Blagaj` at `192.168.87.1`, with a UniFi Nano HD on ether5. The Nano HD is managed from the NYC UniFi OS controller at `10.0.10.21`, in a separate UniFi site named **Blagaj**.

## Networks

| SSID | Bands | UniFi network | VLAN | Subnet | Gateway | Internet exit |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `Kuca-Blagaj` | 2.4 GHz and 5 GHz | Kuca-Blagaj VLAN 10 | 10 | `172.16.86.0/24` | `172.16.86.1` | Blagaj local internet, `ether1 - wan` |
| `Kuca-NYC` | 2.4 GHz and 5 GHz | Kuca-NYC VLAN 20 | 20 | `172.16.87.0/24` | `172.16.87.1` | NYC, through L2TP `mikrotik-kuca-l2tp` |

`Kuca-NYC` uses the same password as `Kuca-NYC` on the Mostar router.

The existing Blagaj LAN `192.168.87.0/24` is on bridge `nyc_bridge`. Traffic from that bridge is marked into routing table `via_nyc`, so the LAN, including the camera on ether3, exits through NYC. The Nano HD management address `192.168.87.254` is on that LAN.

Because of that, `Kuca-Blagaj` uses its own VLAN 10 so its clients leave through the Blagaj internet connection. The existing LAN routing was left unchanged.

## Blagaj router

- VLAN interfaces `vlan-kuca-blagaj` (VLAN 10) and `vlan-kuca-nyc` (VLAN 20) are on `nyc_bridge`. Bridge VLAN filtering stays off, so tagged frames from the access point reach these VLAN interfaces.
- DHCP servers `kuca-blagaj-dhcp` and `kuca-nyc-dhcp` serve the two subnets.
- Both VLAN interfaces are in the `LAN` and `OK-To-Route` interface lists.
- Mangle marks traffic entering `vlan-kuca-nyc` with routing mark `via_nyc`. A preceding rule accepts traffic from that VLAN to the router itself.
- NAT masquerades `172.16.86.0/24` out `ether1 - wan`.
- DNS static entry `unifi` points to `10.0.10.21`. DHCP option 43 `unifi-controller` (`0x01040A000A15`) is set on the `192.168.87.0/24` DHCP network so the access point finds the NYC controller.
- A configuration backup from before these changes is stored on the router as `backup-before-wifi.rsc`.

## NYC router

- L2TP peer `l2tp-blagaj-kuca` has address `172.16.91.4`.
- Route `172.16.87.0/24` via `172.16.91.4`, comment `blagaj:kuca-nyc`.
- Route `192.168.87.0/24` via `172.16.91.4`, comment `blagaj:kuca-blagaj`.
- NAT masquerades `172.16.87.0/24` out the WAN, comment `blagaj:kuca-nyc`.

## UniFi

- Site **Blagaj** (`blagaj`) contains only **Blagaj Nano HD**, MAC `D0:21:F9:BA:D1:AF`.
- The NYC site **Home** keeps its access points and its `Kuca` and `iot_wifi` networks.
- The access point reports inform URL `http://unifi:8080/inform`, resolved to `10.0.10.21`.
