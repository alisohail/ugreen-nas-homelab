# Operations Guide

Return to [README](../README.md).

Use this guide after the initial setup is done.


---

## Table of Contents

1. [1. For Non-Technical Users](#1-for-non-technical-users)
2. [2. Daily commands](#2-daily-commands)
3. [3. After changing config](#3-after-changing-config)
4. [4. Health and safety checks](#4-health-and-safety-checks)
5. [5. Uptime Kuma recommendations](#5-uptime-kuma-recommendations)
6. [6. Troubleshooting Guide](#6-troubleshooting-guide)


---

## 1. For Non-Technical Users

🧭 Use this simple schedule:

- Before changing settings: run `bash scripts/compose.validate.sh`
- After changing settings: run `bash scripts/docker-compose-restart.sh`
- After first deploy or after a failure: run `bash scripts/ops/container-health.sh`
- Weekly health check: run `bash scripts/ops/preflight-full.sh`

✅ How to read pass/fail quickly:

- Good: command exits cleanly and prints success text
- Needs attention: command prints `ERROR`, `FAIL`, or containers show restart loops in `docker ps`


---

## 2. Daily commands

### Validate before changes

▶️ Run this before any edits.

```bash
cd /volume1/docker/docker-compose
bash scripts/compose.validate.sh
```

### Reduce git permission noise

💡 If your NAS keeps showing permission-only changes in `git status`, run this once inside the repo:

```bash
cd /volume1/docker/docker-compose
git config core.fileMode false
```

### Verify host compatibility (UGOS prerequisites)

✅ Confirms required host features are available.

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/host-compat-check.sh
```

### First-run or redeploy

▶️ Use this for initial bring-up or full redeploy.

```bash
cd /volume1/docker/docker-compose
sudo bash scripts/docker-compose-up.sh
```

### Restart one or more containers

▶️ Targeted restart for selected services.

```bash
cd /volume1/docker/docker-compose
bash scripts/docker-compose-restart.sh sonarr radarr prowlarr
```

### Normalize bind-mount permissions (non-root app model)

⚙️ Use this when apps report `Permission denied` under `/config`, `/data`, or other bind mounts.

```bash
cd /volume1/docker/docker-compose
sudo bash scripts/ops/fix-config-permissions.sh
```

💡 What it does:

- ensures all stack bind-mount directories exist
- assigns ownership to your configured `PUID:PGID` for app config/data paths
- keeps Immich Postgres data owned by `999:999` by default (override with `.env` if needed)
- normalizes directory/file modes to avoid startup write failures

### Restart an entire stack

▶️ Full stack restart.

```bash
cd /volume1/docker/docker-compose
bash scripts/docker-compose-restart.sh
```

### Check healthy vs unhealthy quickly

✅ Fast health snapshot for all services.

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/container-health.sh
```

### Re-run only one failed container

▶️ Retry just the failed service.

```bash
cd /volume1/docker/docker-compose
bash scripts/docker-compose-restart.sh <container-name>
```

### Update one container to a new version

🛠️ Use this helper when Diun reports an update and you want to upgrade only one container:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/update-one-container.sh <container-name> <new-version>
```

Example:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/update-one-container.sh diun 4.31.0
```

💡 What this script does automatically:

- updates the matching image key in `.env`
- runs `scripts/compose.validate.sh`
- runs `scripts/ops/safe-recreate-container.sh <container-name>`
- prints container health and recent logs
- appends an audit record to `update.log` with container, key, from-version, to-version, and status

⚠️ If that is not enough, safely recreate just that container:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/safe-recreate-container.sh <container-name>
```

💡 What this script now does automatically:

- waits until the old container is fully removed
- temporarily pauses `deunhealth`
- recreates the target container
- resumes `deunhealth` after completion

💡 Why this matters:

- prevents common restart races where edge services (like `npm`) can fail with `Address already in use` during rapid remove/recreate cycles

🔧 Optional flag:

```bash
bash scripts/ops/safe-recreate-container.sh --no-pause-automation <container-name>
```

### Safely stop a container before redoing config

▶️ Stop and inspect before applying new changes.

```bash
cd /volume1/docker/docker-compose
docker stop <container-name>
docker logs --tail 100 <container-name>
```

💡 Use this when you want to inspect the last failure before restarting or recreating it.

### Watch logs

✅ Live logs for troubleshooting.

```bash
docker logs -f gluetun
docker logs -f qbittorrent
docker logs -f pihole
docker logs -f diun
```

### Check running state

✅ Current container status table.

```bash
docker ps --format "table {{.Names}}\t{{.Status}}"
```

### Check compose project identity

The scripts use `COMPOSE_PROJECT_NAME` from `.env` (default `homelab`).

```bash
grep '^COMPOSE_PROJECT_NAME=' /volume1/docker/docker-compose/.env
docker compose ls
docker ps --filter "label=com.docker.compose.project=homelab"
```

💡 If you changed `COMPOSE_PROJECT_NAME` to something else, replace `homelab` in the last command.


---

## 3. After changing config

### `.env` or `.secrets.env`

▶️ Edit values, validate, then restart.

```bash
nano /volume1/docker/docker-compose/.env
nano /volume1/docker/docker-compose/.secrets.env
bash scripts/compose.validate.sh
bash scripts/docker-compose-restart.sh
```

### Sync new env keys after pulling repo updates

🛠️ If the repo adds new variables to `.env.example` or `.secrets.env.example`, you can safely add only missing keys into your local files:

🔎 Preview (view-only, no file changes):

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/env-sync-missing-keys.sh
```

✅ Apply (writes missing keys into local env files):

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/env-sync-missing-keys.sh --apply
```

💡 What this script does:

- keeps your existing `.env` and `.secrets.env` values unchanged
- adds only missing keys from the example files
- inserts keys into matching sections when possible
- creates a backup before writing unless you pass `--no-backup`

🔧 Optional flags:

- `--env-only` syncs only `.env`
- `--secrets-only` syncs only `.secrets.env`

▶️ If you changed only Diun notification values, a targeted restart is enough:

```bash
cd /volume1/docker/docker-compose
bash scripts/docker-compose-restart.sh diun
```

### Hostname or domain changes

If you change any of these:

- `DOMAIN_NAME`
- any `SUBDOMAIN_*` value
- `SABNZBD_HOST_WHITELIST`

🧭 Do this in order:

🔎 Preview (view-only, no NPM changes):

```bash
cd /volume1/docker/docker-compose
bash scripts/compose.validate.sh
bash scripts/ops/add-all-proxy-dns-hosts.sh --dns-target NAS_IP --npm-email NPM_ADMIN_EMAIL --npm-password 'NPM_ADMIN_PASSWORD' --npm-cert-id YOUR_CERT_ID --update-existing
```

✅ Apply (writes/updates NPM proxy hosts):

```bash
cd /volume1/docker/docker-compose
bash scripts/compose.validate.sh
bash scripts/ops/add-all-proxy-dns-hosts.sh --dns-target NAS_IP --npm-email NPM_ADMIN_EMAIL --npm-password 'NPM_ADMIN_PASSWORD' --npm-cert-id YOUR_CERT_ID --update-existing --apply
bash scripts/docker-compose-restart.sh sabnzbd
```

💡 What this does:

- validates the new hostname values
- updates NPM proxy host mappings
- keeps Pi-hole DNS in sync when you run `scripts/ops/pihole-dns-setup.sh`
- restarts SABnzbd so its host allowlist env vars are refreshed

If you changed only hostnames and not the allowlist values for SABnzbd, you can restart just the containers that were actually affected.

### macvlan-related values

If you change any of these:

- `LAN_PARENT`
- `HOST_MACVLAN_IP`
- `PIHOLE_MACVLAN_IP`
- `MACVLAN_IP_RANGE`
- `MACVLAN_SUBNET`
- `MACVLAN_GATEWAY`

▶️ Reinstall the bridge service:

```bash
sudo bash /volume1/docker/docker-compose/scripts/docker-macvlan-init.sh --install
```


---

## 4. Health and safety checks

### Full preflight in one command

▶️ One command for end-to-end validation checks.

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/preflight-full.sh
```

✅ This runs, in order:

- `scripts/compose.validate.sh`
- `scripts/ops/container-health.sh` should be run separately before or after if you need a container-by-container view
- `scripts/ops/vpn-leak-test.sh`
- `scripts/ops/backup-verify.sh`

### VPN leak test

▶️ Confirms downloader traffic stays behind VPN.

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/vpn-leak-test.sh
```

✅ What it checks:

- qBittorrent is sharing Gluetun's network namespace (`container:gluetun` or Docker's internal `container:<gluetun-id>` form)
- qBittorrent public IP matches Gluetun public IP
- qBittorrent public IP does not match your host public IP

### Backup readiness check

▶️ Verifies backup paths, space, and health prerequisites.

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/backup-verify.sh
```

✅ What it checks:

- required backup paths exist
- backup root is writable
- backup root has free space
- recent backup artifact exists
- key backup-related containers are healthy enough to trust

💡 Recommended use:

- after compose changes
- after image updates
- after env changes
- before calling the stack healthy again


---

## 5. Uptime Kuma recommendations

💡 Suggested monitors:

| Monitor | Type | Target |
| --- | --- | --- |
| Pi-hole DNS | DNS | `PIHOLE_MACVLAN_IP:53` |
| Gluetun | HTTP | `http://gluetun:8000/v1/vpn/status` |
| Jellyfin | HTTP | `http://jellyfin:8096/health` |
| Immich | HTTP | `http://immich-server:2283/api/server/ping` |
| NPM HTTP | TCP | `npm:80` |
| NPM HTTPS | TCP | `npm:443` |
| Home Assistant | HTTP | `http://NAS_IP:8123` |


---

## 6. Troubleshooting Guide

🛠️ Troubleshooting has moved to a dedicated guide:

- [TROUBLESHOOTING.md](TROUBLESHOOTING.md)

This keeps this page focused on repeatable operations and health checks.
