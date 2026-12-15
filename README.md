# Homelab

## Switch ports

Front panels as cabled on 2026-12-15, read from each device's live link state.
A green LED marks a port with link.

### EdgeRouter X SFP (`router`, 192.168.42.1)

![EdgeRouter X SFP ports](docs/network/edgerouter.svg)

| Port | Description on router | Plugged into | VLANs |
|------|-----------------------|--------------|-------|
| eth0 | `rb260gsp` | RB260GSP port 1 | trunk 42, 52, 62, 69 |
| eth1 | `spare` | nothing | access 52 |
| eth2 | `spare` | nothing | trunk 42, 62, 69, 72 |
| eth3 | `guest device` | unidentified 100 Mb/s device | access 69 |
| eth4 | `spare` | nothing | access 69 |
| eth5 (SFP) | `wan-fiber` | fiber ONT (WAN) | VLAN 832, DHCP |

### CRS310-8G+2S+ (`sw-crs310`, 192.168.42.62)

![CRS310 ports](docs/network/crs310.svg)

| Port | Name on switch | Plugged into | VLANs |
|------|----------------|--------------|-------|
| 1 | `trunk-to-uplink` | RB260GSP port 4 | trunk 42, 52, 62, 69 |
| 2 | `revali` | revali (X520, `nic2`) | trunk 42, 52, 62, 69, 72 |
| 3 | `asarim` | nothing: asarim is on RB260GSP port 2 | access 42 (also untagged in 62) |
| 4 | `bmc-asarim` | nothing: asarim's iDRAC is unplugged | access 52 |
| 5 | `ether5` | nothing | none |
| 6 | `guest-spare` | UniFi U6-Lite access point | access 69 |
| 7 | `guest` | unidentified: link up, no MAC learned | access 69 |
| 8 | `powerhouse` | powerhouse (PC, 192.168.69.73) | access 69 |
| SFP+1 | `sfp-sfpplus1` | nothing | none |
| SFP+2 | `sfp-sfpplus2` | nothing | none |

### RB260GSP / CSS106-1G-4P-1S (`sw-rb260gsp`, 192.168.42.54)

![RB260GSP ports](docs/network/rb260gsp.svg)

| Port | Name on switch | Plugged into | VLANs |
|------|----------------|--------------|-------|
| 1 | `router` | router (EdgeRouter X SFP) | trunk 42, 52, 62, 69, 72 |
| 2 | `asarim` | asarim | trunk 42, 52, 62, 69, 72 |
| 3 | `spare` | nothing | trunk 42, 52, 62, 69, 72 |
| 4 | `crs310` | CRS310 port 1 | trunk 42, 52, 62, 69, 72 |
| 5 | `nas` | nas (nasse) | access 42 |
| SFP | `SFP` | nothing | none |
