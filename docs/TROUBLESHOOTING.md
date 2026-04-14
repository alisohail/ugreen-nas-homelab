# Troubleshooting Guide

Return to [README](../README.md).

Use this guide when something is broken and you need fast diagnosis and fixes.


---

## Table of Contents

1. [Quick Triage](#1-quick-triage)
2. [Core Services](#2-core-services)
3. [VPN and Download Stack](#3-vpn-and-download-stack)
4. [App Proxy Issues](#4-app-proxy-issues)
5. [App Connectivity Checks](#5-app-connectivity-checks)
6. [Immich Redis Permission Error](#6-immich-redis-permission-error)
7. [Uptime Kuma DNS Issues](#7-uptime-kuma-dns-issues)
8. [Last Resort Reset](#8-last-resort-reset)


---

## 1. Quick Triage

🧭 Start here first:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/container-health.sh
docker ps --format "table {{.Names}}\t{{.Status}}"
```

▶️ If one container is failing, inspect logs and safely recreate it:

```bash
docker logs --tail 120 <container-name>
bash scripts/ops/safe-recreate-container.sh <container-name>
```

💡 `safe-recreate-container.sh` automatically waits for full removal and pauses `deunhealth` to avoid restart races.


---

## 2. Core Services

### Pi-hole unreachable

▶️ Pi-hole unreachable checks:

```bash
ip addr show macvlan-host
ip route show dev macvlan-host
sudo systemctl restart docker-macvlan-init
cat /volume1/docker/docker-compose/macvlan-status.log
```

### Pi-hole recreate fails with "Address already in use"

`safe-recreate-container.sh` checks for static IP conflicts before attempting recreate. If a conflict is detected it exits immediately with a message like:

```
ERROR: static IP conflict - pihole needs 172.20.0.10 on homelab_proxy
       but it is currently held by: some-other-container
```

💡 **Why this happens on existing deployments:** All services now have static `ipv4_address` assignments, so Docker can no longer steal IPs dynamically. However if your proxy network was created *before* these static IPs took effect, stale container endpoints from a previous run may still hold the addresses. The fix is a one-time network recreation:

```bash
cd /volume1/docker/docker-compose
docker network rm homelab_proxy
bash scripts/docker-compose-restart.sh
```

If `COMPOSE_PROJECT_NAME` is not `homelab`, replace `homelab_proxy` with `<COMPOSE_PROJECT_NAME>_proxy`.

⚠️ **If the error is a macvlan IP conflict instead**, run:

```bash
cd /volume1/docker/docker-compose
docker rm -f pihole 2>/dev/null || true
sudo systemctl restart docker
sudo systemctl restart docker-macvlan-init
bash scripts/ops/safe-recreate-container.sh pihole
```

✅ Verify no duplicate endpoint is using your Pi-hole IPs:

```bash
grep -E '^(PIHOLE_PROXY_IP|PIHOLE_MACVLAN_IP)=' .env
docker network inspect homelab_proxy --format '{{range .Containers}}{{println .Name .IPv4Address}}{{end}}'
docker network inspect homelab_macvlan --format '{{range .Containers}}{{println .Name .IPv4Address}}{{end}}'
```

### Home Assistant unreachable via NPM

⚙️ Home Assistant unreachable via NPM:

Forward target must be NAS host networking address:

- Use `NAS_IP:8123` in NPM upstream.

### NPM recreate fails with "Address already in use"

▶️ Use safe recreate (handles common Docker race conditions):

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/safe-recreate-container.sh npm
```

⚠️ If it still fails after retries, use this last-resort daemon reset and retry:

```bash
sudo systemctl restart docker
cd /volume1/docker/docker-compose
bash scripts/ops/safe-recreate-container.sh npm
```

⚠️ Note: restarting Docker briefly interrupts all containers.


---

## 3. VPN and Download Stack

### VPN not connecting (Gluetun)

▶️ VPN not connecting checks:

```bash
docker logs gluetun
```

✅ Check:

- `VPN_SERVICE_PROVIDER`
- `VPN_TYPE`
- `/volume1/docker/config/media/gluetun/wg0.conf` exists and has valid provider config
- `wg0.conf` matches your intended endpoint/profile

### qBittorrent WebUI says Unauthorized

▶️ qBittorrent WebUI fix:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/fix-qbittorrent-webui.sh --restart
```


---

## 4. App Proxy Issues

### SABnzbd hostname verification failed

🛠️ If NPM proxy access shows host verification errors:

```bash
# Ensure .env has hostname plus trusted subnets
SABNZBD_HOST_WHITELIST=<SUBDOMAIN_SABNZBD>.<DOMAIN_NAME>
LAN_SUBNET=<your-lan-cidr>
PROXY_SUBNET=<your-docker-proxy-cidr>

cd /volume1/docker/docker-compose
bash scripts/ops/fix-sabnzbd-hostname.sh --restart
```

This updates `host_whitelist` and `local_ranges` in `sabnzbd.ini` so SABnzbd accepts both:

- your browser client subnet (`LAN_SUBNET`)
- your reverse proxy source subnet (`PROXY_SUBNET`, e.g. `172.20.0.0/24`)

💡 If logs show warnings like `Refused connection from ...172.20.0.11 (X-Forwarded-For: 192.168.x.x)`, your proxy subnet was not trusted yet.

🔎 Quick example values:

- `SABNZBD_HOST_WHITELIST=sabnzbd.download.yourdomain.com`
- `LAN_SUBNET=192.168.68.0/22`

⚙️ If your LAN subnet is different from `.env`, pass it directly:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/fix-sabnzbd-hostname.sh --local-ranges 192.168.1.0/24 --restart
```


---

## 5. App Connectivity Checks

✅ Use these quick checks when apps cannot talk to each other:

| Problem | Check | Expected / Fix |
| --- | --- | --- |
| ARR imports fail or copy instead of hardlink | Root folders in Sonarr/Radarr | Must be `/data/media`, not host-local paths |
| Seerr cannot reach Sonarr/Radarr | Hostnames in Seerr service settings | Use `gluetun` host |
| Sonarr/Radarr cannot reach qBittorrent | Download client host/port | Use `localhost:8085` inside VPN namespace setup |
| Prowlarr cannot use Byparr | FlareSolverr-compatible URL | Must be `http://localhost:8191` |

🛠️ If request workflows are stuck at `Requested`, verify Jellyfin sync and metadata matching in Seerr, Sonarr, and Radarr.


---

## 6. Immich Redis Permission Error

⚠️ If `immich-redis` fails with errors like:

- `can't open the RDB file dump.rdb for reading: Permission denied`
- `directory '/data' is not writable by current user (999)`

💡 then the mounted Redis data path on the host has incorrect ownership/permissions.

▶️ Fix while keeping existing Redis files:

```bash
cd /volume1/docker/docker-compose
sudo chown -R 999:999 /volume1/docker/config/media/immich/redis
sudo find /volume1/docker/config/media/immich/redis -type d -exec chmod 755 {} +
sudo find /volume1/docker/config/media/immich/redis -type f -exec chmod 640 {} +
bash scripts/ops/safe-recreate-container.sh immich-redis
docker logs --tail 100 immich-redis
```

▶️ If permissions are still broken, recreate only Redis cache data directory:

```bash
cd /volume1/docker/docker-compose
sudo mv /volume1/docker/config/media/immich/redis /volume1/docker/config/media/immich/redis.bak.$(date +%F-%H%M%S)
sudo mkdir -p /volume1/docker/config/media/immich/redis
sudo chown -R 999:999 /volume1/docker/config/media/immich/redis
sudo chmod 755 /volume1/docker/config/media/immich/redis
bash scripts/ops/safe-recreate-container.sh immich-redis
```

ℹ️ Note: A `vm.overcommit_memory` warning may appear in logs. It is recommended to fix, but it is usually not the immediate startup blocker for this specific error.


---

## 7. Uptime Kuma DNS Issues

If Uptime Kuma reports DNS errors such as:

- `getaddrinfo ENOTFOUND`
- `getaddrinfo EAI_AGAIN`

that usually means the container cannot reliably resolve your local app hostnames.

In this stack, Uptime Kuma should use Docker DNS plus static host mappings for your homelab domains instead of repeatedly querying Pi-hole for every monitor check.

▶️ Fix flow:

1. Recreate Uptime Kuma after the compose DNS/host-mapping update.
2. Confirm the failing hostname resolves inside the container.
3. If it does not resolve, verify the hostname value itself is correct in the monitor.

▶️ Useful checks:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/safe-recreate-container.sh uptime-kuma
docker exec uptime-kuma getent hosts <your-hostname>
```

If Pi-hole logs show rate-limiting for the Uptime Kuma container IP, that is a sign the old monitor resolution path was generating too many DNS requests.


---

## 8. Last Resort Reset

⚠️ Use this only when you want to wipe Docker app state and rebuild without deleting media/photos/backups.

```bash
cd /volume1/docker/docker-compose
sudo bash scripts/ops/fresh-install-reset.sh
```

🧹 What it removes:

- containers for current `COMPOSE_PROJECT_NAME`
- compose networks for that project
- macvlan host bridge/service created by this repo
- app config data under `SSD_VOLUME_ROOT + CONFIG_ROOT`

✅ What it keeps:

- media under `HHD_VOLUME_ROOT + MEDIA_ROOT`
- photos under `HHD_VOLUME_ROOT + PHOTOS_ROOT`
- backups under `HHD_VOLUME_ROOT + BACKUP_ROOT`
