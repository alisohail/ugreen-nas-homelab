# App Configuration Guide

Return to [README](../README.md).

Your stack is running. This guide walks through configuring each app so everything connects correctly with your compose layout.

## Table of Contents

1. [Troubleshooting Guide](#1-troubleshooting-guide)
2. [Before You Start (Beginner Notes)](#2-before-you-start-beginner-notes)
3. [Configuration Order](#3-configuration-order)
4. [Path Model Used by This Stack](#4-path-model-used-by-this-stack)
5. [Jellyfin](#5-jellyfin)
6. [qBittorrent](#6-qbittorrent)
7. [SABnzbd (Optional)](#7-sabnzbd-optional)
8. [Sonarr](#8-sonarr)
9. [Radarr](#9-radarr)
10. [Prowlarr](#10-prowlarr)
11. [Overseerr](#11-overseerr)
12. [Bazarr](#12-bazarr)
13. [Immich](#13-immich)
14. [Pi-hole](#14-pi-hole)
15. [Nginx Proxy Manager](#15-nginx-proxy-manager)
16. [Utility Apps](#16-utility-apps)

## 1. Troubleshooting Guide

If an app setup step fails, do not guess. Go straight to the dedicated troubleshooting guide:

- [TROUBLESHOOTING.md](TROUBLESHOOTING.md)

Use that page for app-specific errors, connectivity failures, restart-loop diagnosis, and reset procedures.

## 2. Before You Start (Beginner Notes)

**Keep this simple rule in mind:**

- When the guide says `NAS_IP`, use your NAS local IP (example `192.168.68.10`).
- Or use the user-friendly domain you set in NPM Proxy Host during setup:
  - Open http://`NAS_IP`:81
  - Navigate to the **Host proxy** page for all service URLs

## 3. Configuration Order

Follow this order to avoid circular setup issues:

1. Jellyfin (media server)
2. qBittorrent (torrent downloads)
3. SABnzbd (optional usenet downloads)
4. Sonarr (TV manager)
5. Radarr (movie manager)
6. Prowlarr (indexers)
7. Overseerr (requests)
8. Bazarr (subtitles)
9. Immich (photos)
10. Utility apps (Homepage, Portainer, Duplicati, Uptime Kuma, Home Assistant)

## 4. Path Model Used by This Stack

**Shared mount root for all downloader and ARR apps:**

```
/data                           ← Shared mount root
├── torrents/                   ← qBittorrent downloads
│   ├── tv/
│   └── movies/
├── usenet/                     ← SABnzbd downloads
│   ├── incomplete/
│   └── complete/
└── media/                      ← Final library
    ├── movies/
    └── tv/
```

✓ **Hardlink-friendly** | ✓ **Matches TRaSH guidance** | ✓ **Efficient storage**

## 5. Jellyfin

**Access:** `http://NAS_IP:JELLYFIN_PORT` (default: `http://NAS_IP:8096`)

1. Complete the first-run wizard and create an admin account
2. Add libraries:
   - **Movies** → `/data/media/movies`
   - **TV Shows** → `/data/media/tv`
3. Dashboard → Libraries → Enable "Scan automatically on changes"
4. Optional: Enable hardware transcoding in settings for remote playback

## 6. qBittorrent

1. Access: via your NPM proxied hostname only (recommended, for example `https://<SUBDOMAIN_QBITTORRENT>.<DOMAIN_NAME>`). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. Get temporary password:

```bash
docker logs qbittorrent 2>&1 | grep -i "temporary password"
```

3. Login with user admin and the temporary password.
4. Change password immediately.
5. Set Tools -> Options -> Downloads -> Default Torrent Management Mode -> Automatic.
6. Create categories and paths:
   - tv -> /data/torrents/tv
   - movies -> /data/torrents/movies
7. Set stalled timeout and queue limits to prevent NAS overload.

After qBittorrent is configured, verify it is still behind the VPN:

```bash
bash scripts/ops/vpn-leak-test.sh
```


## 7. SABnzbd (Optional)

1. Access: via your NPM proxied hostname only (recommended). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. Run setup wizard with your provider credentials.
3. Set absolute folders:
   - Temporary Download Folder -> /data/usenet/incomplete
   - Completed Download Folder -> /data/usenet/complete
4. Copy API key (Config -> General).

Do not use relative paths in SABnzbd folders.


## 8. Sonarr

1. Access: via your NPM proxied hostname only (recommended). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. Create admin user if prompted.
3. Add Root Folder:
   - /data/media/tv
4. Add download clients:
   - qBittorrent: host localhost, port 8085, category tv
   - SABnzbd (optional): host localhost, port 8080, category tv, API key from SABnzbd
5. Enable Completed Download Handling.
6. Enable rename episodes and configure naming profile of your preference.
7. Optional but recommended: enable NFO metadata in Metadata settings.

## 9. Radarr

1. Access: via your NPM proxied hostname only (recommended). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. Create admin user if prompted.
3. Add Root Folder:
   - /data/media/movies
4. Add download clients:
   - qBittorrent: host localhost, port 8085, category movies
   - SABnzbd (optional): host localhost, port 8080, category movies, API key
5. Enable Completed Download Handling.
6. Enable rename movies and configure naming profile.
7. Optional but recommended: enable NFO metadata.

## 10. Prowlarr

1. Access: via your NPM proxied hostname only (recommended). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. Add indexers (torrent and optional usenet).
3. Add FlareSolverr:
   - URL: http://localhost:8191
4. Add apps:
   - Sonarr URL: http://localhost:8989
   - Radarr URL: http://localhost:7878
5. Use each app API key from Sonarr and Radarr (Settings -> General -> Security).
6. Run Sync App Indexers.

## 11. Overseerr

1. Access: via the NPM proxied hostname only (no host port is published — accessible exclusively through NPM).
2. Sign in with Jellyfin.
3. Jellyfin server URL:
   - http://jellyfin:8096
4. Add services:
   - Radarr: host gluetun, port 7878
   - Sonarr: host gluetun, port 8989
5. Pick default quality profiles and root folders in each service mapping.
6. Sync Jellyfin libraries from Overseerr settings.

If requests remain stuck at Requested, verify Jellyfin library sync and Sonarr/Radarr matching metadata.

## 12. Bazarr

1. Access: via the NPM proxied hostname only (no host port is published — accessible exclusively through NPM).
2. Enable authentication.
3. Add Sonarr:
   - URL: http://gluetun:8989
4. Add Radarr:
   - URL: http://gluetun:7878
5. Add subtitle providers and test credentials.
6. Optionally enable subtitle synchronization.

## 13. Immich

1. Access: `http://NAS_IP:IMMICH_SERVER_PORT` (from `.env`, default `http://NAS_IP:2283`).
2. Create admin account.
3. Confirm storage is healthy and machine learning service is connected.
4. This repo already includes the OpenVINO helper used by Immich ML in [compose/helper/hwaccel.ml.yml](../compose/helper/hwaccel.ml.yml). Leave it as-is unless you are intentionally changing hardware backend.
5. Recommended library approach for this stack:
   - Keep phone backups and uploads managed by Immich under its upload path.
   - Optionally mount external readonly photos under /photos for import workflows.

Compose already wires Immich to Postgres and Redis on internal network.

## 14. Pi-hole

1. Access: `http://PIHOLE_MACVLAN_IP/admin` (`PIHOLE_MACVLAN_IP` from `.env`).
2. Login with PIHOLE_PASSWORD from your secrets file.
3. Optionally Set upstream DNS providers.
4. Set router DHCP DNS to Pi-hole IP for whole-LAN ad blocking.

## 15. Nginx Proxy Manager

1. Access: `http://NAS_IP:81` (NPM admin port is fixed to `81` in this stack).
2. Change default admin credentials immediately.

## 16. Utility Apps

---

### Homepage

1. Access through NPM proxy (internal port `3000`)
2. Generate config files from your `.env` values:

   ```bash
   cd /volume2/docker/docker-compose
   bash scripts/ops/generate-homepage-bookmarks.sh \
     --output-dir /volume2/docker/config/homepage \
     --apply
   ```

3. This writes:
   - `bookmarks.yaml`
   - `services.yaml`
   - `widgets.yaml`
   - `settings.yaml`
   - `docker.yaml`
4. In Homepage UI, click the refresh icon (bottom-right) to regenerate static HTML after config changes.
5. Optional: re-run the script any time you change `DOMAIN_NAME`, `SUBDOMAIN_*`, `HOST_MACVLAN_IP`, or `MACVLAN_GATEWAY`.
6. The generated `settings.yaml` now includes a beautified layout (full-width sections, glass-like card blur, and background image).
7. Optional background override in `.env`:

   ```bash
   HOMEPAGE_BACKGROUND_URL=https://images.unsplash.com/photo-1500530855697-b586d89ba3ee?auto=format&fit=crop&w=2560&q=80
   ```

8. Additional recommended Homepage settings are now auto-generated too:
   - privacy: `disableIndexing: true`
   - UX: quicklaunch suggestions and mobile quicklaunch button
   - PWA/basic metadata: `startUrl`, `language`, and `instanceName`
9. Optional style overrides in `.env`:
   - `HOMEPAGE_THEME` (example: `dark`)
   - `HOMEPAGE_COLOR` (example: `slate`)
   - `HOMEPAGE_HEADER_STYLE` (example: `boxedWidgets`)
   - `HOMEPAGE_ICON_STYLE` (example: `theme`)
   - `HOMEPAGE_TARGET` (`_blank`, `_self`, `_top`)
   - `HOMEPAGE_CARD_BLUR` (example: `xl`)
   - `HOMEPAGE_BACKGROUND_OPACITY` (0-100)
   - `HOMEPAGE_DISABLE_INDEXING` (`true`/`false`)
   - `HOMEPAGE_LANGUAGE` (example: `en`)
   - `HOMEPAGE_INSTANCE_NAME` (example: `homelab`)
10. If your `.env` already exists, safely add any new keys from `.env.example` without overwriting values:

   ```bash
   cd /volume2/docker/docker-compose
   bash scripts/ops/env-sync-missing-keys.sh --apply
   ```

### Portainer

1. Access through NPM proxy (internal port `9000`)
2. Create admin user and connect local Docker endpoint

### Duplicati

1. Access through NPM proxy (internal port `8200`)
2. **Default credentials:** `admin` / `changeme` (change immediately after first login)
3. Ensure `.secrets.env` includes `DUPLICATI_SETTINGS_ENCRYPTION_KEY` before first start
4. If showing "Missing encryption key", update the key and recreate:

   ```bash
   bash scripts/ops/safe-recreate-container.sh duplicati
   ```

5. WebSocket is enabled by default for the HTML5 web interface (no additional configuration needed)
6. Create backup job:
   - **Source:** browse the mounted host paths directly, such as `/volume2/docker/config`, `/volume2/docker/docker-compose`, `/volume1/photos`, or `/volume1/docker-media/data/media`
   - **Destination:** use `/backups/...`, `/volume1/...`, `/volume2/...`, or a remote target
7. `/backups` is still the easiest default local destination because it maps to `${HHD_VOLUME_ROOT}${BACKUP_ROOT}` from `.env`
8. If you want a different default local backup folder behind `/backups`, change `BACKUP_ROOT` in `.env` and recreate Duplicati
9. Enable encryption and schedule nightly backups

### Uptime Kuma

1. Access through NPM proxy (internal port `3001`)
2. Install API helper once (required by script):

   ```bash
   python3 -m pip install uptime-kuma-api
   ```

3. Auto-create all homelab HTTP monitors from `.env`:

   ```bash
   cd /volume2/docker/docker-compose
   bash scripts/ops/uptime-kuma-add-all-monitors.sh \
     --kuma-username admin \
     --kuma-password 'YOUR_UPTIME_KUMA_PASSWORD' \
     --apply
   ```

4. Optional flags:
   - `--update-existing` updates existing monitor URL/interval/retry settings instead of skipping
   - Group tags are auto-added by default (`Core`, `Downloads`, `Media`, `Utility`)
   - Default tag colors: `Core` blue, `Downloads` amber, `Media` green, `Utility` purple
   - Use `--no-group-tags` if you do not want tags
5. Optional: run without `--apply` first for a dry-run preview.
6. Add notifications (Discord, Telegram, email, etc.)

### Home Assistant

1. Access: `http://NAS_IP:8123` (host-network service, fixed port)
2. Complete onboarding and create user
3. Configure trusted proxy for NPM:

   ```bash
   cd /volume2/docker/docker-compose
   bash scripts/ops/fix-homeassistant-proxy.sh \
     --config-file config/homeassistant/configuration.yaml \
     --proxies 172.20.0.11 \
     --restart
   ```

   💡 **Tip:** Use `NPM_VIRTUAL_IP` value from `.env` if you customized it

