# UGREEN NAS Homelab

![Status](https://img.shields.io/badge/Status-Ready-green)
![Tested On](https://img.shields.io/badge/Tested%20On-UGREEN%20DXP4800%20Plus-orange)

## Disclaimer

⚠️ This project is provided as-is for educational and homelab use.

- You are responsible for reviewing all configuration values before deployment.
- You are responsible for your network exposure, DNS, reverse proxy, and remote access settings.
- Always test in your own environment before relying on this in production.
- Always keep backups of config, secrets, and data before updates or major changes.
- Never commit real secrets (`.secrets.env`, API keys, auth tokens, VPN keys) to git.

Use at your own risk.


## Project Description

A Docker Compose homelab stack for UGREEN NAS focused on:

- Pi-hole on macvlan for LAN DNS
- Nginx Proxy Manager for HTTPS and reverse proxying
- Gluetun sidecar VPN for ARR and downloader traffic

💡 Beginner-friendly docs are available for setup, operations, troubleshooting, backup, and updates.

## Command Mode Legend

- 🔎 Preview (view-only): safe to run, no files/services are changed
- ✅ Apply (writes changes): updates files, settings, or service configuration

Use Preview first when available, then run Apply only after confirming output looks correct.


---

## Table of Contents

1. [Quick Start](#1-quick-start)
2. [Network Diagram](#2-network-diagram)
3. [Container Overview](#3-container-overview)
4. [Documentation Shortcuts](#4-documentation-shortcuts)
5. [Stack Overview](#5-stack-overview)
6. [Included Helper Scripts](#6-included-helper-scripts)
7. [Docker Image Safety](#7-docker-image-safety)
8. [Star History](#8-star-history)


---

## 1. Quick Start

🧭 **If you are starting from zero, follow this path:**

1. **[docs/SETUP.md](docs/SETUP.md)** - Complete Step 1 to Step 10 setup guide  
   Includes beginner tips and networking lookup help

2. **[docs/APP-CONFIG.md](docs/APP-CONFIG.md)** - Configure each app  
   App-by-app walkthrough with common lookup tips

3. **[docs/OPERATIONS.md](docs/OPERATIONS.md)** - Run safety checks  
	Daily operations, restarts, and validation

4. **[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)** - Diagnose and fix failures  
	Focused runbook for container errors, connectivity issues, and recovery

5. **[docs/UPDATE-STRATEGY.md](docs/UPDATE-STRATEGY.md)** - Manage updates and stack changes  
	Image pinning, per-container updates, and extension workflows



---

## 2. Network Diagram

![UGREEN NAS Homelab User-Friendly Network Flow](docs/network-flow-infographic.svg)

🧩 Technical Mermaid version:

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
		seerr[Seerr]
		bazarr[Bazarr]
		immich[Immich Server]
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
		byparr[Byparr]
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
	byparr -->|network_mode: service:gluetun| gluetun

	npm --> jellyfin
	npm --> seerr
	npm --> bazarr
	npm --> immich
	npm --> portainer
	npm --> duplicati
	npm --> kuma
	npm --> gluetun

	immich --> immichDb
	immich --> immichRedis
	immich --> immichMl
```


---

## 3. Container Overview

🗃️ All containers grouped by stack category:

![UGREEN NAS Container Overview](docs/container-overview.svg)

---

## 4. Documentation Shortcuts


📚 Jump to the guide you need:

| Document | Purpose |
| --- | --- |
| [SETUP.md](docs/SETUP.md) | Full Step 1-10 beginner guide with networking lookup help |
| [APP-CONFIG.md](docs/APP-CONFIG.md) | App-by-app configuration with value/key lookup tips |
| [OPERATIONS.md](docs/OPERATIONS.md) | Daily operations, restarts, and validation |
| [TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Failure diagnosis and recovery runbook |
| [BACKUP.md](docs/BACKUP.md) | Backup, restore, and recovery workflow |
| [UPDATE-STRATEGY.md](docs/UPDATE-STRATEGY.md) | Image pinning, update workflows, and stack extension methods |


---

## 5. Stack Overview

🗂️ Compose files are grouped by function:

| Stack | Purpose | Services |
| --- | --- | --- |
| `compose/core.yml` | Core infrastructure | Pi-hole, NPM, Tailscale, Portainer, Deunhealth |
| `compose/media.yml` | Media management | Gluetun, qBittorrent, qBitrr, SABnzbd, Sonarr, Radarr, Prowlarr, Bazarr, Jellyfin, Seerr |
| `compose/photo.yml` | Photo library | Immich, Postgres, Redis, Machine Learning |
| `compose/utility.yml` | Monitoring & backup | Home Assistant, Duplicati, Uptime Kuma, Diun |


---

## 6. Helper Scripts

▶️ **Common Tasks:**

| Script | Purpose |
| --- | --- |
| `compose.validate.sh` | Validate all compose files |
| `docker-compose-up.sh` | First-run deploy and startup |
| `docker-compose-restart.sh` | Restart containers safely |
| `env-network-autofill.sh` | Auto-fill network `.env` with conflict checks |
| `docker-macvlan-init.sh` | Install macvlan host bridge |
| `docker-macvlan-uninstall.sh` | Remove macvlan host bridge |

🛠️ **Operational Tasks:**

| Script | Purpose |
| --- | --- |
| `ops/vpn-leak-test.sh` | Verify qBittorrent uses Gluetun VPN |
| `ops/backup-verify.sh` | Check backup health and paths |
| `ops/container-health.sh` | Show container state and health |
| `ops/add-all-proxy-dns-hosts.sh` | Bulk-create NPM proxy hosts (includes qBitrr) |
| `ops/pihole-dns-setup.sh` | Bulk-add Pi-hole DNS records (includes qBitrr) |
| `ops/fix-homeassistant-proxy.sh` | Configure HA trusted proxy settings |
| `ops/fresh-install-reset.sh` | Destructive reset (keeps media/photos) |
| `ops/safe-recreate-container.sh` | Recreate containers safely (auto-pauses deunhealth to avoid restart races) |
| `ops/fix-sabnzbd-hostname.sh` | Fix SABnzbd hostname verification by setting host whitelist and local subnet ranges |
| `ops/print-image-lock-env.sh` | Print image tag freeze variables |
| `ops/preflight-full.sh` | Run all validation checks |
| `ops/host-compat-check.sh` | Verify UGOS compatibility |
| `ops/tailscale-setup.sh` | Configure Tailscale subnet routes |
| `ops/uptime-kuma-add-all-monitors.sh` | Bulk-create Uptime Kuma monitors from `.env` hostnames |
| `ops/env-sync-missing-keys.sh` | Sync missing keys from `.env.example` and `.secrets.env.example` into your local env files (dry-run by default, use `--apply` to write) |
| `ops/fix-config-permissions.sh` | Normalize bind-mount ownership/modes using `.env` UID/GID values |
| `ops/update-one-container.sh` | Update one container to a chosen version, validate, safely recreate, check health/logs, and append update history to `update.log` |


---

## 7. Docker Image Safety

🔒 **Controlled image pinning** - After a successful deployment, freeze your running image versions:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/print-image-lock-env.sh
```

Paste the output into `.env` to prevent unintended upgrades.

📖 **Full workflow:** See [UPDATE-STRATEGY.md](docs/UPDATE-STRATEGY.md) for both updates and extension changes

---

## 8. Star History

<a href="https://star-history.com/#alisohail/ugreen-nas-homelab&Date">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=alisohail/ugreen-nas-homelab&type=Date&theme=dark" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=alisohail/ugreen-nas-homelab&type=Date" />
   <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=alisohail/ugreen-nas-homelab&type=Date" />
 </picture>
</a>
