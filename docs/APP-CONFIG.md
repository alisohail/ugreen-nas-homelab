# App Configuration Guide

Return to [README](../README.md).

Your stack is running. This guide walks through configuring each app so everything connects correctly with your compose layout.


---

## Table of Contents

1. [Troubleshooting Guide](#1-troubleshooting-guide)
2. [Before You Start (Beginner Notes)](#2-before-you-start-beginner-notes)
3. [Configuration Order](#3-configuration-order)
4. [Path Model Used by This Stack](#4-path-model-used-by-this-stack)
5. [Jellyfin](#5-jellyfin)
   - [5A. Jellyfin Extended Guide](#5a-jellyfin-extended-guide)
6. [qBittorrent](#6-qbittorrent)
   - [6A. qBittorrent Extended Guide](#6a-qbittorrent-extended-guide)
7. [SABnzbd (Optional)](#7-sabnzbd-optional)
   - [7A. SABnzbd Extended Guide](#7a-sabnzbd-extended-guide)
8. [Sonarr](#8-sonarr)
9. [Radarr](#9-radarr)
10. [Prowlarr](#10-prowlarr)
11. [Overseerr](#11-overseerr)
12. [Bazarr](#12-bazarr)
13. [Immich](#13-immich)
14. [Pi-hole](#14-pi-hole)
15. [Nginx Proxy Manager](#15-nginx-proxy-manager)
16. [Utility Apps](#16-utility-apps)


---

## 1. Troubleshooting Guide

🛠️ If an app setup step fails, do not guess. Go straight to the dedicated troubleshooting guide:

- [TROUBLESHOOTING.md](TROUBLESHOOTING.md)

Use that page for app-specific errors, connectivity failures, restart-loop diagnosis, and reset procedures.


---

## 2. Before You Start (Beginner Notes)

💡 **Keep this simple rule in mind:**

- When the guide says `NAS_IP`, use your NAS local IP (example `192.168.68.10`).
- Or use the user-friendly domain you set in NPM Proxy Host during setup:
  - Open http://`NAS_IP`:81
  - Navigate to the **Host proxy** page for all service URLs


---

## 3. Configuration Order

🧭 Follow this order to avoid circular setup issues:

1. Jellyfin (media server)
2. qBittorrent (torrent downloads)
3. SABnzbd (optional usenet downloads)
4. Sonarr (TV manager)
5. Radarr (movie manager)
6. Prowlarr (indexers)
7. Overseerr (requests)
8. Bazarr (subtitles)
9. Immich (photos)
10. Utility apps (Portainer, Duplicati, Uptime Kuma, Home Assistant)


---

## 4. Path Model Used by This Stack

🗂️ **Shared mount root for all downloader and ARR apps:**

```
/data                           <- Shared mount root
|-- torrents/                   <- qBittorrent downloads
|   |-- tv/
|   `-- movies/
|-- usenet/                     <- SABnzbd downloads
|   |-- incomplete/
|   `-- complete/
`-- media/                      <- Final library
   |-- movies/
   `-- tv/
```

[x] **Hardlink-friendly** | [x] **Matches TRaSH guidance** | [x] **Efficient storage**


---

## 5. Jellyfin

🌐 **Access:** `http://NAS_IP:JELLYFIN_PORT` (default: `http://NAS_IP:8096`)

1. Complete the first-run wizard and create an admin account
2. Add libraries:
   - **Movies** -> `/data/media/movies`
   - **TV Shows** -> `/data/media/tv`
3. Dashboard -> Libraries -> Enable "Scan automatically on changes"
4. Optional: Enable hardware transcoding in settings for remote playback

### 5A. Jellyfin Extended Guide

For a full Jellyfin tuning path (Intel Quick Sync, trickplay, verification checks, and optional Kodi passthrough notes), use:

- [APP-CONFIG-JELLYFIN-EXTENDED.md](APP-CONFIG-JELLYFIN-EXTENDED.md)


---

## 6. qBittorrent

1. Access: via your NPM proxied hostname only (recommended, for example `https://<SUBDOMAIN_QBITTORRENT>.<DOMAIN_NAME>`). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. Get temporary password:

```bash
docker logs qbittorrent 2>&1 | grep -i "temporary password"
```

3. Login with user admin and the temporary password.
4. Change password immediately.
5. Tools -> Options -> Downloads -> Default Torrent Management Mode -> Automatic -> Save
6. In left Menu panel find  "Categories" -> Right click on "All" -> Add Category (Twice):
   - tv -> /data/torrents/tv
   - movies -> /data/torrents/movies
7. Tools → Options -> BitTorrent -> Seeding Limits -> When inactive for: 30 minutes -> Stop torrent -> Save. This lets Sonarr/Radarr detect stalled downloads and automatically search for alternatives. 

8. Tools -> Options -> Speed -> Queue -> Maximum active downloads: 5, Maximum active uploads: 5, Maximum active torrents: 10. -> Save. This prevents overloading the NAS when many torrents are queued.

✅ After qBittorrent is configured, verify it is still behind the VPN:

```bash
bash scripts/ops/vpn-leak-test.sh
```

### 6A. qBittorrent Extended Guide

For advanced tuning (TRaSH-style settings, local auth bypass, VueTorrent, and VPN validation), use:

- [APP-CONFIG-QBITTORRENT-EXTENDED.md](APP-CONFIG-QBITTORRENT-EXTENDED.md)



---

## 7. SABnzbd (Optional)

1. Access: via your NPM proxied hostname only (recommended, for example `https://<SUBDOMAIN_SABNZBD>.<DOMAIN_NAME>`). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. Run setup wizard with your provider credentials.
3. Set absolute folders:
   - Temporary Download Folder -> /data/usenet/incomplete
   - Completed Download Folder -> /data/usenet/complete
4. Copy API key (Config -> General).

⚠️ Do not use relative paths in SABnzbd folders.

### 7A. SABnzbd Extended Guide

For hardening and advanced tuning (TRaSH-style settings, host whitelist, local ranges, and validation), use:

- [APP-CONFIG-SABNZBD-EXTENDED.md](APP-CONFIG-SABNZBD-EXTENDED.md)



---

## 8. Sonarr

1. Access: via your NPM proxied hostname only (recommended, for example `https://<SUBDOMAIN_SONARR>.<DOMAIN_NAME>`). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. Create admin user if prompted.
3. Add Root Folder:
   - Settings -> Media Management -> Root Folders -> `/data/media/tv`
   - Do not use host paths like `/volume1/...` or `/volume2/...` inside Sonarr. In this stack, Sonarr must use the shared container path `/data/...`.
4. Add download clients:
    - In Sonarr, go to `Settings -> Download Clients -> + -> qBittorrent`.
    - Fill in these fields for qBittorrent:
       - Host: `localhost`
       - Port: `8085`
       - Username: your qBittorrent username (default is usually `admin` until you change it)
       - Password: your qBittorrent WebUI password
       - Category: `tv`
    - Click `Test`. If it succeeds, click `Save`.
    - If you also use SABnzbd, go to `Settings -> Download Clients -> + -> SABnzbd`.
    - Fill in these fields for SABnzbd:
       - Host: `localhost`
       - Port: `8080`
       - API key: from SABnzbd -> Config -> General
       - Category: `tv`
    - Click `Test`. If it succeeds, click `Save`.
   - Use `localhost` here because Sonarr, qBittorrent, and SABnzbd share Gluetun's network namespace in this stack.
5. Enable Completed Download Handling.
    - In Sonarr, go to `Settings -> Download Clients`.
    - Find the `Completed Download Handling` section.
    - Make sure `Enable` is turned on.
    - Click `Save Changes` if Sonarr shows a save button.
    - What this does in this stack:
       - Sonarr watches qBittorrent or SABnzbd for finished downloads.
       - When an episode is complete, Sonarr imports it from the download folder into `/data/media/tv`.
       - Sonarr can then rename it using your naming rules.
    - Easy way to verify it works:
       - Start one test download from Sonarr.
       - Wait for the download client to finish.
       - In Sonarr, the episode should move from the queue into your series library instead of staying stuck in the download folder.
6. Optional but recommended: enable NFO metadata.
   - Settings -> Metadata -> Kodi (XBMC) / Emby -> Enable
   - Turn on:
     - Series Metadata
     - Episode Metadata
   - Leave image options off unless you specifically want Sonarr writing artwork files.
   - Why this helps: Jellyfin can read the IDs from `.nfo` files instead of guessing from filenames, which reduces metadata mismatches and helps request flows stay accurate.
7. Recommended naming settings:
   - Settings -> Media Management -> Episode Naming
   - Turn on `Rename Episodes`
   - Recommended values:

```text
Standard Episode Format:
{Series TitleYear} - S{season:00}E{episode:00} - {Episode CleanTitle} [{Custom Formats }{Quality Full}]{[MediaInfo AudioCodec}{ MediaInfo AudioChannels]}{[MediaInfo VideoDynamicRangeType]}{[Mediainfo VideoCodec]}{-Release Group}

Daily Episode Format:
{Series TitleYear} - {Air-Date} - {Episode CleanTitle} [{Custom Formats }{Quality Full}]{[MediaInfo AudioCodec}{ MediaInfo AudioChannels]}{[MediaInfo VideoDynamicRangeType]}{[Mediainfo VideoCodec]}{-Release Group}

Anime Episode Format:
{Series TitleYear} - S{season:00}E{episode:00} - {absolute:000} - {Episode CleanTitle} [{Custom Formats }{Quality Full}]{[MediaInfo AudioCodec}{ MediaInfo AudioChannels}{MediaInfo AudioLanguages}]{[MediaInfo VideoDynamicRangeType]}{[Mediainfo VideoCodec][ Mediainfo VideoBitDepth]bit}{-Release Group}

Season Folder Format:
Season {season:00}

Series Folder Format:
{Series TitleYear} [tvdbid-{TvdbId}]

Multi-Episode Style:
Prefixed Range
```

8. Optional but useful cleanup rule: reject ISO disc images.
   - Settings -> Custom Formats -> Add new custom format
   - Name: `Reject ISO`
   - Condition: Release Title
   - Value: `\.iso$`
   - Enable `Regex`
   - Then assign that custom format a very low score in your quality profile so Sonarr avoids grabbing disc images Jellyfin will not play well.


---

## 9. Radarr

1. Access: via your NPM proxied hostname only (recommended, for example `https://<SUBDOMAIN_RADARR>.<DOMAIN_NAME>`). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. Create admin user if prompted.
3. Add Root Folder:
   - /data/media/movies
4. Add download clients:
   - qBittorrent: host localhost, port 8085, category movies
   - SABnzbd (optional): host localhost, port 8080, category movies, API key
5. Enable Completed Download Handling.
6. Enable rename movies and configure naming profile.
7. Optional but recommended: enable NFO metadata.


---

## 10. Prowlarr

1. Access: via your NPM proxied hostname only (recommended, for example `https://<SUBDOMAIN_PROWLARR>.<DOMAIN_NAME>`). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. Add indexers (torrent and optional usenet).
3. Add FlareSolverr:
   - URL: http://localhost:8191
4. Add apps:
   - Sonarr URL: http://localhost:8989
   - Radarr URL: http://localhost:7878
5. Use each app API key from Sonarr and Radarr (Settings -> General -> Security).
6. Run Sync App Indexers.


---

## 11. Overseerr

1. Access: via the NPM proxied hostname only (no host port is published - accessible exclusively through NPM).
2. Sign in with Jellyfin.
3. Jellyfin server URL:
   - http://jellyfin:8096
4. Add services:
   - Radarr: host gluetun, port 7878
   - Sonarr: host gluetun, port 8989
5. Pick default quality profiles and root folders in each service mapping.
6. Sync Jellyfin libraries from Overseerr settings.

🛠️ If requests remain stuck at Requested, verify Jellyfin library sync and Sonarr/Radarr matching metadata.


---

## 12. Bazarr

1. Access: via the NPM proxied hostname only (no host port is published - accessible exclusively through NPM).
2. Enable authentication.
3. Add Sonarr:
   - URL: http://gluetun:8989
4. Add Radarr:
   - URL: http://gluetun:7878
5. Add subtitle providers and test credentials.
6. Optionally enable subtitle synchronization.


---

## 13. Immich

1. Access: `http://NAS_IP:IMMICH_SERVER_PORT` (from `.env`, default `http://NAS_IP:2283`).
2. Create admin account.
3. Confirm storage is healthy and machine learning service is connected.
4. This repo already includes the OpenVINO helper used by Immich ML in [compose/helper/hwaccel.ml.yml](../compose/helper/hwaccel.ml.yml). Leave it as-is unless you are intentionally changing hardware backend.
5. Recommended library approach for this stack:
   - Keep phone backups and uploads managed by Immich under its upload path.
   - Optionally mount external readonly photos under /photos for import workflows.

Compose already wires Immich to Postgres and Redis on internal network.


---

## 14. Pi-hole

1. Access: `http://PIHOLE_MACVLAN_IP/admin` (`PIHOLE_MACVLAN_IP` from `.env`).
2. Login with PIHOLE_PASSWORD from your secrets file.
3. Optionally Set upstream DNS providers.
4. Set router DHCP DNS to Pi-hole IP for whole-LAN ad blocking.


---

## 15. Nginx Proxy Manager

1. Access: `http://NAS_IP:81` (NPM admin port is fixed to `81` in this stack).
2. Change default admin credentials immediately.


---

## 16. Utility Apps

---

### Portainer

1. Access through NPM proxy (internal port `9000`)
2. Create admin user and connect local Docker endpoint

### Duplicati

1. Access through NPM proxy (internal port `8200`)
2. 🔐 **Default credentials:** `admin` / `changeme` (change immediately after first login)
3. Ensure `.secrets.env` includes `DUPLICATI_SETTINGS_ENCRYPTION_KEY` before first start
4. ⚠️ If showing "Missing encryption key", update the key and recreate:

   ```bash
   bash scripts/ops/safe-recreate-container.sh duplicati
   ```

5. WebSocket is enabled by default for the HTML5 web interface (no additional configuration needed)
6. Create backup job:
   - **Source:** browse the mounted host paths directly, such as `/volume1/docker/config`, `/volume1/docker/docker-compose`, `/volume2/photos`, or `/volume2/docker-media/data/media`
   - **Destination:** use `/backups/...`, `/volume1/...`, `/volume2/...`, or a remote target
7. `/backups` is still the easiest default local destination because it maps to `${HHD_VOLUME_ROOT}${BACKUP_ROOT}` from `.env`
8. Enable encryption and schedule nightly backups

### Uptime Kuma

1. Access through NPM proxy (internal port `3001`)

2. 🔎 Preview (view-only, prints planned monitors):

   ```bash
   cd /volume1/docker/docker-compose
   bash scripts/ops/uptime-kuma-add-all-monitors.sh
   ```

3. ✅ Apply (writes/updates monitors in Uptime Kuma):

   ```bash
   cd /volume1/docker/docker-compose
   bash scripts/ops/uptime-kuma-add-all-monitors.sh \
     --kuma-username admin \
     --kuma-password 'YOUR_UPTIME_KUMA_PASSWORD' \
     --apply
   ```

4. On first `--apply`, the script creates its own private Python environment under `/volume1/docker/docker-compose/.script-venvs/uptime-kuma-add-all-monitors` and installs the API helper there.

   This avoids changing UGOS system packages.

5. 💡 Why this dependency exists: Uptime Kuma monitor create/update automation uses a Socket.IO API, so there is no practical dependency-free `curl`-only version of this script.

6. If your NAS Python is too minimal and the private environment cannot be created, try these safer fallback options:

    - **Use dependency-free dry-run mode** to print the exact monitor URLs, then create them manually in the Uptime Kuma web UI:
     ```bash
     cd /volume1/docker/docker-compose
     bash scripts/ops/uptime-kuma-add-all-monitors.sh
     ```

7. Optional script flags:
   - `--update-existing` updates existing monitor URL/interval/retry settings instead of skipping
   - Group tags are auto-added by default (`Core`, `Downloads`, `Media`, `Utility`)
   - Default tag colors: `Core` blue, `Downloads` amber, `Media` green, `Utility` purple
   - Use `--no-group-tags` if you do not want tags
8. Add notifications (Discord, Telegram, email, etc.)

### Diun

1. ⚙️ Set these values in `.env` before first start:
   - `DIUN_NOTIF_MAIL_HOST`
   - `DIUN_NOTIF_MAIL_PORT`
   - `DIUN_NOTIF_MAIL_FROM`
   - `DIUN_NOTIF_MAIL_TO`
   - `DIUN_NOTIF_MAIL_USERNAME` (if your SMTP server requires auth)
   - optional: `DIUN_NOTIF_MAIL_TEMPLATETITLE` if you want a custom email subject line
2. Set `DIUN_NOTIF_MAIL_PASSWORD` in `.secrets.env`.
3. ✅ Validate config:

   ```bash
   cd /volume1/docker/docker-compose
   bash scripts/compose.validate.sh
   ```

4. ▶️ Start or recreate Diun safely:

   ```bash
   cd /volume1/docker/docker-compose
   bash scripts/ops/safe-recreate-container.sh diun
   ```

5. ✅ Confirm Diun loaded the Docker provider and schedule:

   ```bash
   docker logs --tail 120 diun
   ```

6. Current stack behavior for Diun:
   - watches all containers by default
   - includes stopped containers
   - runs on a recurring cron schedule (once per day at 00:00)

### Home Assistant

1. Access: `http://NAS_IP:8123` (host-network service, fixed port)
2. Complete onboarding and create user
3. ⚙️ Configure trusted proxy for NPM:

   ```bash
   cd /volume1/docker/docker-compose
   bash scripts/ops/fix-homeassistant-proxy.sh \
       --config-file /volume1/docker/config/homeassistant/configuration.yaml \
     --proxies 172.20.0.11 \
     --restart
   ```

   💡 **Tip:** Use `NPM_VIRTUAL_IP` value from `.env` if you customized it

