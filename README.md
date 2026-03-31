# UGREEN NAS Homelab

![Status](https://img.shields.io/badge/status-hardening_in_progress-blue)
![Platform](https://img.shields.io/badge/platform-UGREEN%20UGOS-orange)
![Docker](https://img.shields.io/badge/runtime-Docker%20Compose-2496ED)

A Docker Compose homelab stack for UGREEN NAS focused on:

- Pi-hole on macvlan for LAN DNS
- Nginx Proxy Manager for HTTPS and reverse proxying
- Gluetun sidecar VPN for ARR and downloader traffic
- Jellyfin, Immich, Home Assistant, and utility apps
- Healthchecks, deunhealth, backup checks, and VPN leak checks

## Table of Contents

1. [1. Quick Start](#1-quick-start)
2. [2. Network Diagram](#2-network-diagram)
3. [3. Documentation Map](#3-documentation-map)
4. [4. Stack Overview](#4-stack-overview)
5. [5. Included Helper Scripts](#5-included-helper-scripts)
6. [6. Why The Docs Are Split](#6-why-the-docs-are-split)
7. [7. Update Safety](#7-update-safety)
8. [8. Important Safety Checks](#8-important-safety-checks)

## 1. Quick Start

If you are starting from zero:

1. Read [docs/SETUP.md](docs/SETUP.md) (includes beginner tips and where to find networking values)
2. Then configure apps with [docs/APP-CONFIG.md](docs/APP-CONFIG.md)
3. Then run the safety checks in [docs/OPERATIONS.md](docs/OPERATIONS.md)
4. Then review update control in [docs/UPDATE-STRATEGY.md](docs/UPDATE-STRATEGY.md)

If the stack is already running and you only want the important checks:

```bash
cd /volume2/docker
bash scripts/ops/preflight-full.sh
```

If you changed hostnames or domain settings (`DOMAIN_NAME`, `SUBDOMAIN_*`, `HOMEPAGE_ALLOWED_HOSTS`, `SABNZBD_HOST_WHITELIST`), run this quick checklist:

```bash
cd /volume2/docker
bash scripts/compose.validate.sh
bash scripts/ops/pihole-dns-setup.sh --nas-ip NAS_IP --pihole-password 'PIHOLE_PASSWORD' --apply
bash scripts/ops/add-all-proxy-dns-hosts.sh --dns-target NAS_IP --npm-email NPM_ADMIN_EMAIL --npm-password 'NPM_ADMIN_PASSWORD' --npm-cert-id YOUR_CERT_ID --update-existing --apply
bash scripts/docker-compose-restart.sh homepage sabnzbd
```

This validates env values, syncs Pi-hole DNS + NPM proxy mappings, and refreshes allowlist-driven services.

One-time script permissions on the NAS:

```bash
cd /volume2/docker
chmod +x ./scripts/*.sh ./scripts/ops/*.sh
chmod 600 ./.secrets.env
```

## 2. Network Diagram

![UGREEN NAS Homelab User-Friendly Network Flow](docs/network-flow-infographic.svg)

Technical Mermaid version:

```mermaid
flowchart LR
	lan((LAN Clients))
	remote((Remote Client))
	tailnet((Tailscale Network))
	nasHost[UGREEN NAS Host]
	tailscale["Tailscale (host network)"]

	subgraph ProxyNet[proxy network]
		npm[Nginx Proxy Manager]
		piholeProxy[Pi-hole]
		jellyfin[Jellyfin]
		seerr[Overseerr]
		bazarr[Bazarr]
		immich[Immich Server]
		homepage[Homepage]
		portainer[Portainer]
		duplicati[Duplicati]
		kuma[Uptime Kuma]
		gluetun[Gluetun]
	end

	subgraph InternalNet[internal network]
		immichDb[Immich Postgres]
		immichRedis[Immich Redis]
		immichMl[Immich ML]
	end

	subgraph VpnNet[vpn network]
		qbt[qBittorrent]
		sab[SABnzbd]
		sonarr[Sonarr]
		radarr[Radarr]
		prowlarr[Prowlarr]
		flaresolverr[Flaresolverr]
	end

	subgraph MacvlanNet[macvlan network]
		piholeLan[Pi-hole LAN IP]
	end

	lan -->|DNS :53| piholeLan
	piholeLan --- piholeProxy

	lan -->|HTTPS/HTTP| npm
	remote -->|Tailnet access| tailnet
	tailnet --> tailscale
	tailscale --> nasHost
	nasHost --> npm

	qbt -->|network_mode: service:gluetun| gluetun
	sab -->|network_mode: service:gluetun| gluetun
	sonarr -->|network_mode: service:gluetun| gluetun
	radarr -->|network_mode: service:gluetun| gluetun
	prowlarr -->|network_mode: service:gluetun| gluetun
	flaresolverr -->|network_mode: service:gluetun| gluetun

	npm --> jellyfin
	npm --> seerr
	npm --> bazarr
	npm --> immich
	npm --> homepage
	npm --> portainer
	npm --> duplicati
	npm --> kuma
	npm --> gluetun

	immich --> immichDb
	immich --> immichRedis
	immich --> immichMl
```

## 3. Documentation Map

| Document | Purpose |
| --- | --- |
| [docs/SETUP.md](docs/SETUP.md) | 1 - Full Step 1 to Step 11 beginner setup guide with networking lookup help |
| [docs/APP-CONFIG.md](docs/APP-CONFIG.md) | 2 - App-by-app configuration walkthrough with common value/key lookup tips |
| [docs/OPERATIONS.md](docs/OPERATIONS.md) | 3 - Daily operations, restarts, validation, troubleshooting, and plain-English check guidance |
| [docs/BACKUP.md](docs/BACKUP.md) | 4 - Backup, restore, and recovery workflow |
| [docs/UPDATE-STRATEGY.md](docs/UPDATE-STRATEGY.md) | 5 - Image pinning and controlled update policy |
| [docs/EXTENDING.md](docs/EXTENDING.md) | 6 - Checklist for adding future services and stack files safely |

## 4. Stack Overview

| Stack file | Purpose | Main services |
| --- | --- | --- |
| `compose/core.yml` | Core services | Pi-hole, NPM, Tailscale, Portainer, Watchtower, Homepage, Deunhealth |
| `compose/media.yml` | Media stack | Gluetun, qBittorrent, SABnzbd, Sonarr, Radarr, Prowlarr, Bazarr, Jellyfin, Overseerr, Recyclarr |
| `compose/photo.yml` | Photo stack | Immich server, machine learning, Postgres, Redis |
| `compose/utility.yml` | Utility stack | Home Assistant, Duplicati, Uptime Kuma |

## 5. Included Helper Scripts

| File | Purpose |
| --- | --- |
| `scripts/compose.validate.sh` | Validate all compose combinations |
| `scripts/docker-compose-up.sh` | First-run deploy and stack startup |
| `scripts/docker-compose-restart.sh` | Restart one container or a full stack safely |
| `scripts/env-network-autofill.sh` | Auto-detect and fill network-related `.env` values with IP/subnet conflict checks |
| `scripts/docker-macvlan-init.sh` | Install or run the macvlan host bridge helper |
| `scripts/docker-macvlan-uninstall.sh` | Remove the macvlan host bridge helper |
| `scripts/ops/vpn-leak-test.sh` | Confirm qBittorrent is using Gluetun and not your host IP |
| `scripts/ops/backup-verify.sh` | Check backup paths, writability, recent artifacts, and health |
| `scripts/ops/container-health.sh` | Show running, exited, healthy, unhealthy, or missing container state for this compose project |
| `scripts/ops/add-all-proxy-dns-hosts.sh` | Create or update NPM proxy hosts for all stack services (authenticates once, Pi-hole DNS not touched) |
| `scripts/ops/pihole-dns-setup.sh` | Add Pi-hole DNS A and CNAME records for all stack services via Pi-hole v6 API |
| `scripts/ops/fix-homeassistant-proxy.sh` | Configure Home Assistant trusted proxy settings for NPM reverse proxy (and optionally restart HA) |
| `scripts/ops/fresh-install-reset.sh` | Destructive fresh-install reset: remove containers, networks, macvlan host setup, and app configs while keeping media, photos, and backups |
| `scripts/ops/safe-recreate-container.sh` | Remove and recreate one or more named containers using the full compose file set |
| `scripts/ops/print-image-lock-env.sh` | Print env vars that freeze the currently running image tags |
| `scripts/ops/preflight-full.sh` | Run compose validation, VPN leak test, and backup verification in one command |
| `scripts/ops/host-compat-check.sh` | Verify host command/capability compatibility for UGOS before deployment |
| `scripts/ops/tailscale-setup.sh` | Build/apply Tailscale subnet route command from `.env` and print DNS next steps |

## 6. Why The Docs Are Split

Yes, splitting the old giant README is the right move here.

A short README is better when:

- the project has multiple user journeys
- setup, app configuration, operations, backup, and upgrade policy are all different topics
- you want to change one section without risking accidental breakage elsewhere

The README should be the front door.
The `docs/` folder should hold the detailed manuals.

If you add future services, use [docs/EXTENDING.md](docs/EXTENDING.md) so you do not miss script, backup, or image-lock updates.

## 7. Update Safety

This repo now supports controlled image pinning.

Compose files accept env-controlled image tag overrides with sane fallbacks. Critical media apps are now documented for manual updates rather than broad Watchtower automation. After you have a known-good deployment, run:

```bash
cd /volume2/docker
bash scripts/ops/print-image-lock-env.sh
```

Then paste the output into `.env` to freeze your running versions before future upgrades.

Full workflow:

- [docs/UPDATE-STRATEGY.md](docs/UPDATE-STRATEGY.md)

## 8. Important Safety Checks

### Validate config

```bash
cd /volume2/docker
bash scripts/compose.validate.sh
```

### Run the full safety preflight

```bash
cd /volume2/docker
bash scripts/ops/preflight-full.sh
```

### Verify VPN kill switch

```bash
cd /volume2/docker
bash scripts/ops/vpn-leak-test.sh
```

### Verify backup readiness

```bash
cd /volume2/docker
bash scripts/ops/backup-verify.sh
```
