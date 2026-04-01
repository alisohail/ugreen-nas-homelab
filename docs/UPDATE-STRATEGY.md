# Update Strategy

Return to [README](../README.md).

This repo now supports controlled image updates without breaking first-time installs.

## Table of Contents

1. [1. The problem with `latest`](#1-the-problem-with-latest)
2. [2. How this repo handles it now](#2-how-this-repo-handles-it-now)
3. [3. Recommended workflow](#3-recommended-workflow)
4. [4. Suggested update order](#4-suggested-update-order)
5. [5. What not to do](#5-what-not-to-do)
6. [6. Watchtower guidance](#6-watchtower-guidance)
7. [7. Minimum safe update checklist](#7-minimum-safe-update-checklist)

## 1. The problem with `latest`

Using floating tags is easy at the start, but it increases surprise-break risk:

- upstream images can change behavior at any time
- multiple services may update at once
- when something breaks, rollback is harder

## 2. How this repo handles it now

All compose image references now support env-controlled tag overrides.

Examples:

- `PIHOLE_IMAGE_TAG`
- `GLUETUN_IMAGE_TAG`
- `QBITTORRENT_IMAGE_TAG`
- `SONARR_IMAGE_TAG`
- `RADARR_IMAGE_TAG`
- `JELLYFIN_IMAGE_TAG`
- `HOMEASSISTANT_IMAGE_TAG`

If these variables are unset, the compose files fall back to the current default tag behavior.

## 3. Recommended workflow

### 1. First install

Use the repo as-is and get the stack healthy.

Do these checks:

```bash
bash scripts/compose.validate.sh
bash scripts/ops/container-health.sh
bash scripts/ops/preflight-full.sh
bash scripts/ops/backup-verify.sh
```

### 2. Freeze your known-good versions

Once the stack is working well, export the currently running tags:

```bash
cd /volume2/docker/docker-compose
bash scripts/ops/print-image-lock-env.sh
```

That script prints env assignments you can paste into `.env`.

Example:

```env
PIHOLE_IMAGE_TAG=2025.02.0
GLUETUN_IMAGE_TAG=v3.40.0
QBITTORRENT_IMAGE_TAG=5.0.4
SONARR_IMAGE_TAG=4.0.14
RADARR_IMAGE_TAG=5.20.2
```

After pasting them into `.env`, run:

```bash
bash scripts/compose.validate.sh
bash scripts/ops/container-health.sh
bash scripts/docker-compose-restart.sh
```

Now your stack is pinned to the versions you already tested.

### 3. Update on purpose, not by accident

When you want to update:

1. change only one or a small group of image tag variables in `.env`
2. validate the compose config
3. check current container health before restart
4. restart only the affected stack or container
5. run health and leak checks again

If you change hostname-routing values in `.env` instead of image tags, treat that as infrastructure work too. This includes:

- `DOMAIN_NAME`
- any `SUBDOMAIN_*` variable
- `HOMEPAGE_ALLOWED_HOSTS`
- `SABNZBD_HOST_WHITELIST`

After those changes, re-run your Pi-hole/NPM host automation (or update records manually), then recreate affected services if their allowlist env changed.

Affected stack mapping for `bash scripts/docker-compose-restart.sh`:

| If you changed | Restart choice |
| --- | --- |
| ARR, downloaders, Jellyfin, or Gluetun (`SONARR_IMAGE_TAG`, `RADARR_IMAGE_TAG`, `QBITTORRENT_IMAGE_TAG`, `SABNZBD_IMAGE_TAG`, `PROWLARR_IMAGE_TAG`, `BAZARR_IMAGE_TAG`, `RECYCLARR_IMAGE_TAG`, `JELLYFIN_IMAGE_TAG`, `GLUETUN_IMAGE_TAG`) | `1) ARR Stack (core + media)` |
| Immich services (`IMMICH_VERSION`, `IMMICH_POSTGRES_IMAGE_TAG`, `IMMICH_REDIS_IMAGE_TAG`) | `2) Photos (core + photo)` |
| Utility apps (`HOMEASSISTANT_IMAGE_TAG`, `DUPLICATI_IMAGE_TAG`, `UPTIME_KUMA_IMAGE_TAG`) | `3) Utility (core + utility)` |
| Shared core services (`PIHOLE_IMAGE_TAG`, `NPM_IMAGE_TAG`, `TAILSCALE_IMAGE_TAG`, `PORTAINER_IMAGE_TAG`, `DEUNHEALTH_IMAGE_TAG`, `WATCHTOWER_IMAGE_TAG`, `HOMEPAGE_IMAGE_TAG`) or mixed changes across stacks | `4) All` |

You can also restart specific containers directly, for example:

```bash
bash scripts/docker-compose-restart.sh sonarr radarr
```

Service name reference (use these exact names with `scripts/docker-compose-restart.sh <name...>`):

| Stack | Service name |
| --- | --- |
| Core | `pihole` |
| Core | `npm` |
| Core | `tailscale` |
| Core | `portainer` |
| Core | `deunhealth` |
| Core | `watchtower` |
| Core | `homepage` |
| Media | `gluetun` |
| Media | `qbittorrent` |
| Media | `sabnzbd` |
| Media | `prowlarr` |
| Media | `flaresolverr` |
| Media | `sonarr` |
| Media | `radarr` |
| Media | `jellyfin` |
| Media | `seerr` |
| Media | `bazarr` |
| Media | `recyclarr` |
| Photos | `immich-postgres` |
| Photos | `immich-redis` |
| Photos | `immich-server` |
| Photos | `immich-machine-learning` |
| Utility | `homeassistant` |
| Utility | `duplicati` |
| Utility | `uptime-kuma` |

Example:

```bash
nano /volume2/docker/docker-compose/.env
bash scripts/compose.validate.sh
bash scripts/ops/container-health.sh
bash scripts/docker-compose-restart.sh
bash scripts/ops/container-health.sh
bash scripts/ops/preflight-full.sh
bash scripts/ops/backup-verify.sh
```

If one updated container fails, use this safer recovery order:

```bash
docker logs --tail 100 <container-name>
bash scripts/docker-compose-restart.sh <container-name>
bash scripts/ops/container-health.sh <container-name>
```

If it is still broken, remove and recreate only that container after you review logs:

```bash
bash scripts/ops/safe-recreate-container.sh <container-name>
```

## 4. Suggested update order

Use this order so the blast radius stays small:

1. Utility apps
2. Homepage, Portainer, and non-critical core services
3. Pi-hole and NPM
4. Jellyfin and Immich
5. ARR apps and downloaders
6. Gluetun last, and test VPN egress immediately after

## 5. What not to do

Avoid these patterns:

- updating every service at once
- pulling everything and hoping for the best
- changing Gluetun and qBittorrent together without rerunning the leak test
- relying only on Watchtower for critical service upgrades

## 6. Watchtower guidance

Watchtower is useful, but for a stack like this it should not be your main change-control mechanism for critical apps.

Best practice:

- use Watchtower only for low-risk apps, or disable labels on critical services
- keep ARR, Gluetun, Pi-hole, NPM, and Home Assistant on manual updates
- treat VPN and DNS changes like infrastructure changes, not casual app updates

## 7. Minimum safe update checklist

Before update:

- backup is healthy
- compose validation passes
- you know which services are changing
- if hostname/domain values changed, Pi-hole and NPM changes are planned too

After update:

- containers are healthy
- `bash scripts/ops/container-health.sh` shows expected running/healthy state
- qBittorrent still passes VPN leak check
- core UIs load
- Tailscale still connects
- Pi-hole still resolves DNS

If the update touched NPM, Pi-hole, or Tailscale, also re-check:

- Cloudflare-issued certificate still exists in NPM
- Pi-hole still resolves your service domains to the intended NAS IP
- Tailscale split DNS still works for your domain

If the change touched `DOMAIN_NAME`, `SUBDOMAIN_*`, `HOMEPAGE_ALLOWED_HOSTS`, or `SABNZBD_HOST_WHITELIST`, also re-check:

- `bash scripts/ops/add-all-proxy-dns-hosts.sh --update-existing` has been rerun if you use the script-driven path
- Homepage still opens on `<SUBDOMAIN_HOMEPAGE>.<DOMAIN_NAME>`
- SABnzbd still opens on `<SUBDOMAIN_SABNZBD>.<DOMAIN_NAME>`
