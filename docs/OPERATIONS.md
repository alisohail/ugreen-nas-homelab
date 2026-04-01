# Operations Guide

Return to [README](../README.md).

Use this guide after the initial setup is done.

## Table of Contents

1. [1. For Non-Technical Users](#1-for-non-technical-users)
2. [2. Daily commands](#2-daily-commands)
3. [3. After changing config](#3-after-changing-config)
4. [4. Health and safety checks](#4-health-and-safety-checks)
5. [5. Uptime Kuma recommendations](#5-uptime-kuma-recommendations)
6. [6. Troubleshooting shortcuts](#6-troubleshooting-shortcuts)

## 1. For Non-Technical Users

Use this simple schedule:

- Before changing settings: run `bash scripts/compose.validate.sh`
- After changing settings: run `bash scripts/docker-compose-restart.sh`
- After first deploy or after a failure: run `bash scripts/ops/container-health.sh`
- Weekly health check: run `bash scripts/ops/preflight-full.sh`

How to read pass/fail quickly:

- Good: command exits cleanly and prints success text
- Needs attention: command prints `ERROR`, `FAIL`, or containers show restart loops in `docker ps`

## 2. Daily commands

### Validate before changes

```bash
cd /volume2/docker
bash scripts/compose.validate.sh
```

### Verify host compatibility (UGOS prerequisites)

```bash
cd /volume2/docker
bash scripts/ops/host-compat-check.sh
```

### First-run or redeploy

```bash
cd /volume2/docker
sudo bash scripts/docker-compose-up.sh
```

### Restart one or more containers

```bash
cd /volume2/docker
bash scripts/docker-compose-restart.sh sonarr radarr prowlarr
```

### Restart an entire stack

```bash
cd /volume2/docker
bash scripts/docker-compose-restart.sh
```

### Check healthy vs unhealthy quickly

```bash
cd /volume2/docker
bash scripts/ops/container-health.sh
```

### Re-run only one failed container

```bash
cd /volume2/docker
bash scripts/docker-compose-restart.sh <container-name>
```

If that is not enough, safely recreate just that container:

```bash
cd /volume2/docker
bash scripts/ops/safe-recreate-container.sh <container-name>
```

What this script now does automatically:

- waits until the old container is fully removed
- temporarily pauses `deunhealth` and `watchtower`
- recreates the target container
- resumes `deunhealth` and `watchtower` after completion

Why this matters:

- prevents common restart races where edge services (like `npm`) can fail with `Address already in use` during rapid remove/recreate cycles

Optional flag:

```bash
bash scripts/ops/safe-recreate-container.sh --no-pause-automation <container-name>
```

### Safely stop a container before redoing config

```bash
cd /volume2/docker
docker stop <container-name>
docker logs --tail 100 <container-name>
```

Use this when you want to inspect the last failure before restarting or recreating it.

### Watch logs

```bash
docker logs -f gluetun
docker logs -f qbittorrent
docker logs -f pihole
```

### Check running state

```bash
docker ps --format "table {{.Names}}\t{{.Status}}"
```

### Check compose project identity

The scripts use `COMPOSE_PROJECT_NAME` from `.env` (default `homelab`).

```bash
grep '^COMPOSE_PROJECT_NAME=' /volume2/docker/.env
docker compose ls
docker ps --filter "label=com.docker.compose.project=homelab"
```

If you changed `COMPOSE_PROJECT_NAME` to something else, replace `homelab` in the last command.

## 3. After changing config

### `.env` or `.secrets.env`

```bash
nano /volume2/docker/.env
nano /volume2/docker/.secrets.env
bash scripts/compose.validate.sh
bash scripts/docker-compose-restart.sh
```

### Hostname or domain changes

If you change any of these:

- `DOMAIN_NAME`
- any `SUBDOMAIN_*` value
- `HOMEPAGE_ALLOWED_HOSTS`
- `SABNZBD_HOST_WHITELIST`

Do this in order:

```bash
cd /volume2/docker
bash scripts/compose.validate.sh
bash scripts/ops/add-all-proxy-dns-hosts.sh --dns-target NAS_IP --npm-email NPM_ADMIN_EMAIL --npm-password 'NPM_ADMIN_PASSWORD' --npm-cert-id YOUR_CERT_ID --update-existing --apply
bash scripts/docker-compose-restart.sh homepage sabnzbd
```

What this does:

- validates the new hostname values
- updates NPM proxy host mappings
- keeps Pi-hole DNS in sync when you run `scripts/ops/pihole-dns-setup.sh`
- restarts Homepage and SABnzbd so their host allowlist env vars are refreshed

If you changed only hostnames and not the allowlist values for Homepage or SABnzbd, you can restart just the containers that were actually affected.

### macvlan-related values

If you change any of these:

- `LAN_PARENT`
- `HOST_MACVLAN_IP`
- `PIHOLE_MACVLAN_IP`
- `MACVLAN_IP_RANGE`
- `MACVLAN_SUBNET`
- `MACVLAN_GATEWAY`

Reinstall the bridge service:

```bash
sudo bash /volume2/docker/scripts/docker-macvlan-init.sh --install
```

## 4. Health and safety checks

### Full preflight in one command

```bash
cd /volume2/docker
bash scripts/ops/preflight-full.sh
```

This runs, in order:

- `scripts/compose.validate.sh`
- `scripts/ops/container-health.sh` should be run separately before or after if you need a container-by-container view
- `scripts/ops/vpn-leak-test.sh`
- `scripts/ops/backup-verify.sh`

### VPN leak test

```bash
cd /volume2/docker
bash scripts/ops/vpn-leak-test.sh
```

What it checks:

- qBittorrent is sharing Gluetun's network namespace (`container:gluetun` or Docker's internal `container:<gluetun-id>` form)
- qBittorrent public IP matches Gluetun public IP
- qBittorrent public IP does not match your host public IP

### Backup readiness check

```bash
cd /volume2/docker
bash scripts/ops/backup-verify.sh
```

What it checks:

- required backup paths exist
- backup root is writable
- backup root has free space
- recent backup artifact exists
- key backup-related containers are healthy enough to trust

Recommended use:

- after compose changes
- after image updates
- after env changes
- before calling the stack healthy again

## 5. Uptime Kuma recommendations

Suggested monitors:

| Monitor | Type | Target |
| --- | --- | --- |
| Pi-hole DNS | DNS | `PIHOLE_MACVLAN_IP:53` |
| Gluetun | HTTP | `http://gluetun:8000/v1/vpn/status` |
| Jellyfin | HTTP | `http://jellyfin:8096/health` |
| Immich | HTTP | `http://immich-server:2283/api/server/ping` |
| NPM HTTP | TCP | `npm:80` |
| NPM HTTPS | TCP | `npm:443` |
| Home Assistant | HTTP | `http://NAS_IP:8123` |

## 6. Troubleshooting shortcuts

### Destructive fresh-install reset

Use this only when you want to wipe the Docker app state and start over without deleting your media library, photo library, or backups.

```bash
cd /volume2/docker
sudo bash scripts/ops/fresh-install-reset.sh
```

What it removes:

- containers for your current `COMPOSE_PROJECT_NAME`
- compose networks for that project
- macvlan host bridge/service created by this repo
- app config data under `SSD_VOLUME_ROOT + CONFIG_ROOT`

What it keeps:

- media files under `HHD_VOLUME_ROOT + MEDIA_ROOT`
- photos under `HHD_VOLUME_ROOT + PHOTOS_ROOT`
- backups under `HHD_VOLUME_ROOT + BACKUP_ROOT`
- repo files, `.env`, and `.secrets.env`

Important:

- the script asks you to type `RESET` before it deletes anything
- run it as root because it removes Docker resources and NAS-side config folders

### Pi-hole unreachable

```bash
ip addr show macvlan-host
ip route show dev macvlan-host
sudo systemctl restart docker-macvlan-init
cat /volume2/docker/macvlan-status.log
```

### VPN not connecting

```bash
docker logs gluetun
```

Check:

- `VPN_SERVICE_PROVIDER`
- `VPN_TYPE`
- `/volume2/docker/config/media/gluetun/wg0.conf` exists and has valid TorGuard WireGuard content
- `wg0.conf` matches your intended TorGuard endpoint/profile

### A container keeps restarting

```bash
docker logs <container-name>
docker logs deunhealth
bash /volume2/docker/scripts/ops/container-health.sh
```

Safe redo order:

1. inspect logs
2. validate config with `bash /volume2/docker/scripts/compose.validate.sh`
3. restart only that container with `bash /volume2/docker/scripts/docker-compose-restart.sh <container-name>`
4. if still broken, remove and recreate only that container
