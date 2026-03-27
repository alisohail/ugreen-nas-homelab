# Update Strategy

Return to [README](../README.md).

This repo now supports controlled image updates without breaking first-time installs.

## Table of Contents

1. [The problem with `latest`](#the-problem-with-latest)
2. [How this repo handles it now](#how-this-repo-handles-it-now)
3. [Recommended workflow](#recommended-workflow)
4. [Suggested update order](#suggested-update-order)
5. [What not to do](#what-not-to-do)
6. [Watchtower guidance](#watchtower-guidance)
7. [Minimum safe update checklist](#minimum-safe-update-checklist)

## The problem with `latest`

Using floating tags is easy at the start, but it increases surprise-break risk:

- upstream images can change behavior at any time
- multiple services may update at once
- when something breaks, rollback is harder

## How this repo handles it now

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

## Recommended workflow

### 1. First install

Use the repo as-is and get the stack healthy.

Do these checks:

```bash
bash scripts/compose.validate.sh
bash scripts/ops/vpn-leak-test.sh
bash scripts/ops/backup-verify.sh
```

### 2. Freeze your known-good versions

Once the stack is working well, export the currently running tags:

```bash
cd /volume2/docker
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
bash scripts/docker-compose-restart.sh
```

Now your stack is pinned to the versions you already tested.

### 3. Update on purpose, not by accident

When you want to update:

1. change only one or a small group of image tag variables in `.env`
2. validate the compose config
3. restart only the affected stack
4. run health and leak checks again

Example:

```bash
nano /volume2/docker/.env
bash scripts/compose.validate.sh
bash scripts/docker-compose-restart.sh
bash scripts/ops/vpn-leak-test.sh
bash scripts/ops/backup-verify.sh
```

## Suggested update order

Use this order so the blast radius stays small:

1. Utility apps
2. Homepage, Portainer, and non-critical core services
3. Pi-hole and NPM
4. Jellyfin and Immich
5. ARR apps and downloaders
6. Gluetun last, and test VPN egress immediately after

## What not to do

Avoid these patterns:

- updating every service at once
- pulling everything and hoping for the best
- changing Gluetun and qBittorrent together without rerunning the leak test
- relying only on Watchtower for critical service upgrades

## Watchtower guidance

Watchtower is useful, but for a stack like this it should not be your main change-control mechanism for critical apps.

Best practice:

- use Watchtower only for low-risk apps, or disable labels on critical services
- keep ARR, Gluetun, Pi-hole, NPM, and Home Assistant on manual updates
- treat VPN and DNS changes like infrastructure changes, not casual app updates

## Minimum safe update checklist

Before update:

- backup is healthy
- compose validation passes
- you know which services are changing

After update:

- containers are healthy
- qBittorrent still passes VPN leak check
- core UIs load
- Tailscale still connects
- Pi-hole still resolves DNS
