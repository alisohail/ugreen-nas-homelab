# Setup Guide

Return to [README](../README.md).

This is the full beginner path for getting the homelab online.

## Step 0 - Before You Begin

Check these off first:

- Docker is installed on the NAS
- SSH is enabled
- You know your NAS IP
- You know your router IP and DHCP range
- You have VPN credentials for Gluetun
- You have a Tailscale account
- You have a domain if you want HTTPS hostnames

Recommended storage split:

| Volume | Used for |
| --- | --- |
| `/volume1` | media library, photos, backups |
| `/volume2` | Docker config and this repo |

## Step 10 - Copy Files To The NAS

Put this repo at:

```text
/volume2/docker/
```

Expected layout:

```text
/volume2/docker/
|- compose/
|- docs/
|- scripts/
|  |- ops/
|  |- compose.validate.sh
|  |- docker-compose-restart.sh
|  |- docker-compose-up.sh
|  |- docker-macvlan-init.sh
|  `- docker-macvlan-uninstall.sh
|- .env.example
|- .secrets.env.example
`- README.md
```

Then:

```bash
ssh root@YOUR_NAS_IP
cd /volume2/docker
chmod +x ./scripts/*.sh ./scripts/ops/*.sh
```

## Step 20 - Create Local Env Files

```bash
cd /volume2/docker
cp .env.example .env
cp .secrets.env.example .secrets.env
chmod 600 .secrets.env
```

## Step 30 - Fill In Your Settings

Edit both files:

```bash
nano /volume2/docker/.env
nano /volume2/docker/.secrets.env
```

Minimum `.env` values to verify:

```env
LAN_PARENT=eth0
TZ=America/Toronto
MACVLAN_SUBNET=192.168.68.0/24
MACVLAN_GATEWAY=192.168.68.1
MACVLAN_IP_RANGE=192.168.68.240/28
PIHOLE_MACVLAN_IP=192.168.68.241
HOST_MACVLAN_IP=192.168.68.239
LAN_SUBNET=192.168.68.0/24
VPN_SERVICE_PROVIDER=yourvpn
VPN_TYPE=openvpn
VPN_COUNTRIES=Canada
```

Minimum `.secrets.env` values:

```env
PIHOLE_PASSWORD=change-this
TS_AUTHKEY=tskey-example
VPN_USER=your-vpn-username
VPN_PWD=your-vpn-password
IMMICH_DB_PASSWORD=change-this-too
```

If you plan to run the photo stack, leave [compose/helper/hwaccel.ml.yml](../compose/helper/hwaccel.ml.yml) in place. That file is the bundled Immich OpenVINO helper used by `compose/photo.yml`.

## Step 40 - Install The Macvlan Bridge

```bash
cd /volume2/docker
sudo bash scripts/docker-macvlan-init.sh --install
```

Verify:

```bash
ip addr show macvlan-host
ip route show dev macvlan-host
cat /volume2/docker/macvlan-status.log
```

Expected:

- `macvlan-host` exists
- it has the host bridge IP from `.env`
- the route covers your `MACVLAN_IP_RANGE`

## Step 50 - Validate The Compose Config

```bash
cd /volume2/docker
bash scripts/compose.validate.sh
```

Do not continue until this passes.

This validation also checks that the Immich ML helper file exists before you try to start the photo stack.

## Step 60 - Start The Stack

```bash
cd /volume2/docker
sudo bash scripts/docker-compose-up.sh
```

Recommended first-run choice:

```text
4) All
```

Check status:

```bash
docker ps --format "table {{.Names}}\t{{.Status}}"
```

## Step 70 - Configure Each App

Use the dedicated app guide:

- [APP-CONFIG.md](APP-CONFIG.md)

Recommended order:

1. Jellyfin
2. qBittorrent
3. SABnzbd
4. Sonarr
5. Radarr
6. Prowlarr
7. Overseerr
8. Bazarr
9. Immich
10. Pi-hole
11. Nginx Proxy Manager
12. Utility apps

## Step 80 - Configure DNS, HTTPS, and Remote Access

### 80A. Pi-hole

Access:

```text
http://PIHOLE_MACVLAN_IP/admin
```

Do this next:

1. Log in with `PIHOLE_PASSWORD`
2. Set upstream DNS providers
3. Add local DNS records for your services

Example records:

| Hostname | Target |
| --- | --- |
| `jellyfin.domain.com` | NAS IP |
| `sonarr.domain.com` | NAS IP |
| `radarr.domain.com` | NAS IP |
| `prowlarr.domain.com` | NAS IP |
| `qbittorrent.domain.com` | NAS IP |
| `sabnzbd.domain.com` | NAS IP |
| `overseerr.domain.com` | NAS IP |
| `immich.domain.com` | NAS IP |
| `pihole.domain.com` | Pi-hole macvlan IP |

### 80B. Nginx Proxy Manager

Access:

```text
http://NAS_IP:81
```

Do this next:

1. Change default admin credentials
2. Create wildcard certificate with DNS challenge
3. Add proxy hosts

Important forwarding rules:

| App | Forward host | Port |
| --- | --- | --- |
| Sonarr | `gluetun` | `8989` |
| Radarr | `gluetun` | `7878` |
| Prowlarr | `gluetun` | `9696` |
| qBittorrent | `gluetun` | `8085` |
| SABnzbd | `gluetun` | `8080` |
| Jellyfin | `jellyfin` | `8096` |
| Overseerr | `seerr` | `5055` |
| Immich | `immich-server` | `2283` |
| Home Assistant | `NAS_IP` | `8123` |

### 80C. Tailscale

Verify:

```bash
docker exec tailscale tailscale status
```

For remote hostname resolution, add Pi-hole as nameserver in Tailscale admin.

## Step 90 - Turn On Monitoring, Safety Checks, and Backups

### 90A. Verify VPN kill switch

```bash
cd /volume2/docker
bash scripts/ops/vpn-leak-test.sh
```

Pass means qBittorrent is using Gluetun and not your host public IP.

### 90B. Add Uptime Kuma monitors

Suggested monitors:

| Monitor | Type | Target |
| --- | --- | --- |
| Pi-hole DNS | DNS | `PIHOLE_MACVLAN_IP:53` |
| Gluetun | HTTP | `http://gluetun:8000/v1/vpn/status` |
| Jellyfin | HTTP | `http://jellyfin:8096/health` |
| Immich | HTTP | `http://immich-server:2283/api/server/ping` |
| NPM 80 | TCP | `npm:80` |
| NPM 443 | TCP | `npm:443` |

### 90C. Verify backup readiness

```bash
cd /volume2/docker
bash scripts/ops/backup-verify.sh
```

### 90D. Configure Duplicati

Recommended jobs:

| Job | Source |
| --- | --- |
| `docker-configs` | `/volume2/docker/config`, `/volume2/docker/compose`, `/volume2/docker/.env` |
| `photos-library` | `your PHOTOS_ROOT path, for example /volume1/photos` |
| `media-library` | `your media library path under MEDIA_ROOT, for example /volume1/docker-media/data/media` |

## Step 100 - Final Acceptance Checklist

You are done when all of these are true:

- `bash scripts/ops/preflight-full.sh` passes
- `bash scripts/compose.validate.sh` passes
- `docker ps` shows expected containers running
- `bash scripts/ops/vpn-leak-test.sh` passes
- `bash scripts/ops/backup-verify.sh` has no failures
- Pi-hole answers DNS on its macvlan IP
- NPM proxy hosts open correctly
- Tailscale shows the NAS online
- Jellyfin sees your media libraries
- Sonarr and Radarr can talk to their download clients
- Immich loads and can upload photos
