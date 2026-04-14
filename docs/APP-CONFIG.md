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
   - [6B. qBitrr (Optional, Recommended)](#6b-qbitrr-optional-recommended)
7. [SABnzbd (Optional)](#7-sabnzbd-optional)
   - [7A. SABnzbd Extended Guide](#7a-sabnzbd-extended-guide)
8. [Sonarr](#8-sonarr)
9. [Radarr](#9-radarr)
10. [Prowlarr](#10-prowlarr)
11. [Seerr](#11-seerr)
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
7. Seerr (requests)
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

### 6B. qBitrr (Optional, Recommended)

qBitrr helps automate recovery for stalled torrents and can improve completion quality by triggering better alternative grabs through your *arr apps.

1. Access qBitrr: via your NPM proxied hostname only (recommended, for example `https://<SUBDOMAIN_QBITRR>.<DOMAIN_NAME>`). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. On first start, qBitrr creates `config.toml` in:
   - `${SSD_VOLUME_ROOT}${CONFIG_ROOT}/media/qbitrr/config.toml`
   - With default `.env` values, this is `/volume1/docker/config/media/qbitrr/config.toml`
   - Starter template in this repo: `compose/helper/qbitrr.config.toml.example`
3. Open the file and set core endpoints for this stack:
   - qBittorrent host: `localhost`
   - qBittorrent port: `8085`
   - Sonarr host: `localhost`, port: `8989`
   - Radarr host: `localhost`, port: `7878`
   - Completed folder: `/completed_downloads`
4. Fast setup method (recommended):

```bash
cp compose/helper/qbitrr.config.toml.example /volume1/docker/config/media/qbitrr/config.toml
```

If you changed `SSD_VOLUME_ROOT` or `CONFIG_ROOT` in `.env`, use your resolved path instead of `/volume1/docker/config`.

5. Edit `config.toml` and replace all `CHANGE_ME_*` values with your real credentials/API keys.
    - Required keys to modify before qBitrr can work:
       - `[qBit] UserName`
       - `[qBit] Password`
       - `[Radarr-Movies] APIKey`
       - `[Sonarr-TV] APIKey`
    - Usually also reviewed/adjusted:
       - `[qBit] Host` and `Port` (should be `http://localhost` and `8085` in this stack)
       - `[Radarr-Movies] URI` and `Category` (should match Radarr + qB category)
       - `[Sonarr-TV] URI` and `Category` (should match Sonarr + qB category)
       - `[Settings] CompletedDownloadFolder` (should stay `/completed_downloads` in this stack)
6. Add your API keys from Sonarr/Radarr/Prowlarr as requested by qBitrr docs.
    - Important category rule (prevents startup errors):
       - If Sonarr/Radarr blocks are enabled, keep `[qBit] ManagedCategories = []`.
       - Do not put `tv` or `movies` in `ManagedCategories` when those are already used by `[Sonarr-TV] Category` and `[Radarr-Movies] Category`.
7. Save the config and restart the container:

```bash
docker restart qbitrr
```

8. Open qBitrr UI and confirm it can connect to qBittorrent and your *arr apps.

9. Add DNS + reverse proxy entries so `https://<SUBDOMAIN_QBITRR>.<DOMAIN_NAME>` works.

Manual method:
- In Pi-hole Local DNS, create `CNAME`:
   - `qbitrr.<DOMAIN_NAME>` -> `npm.<DOMAIN_NAME>`
- In Nginx Proxy Manager, create Proxy Host:
   - Domain Names: `qbitrr.<DOMAIN_NAME>`
   - Forward Hostname/IP: `gluetun`
   - Forward Port: `6969`
   - Scheme: `http`
   - Websockets: enabled

Automated method (recommended):

```bash
bash scripts/ops/pihole-dns-setup.sh \
   --nas-ip <NAS_IP> \
   --pihole-password '<PIHOLE_PASSWORD>' \
   --apply

bash scripts/ops/add-all-proxy-dns-hosts.sh \
   --dns-target <NAS_IP> \
   --npm-email <NPM_EMAIL> \
   --npm-password '<NPM_PASSWORD>' \
   --npm-cert-id <CERT_ID> \
   --apply
```

These scripts now include qBitrr automatically using `SUBDOMAIN_QBITRR` from `.env`.

💡 Why these `localhost` values work:
- qBitrr, qBittorrent, Sonarr, and Radarr all share Gluetun's network namespace in this stack.
- That means they can reach each other over loopback addresses instead of cross-container DNS.

For full config options (tracker tuning, search behavior, and seeding rules), use the official docs:
- https://feramance.github.io/qBitrr/configuration/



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
   - If you do not see this section, turn on `Show Advanced` at the top of the Sonarr settings page first.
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
   - Standard Episode Format:

```text
{Series TitleYear} - S{season:00}E{episode:00} - {Episode CleanTitle} [{Custom Formats }{Quality Full}]{[MediaInfo AudioCodec}{ MediaInfo AudioChannels]}{[MediaInfo VideoDynamicRangeType]}{[Mediainfo VideoCodec]}{-Release Group}
```

   - Daily Episode Format:

```text
{Series TitleYear} - {Air-Date} - {Episode CleanTitle} [{Custom Formats }{Quality Full}]{[MediaInfo AudioCodec}{ MediaInfo AudioChannels]}{[MediaInfo VideoDynamicRangeType]}{[Mediainfo VideoCodec]}{-Release Group}
```

   - Anime Episode Format:

```text
{Series TitleYear} - S{season:00}E{episode:00} - {absolute:000} - {Episode CleanTitle} [{Custom Formats }{Quality Full}]{[MediaInfo AudioCodec}{ MediaInfo AudioChannels}{MediaInfo AudioLanguages}]{[MediaInfo VideoDynamicRangeType]}{[Mediainfo VideoCodec][ Mediainfo VideoBitDepth]bit}{-Release Group}
```

   - Series Folder Format:

```text
{Series TitleYear} [tvdbid-{TvdbId}]
```

   - Season Folder Format:

```text
Season {season:00}
```

   - Multi-Episode Style:

```text
Prefixed Range
```

8. Optional but useful cleanup rule: reject ISO disc images.
   - Settings -> Custom Formats -> Add new custom format
   - Name: `Reject ISO`
   - Condition: Release Title
   - Value: `\.iso$`
   - Enable `Regex`
   - Then in Settings → Profiles → your quality profile → set Reject ISO to -10000

---

## 9. Radarr

1. Access: via your NPM proxied hostname only (recommended, for example `https://<SUBDOMAIN_RADARR>.<DOMAIN_NAME>`). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. Create admin user if prompted.
3. Add Root Folder:
   - Settings -> Media Management -> Root Folders -> `/data/media/movies`
   - Do not use host paths like `/volume1/...` or `/volume2/...` inside Radarr. In this stack, Radarr must use the shared container path `/data/...`.
4. Add download clients:
   - In Radarr, go to `Settings -> Download Clients -> + -> qBittorrent`.
   - Fill in these fields for qBittorrent:
     - Host: `localhost`
     - Port: `8085`
     - Username: your qBittorrent username
     - Password: your qBittorrent WebUI password
     - Category: `movies`
   - Click `Test`. If it succeeds, click `Save`.
   - If you also use SABnzbd, go to `Settings -> Download Clients -> + -> SABnzbd`.
   - Fill in these fields for SABnzbd:
     - Host: `localhost`
     - Port: `8080`
     - API key: from SABnzbd -> Config -> General
     - Category: `movies`
   - Click `Test`. If it succeeds, click `Save`.
   - Use `localhost` here because Radarr, qBittorrent, and SABnzbd share Gluetun's network namespace in this stack.
5. Enable Completed Download Handling.
   - In Radarr, go to `Settings -> Download Clients`.
   - If you do not see this section, turn on `Show Advanced` at the top of the Radarr settings page first.
   - Find the `Completed Download Handling` section.
   - Make sure `Enable` is turned on.
   - Click `Save Changes` if Radarr shows a save button.
   - What this does in this stack:
     - Radarr watches qBittorrent or SABnzbd for finished downloads.
     - When a movie is complete, Radarr imports it from the download folder into `/data/media/movies`.
     - Radarr can then rename it using your naming rules.
   - Easy way to verify it works:
     - Start one test download from Radarr.
     - Wait for the download client to finish.
     - In Radarr, the movie should move from the queue into your movie library instead of staying stuck in the download folder.
6. Optional but recommended: enable NFO metadata.
   - Settings -> Metadata -> Kodi (XBMC) / Emby -> Enable
   - Turn on `Movie Metadata`
   - Leave image options off unless you specifically want Radarr writing artwork files.
   - Why this helps: Jellyfin can read IDs from `.nfo` files instead of guessing from filenames, which reduces metadata mismatches and helps request flows stay accurate.
7. Recommended naming settings:
   - Settings -> Media Management -> Movie Naming
   - Turn on `Rename Movies`
   - Recommended values:

   - Standard Movie Format:

```text
{Movie CleanTitle} {(Release Year)} {imdb-{ImdbId}} - {Edition Tags }{[Custom Formats]}{[Quality Full]}{[MediaInfo AudioCodec}{ MediaInfo AudioChannels]}{[MediaInfo VideoDynamicRangeType]}{[Mediainfo VideoCodec]}{-Release Group}
```

   - Movie Folder Format:

```text
{Movie CleanTitle} ({Release Year})
```

8. Optional but useful cleanup rule: reject ISO disc images.
   - Settings -> Custom Formats -> Add new custom format
   - Name: `Reject ISO`
   - Condition: Release Title
   - Value: `\.iso$`
   - Enable `Regex`
   - Then in Settings -> Profiles -> your quality profile -> set Reject ISO to -10000


---

## 10. Prowlarr

1. Access: via your NPM proxied hostname only (recommended, for example `https://<SUBDOMAIN_PROWLARR>.<DOMAIN_NAME>`). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. Create admin user if prompted.
3. Add Byparr if one of your torrent indexers needs Cloudflare bypass support:
   - In Prowlarr, use the FlareSolverr integration type (Byparr is FlareSolverr-compatible).
   - Go to `Settings -> Indexers -> Add FlareSolverr`.
   - URL: `http://localhost:8191`
   - Tag: `byparr` if you want to target only protected sites with it
   - Test, then save.
4. Add torrent indexers:
   - Go to `Indexers -> Add Indexer`.
   - Search for your tracker by name, or add it through Torznab/Jackett/Prowlarr-compatible details if needed.
   - Test each indexer before saving.
5. If you use SABnzbd, add at least one Usenet indexer too:
   - Go to `Indexers -> Add Indexer`.
   - Add your Usenet provider/indexer entry.
   - API key comes from the indexer account, not from SABnzbd.
   - Leave tags blank unless you intentionally want the indexer limited to specific apps.
6. Connect Prowlarr to Sonarr:
   - Go to `Settings -> Apps -> Add Application -> Sonarr`.
   - Server URL: `http://localhost:8989`
   - API key: from Sonarr -> `Settings -> General -> Security`
   - Test, then save.
7. Connect Prowlarr to Radarr:
   - Go to `Settings -> Apps -> Add Application -> Radarr`.
   - Server URL: `http://localhost:7878`
   - API key: from Radarr -> `Settings -> General -> Security`
   - Test, then save.
8. Run Sync App Indexers.
   - This pushes your configured indexers from Prowlarr into Sonarr and Radarr.
9. Why `localhost` is correct here:
   - Prowlarr, Sonarr, Radarr, and Byparr all share Gluetun's network namespace in this stack, so they reach each other on localhost ports.


---

## 11. Seerr

1. Access: via the NPM proxied hostname only (no host port is published - accessible exclusively through NPM).
2. Sign in with Jellyfin.
   - If you only see a Plex login screen, you are still running the old Overseerr image. This stack should use `ghcr.io/seerr-team/seerr`.
3. Configure Jellyfin in Seerr:
   - Jellyfin server URL: `http://jellyfin:8096`
   - Enter your Jellyfin login details when prompted.
4. Optional but recommended: set Jellyfin External URL.
   - Go to `Settings -> Jellyfin`.
   - Set External URL to your normal Jellyfin address, for example `https://<SUBDOMAIN_JELLYFIN>.<DOMAIN_NAME>`.
   - This makes "Open in Jellyfin" or similar links work correctly in your browser.
5. Add Radarr:
   - Go to `Settings -> Services -> Add Radarr`.
   - Hostname: `gluetun`
   - Port: `7878`
   = Choos as default
   - Choose your default quality profile
   - Choose your default root folder
   - Optional External URL: `https://<SUBDOMAIN_RADARR>.<DOMAIN_NAME>`
   - Test, then save.
6. Add Sonarr:
   - Go to `Settings -> Services -> Add Sonarr`.
   - Hostname: `gluetun`
   - Port: `8989`
   = Choos as default
   - Choose your default quality profile
   - Choose your default root folder
   - Optional External URL: `https://<SUBDOMAIN_SONARR>.<DOMAIN_NAME>`
   - Test, then save.
7. Sync Jellyfin libraries from Seerr settings.
   - Go to `Settings -> Jellyfin`.
   - Enable your Movies and TV libraries.
   - Run Sync Libraries.
8. Why this matters:
   - If libraries are not enabled and synced, requests can stay stuck at `Requested` even when the files already exist.

🛠️ If requests remain stuck at Requested, verify Jellyfin library sync and Sonarr/Radarr matching metadata.


---

## 12. Bazarr

1. Access: via the NPM proxied hostname only (no host port is published - accessible exclusively through NPM).
2. Enable authentication.
   - Go to `Settings -> General -> Security`.
   - Choose the authentication mode you want, then save.
3. Add Sonarr:
   - Go to `Settings -> Sonarr`.
   - Address: `gluetun`
   - Port: `8989`
   - API key: from Sonarr -> `Settings -> General -> Security`
   - Test, then save.
4. Add Radarr:
   - Go to `Settings -> Radarr`.
   - Address: `gluetun`
   - Port: `7878`
   - API key: from Radarr -> `Settings -> General -> Security`
   - Test, then save.
5. Add subtitle providers:
   - Go to `Settings -> Providers`.
   - Add your provider accounts and test each one before saving.
      - OpenSubtitles.com (needs registration)
      - Addic7ed (needs registration)
      - Embedded Subtitles (free)
      - Gestdown (free)
      - Supersubtitles (free)
      - TVSubtitles (free)
      - YIFY Subtitles (free)

6. Recommended baseline settings (Bazarr v1.5.6):
   - Go to `Settings -> Subtitles`.
   - Subtitle Folder: `AlongSide Media File`
   - Upgrade Previously Downloaded Subtitles: `On`
   - Upgrade Manually Downloaded Subtitles: `Off` (safer for manually curated subs)
   - Treat Embedded Subtitles as Downloaded: `On`
   - Encode Subtitles To UTF-8: `On`
   - In `Audio Synchronization / Alignment`:
     - Automatic Subtitles Audio Synchronization: `On`
     - Max Offset Seconds: `60`
     - Do Not Fix Framerate Mismatch: `Off`
     - Golden-Section Search: `Off` (turn on only if you still get persistent drift)
     - Series Score Threshold For Audio Sync: `On` (keep default slider unless needed)
     - Movies Score Threshold For Audio Sync: `On` (keep default slider unless needed)
   - Why this set is safe: it fixes most small timing issues while avoiding aggressive re-sync behavior.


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
3. Set upstream DNS providers if you want custom resolvers.
   - Go to `Settings -> DNS`.
   - Pick providers such as Cloudflare or Google, or use your preferred upstream resolvers.
4. Confirm local DNS records exist for your app hostnames if you followed the reverse proxy setup.
   - Example hostnames usually include Jellyfin, Sonarr, Radarr, Prowlarr, qBittorrent, and SABnzbd.
5. Optional: set your router DHCP DNS to the Pi-hole IP for whole-LAN ad blocking.
   - Do this only after you confirm Pi-hole is working correctly.
6. Important warning:
   - If the NAS or Pi-hole container is down and your router points only to Pi-hole, devices on your network may lose DNS until Pi-hole is back.


---

## 15. Nginx Proxy Manager

1. Access: `http://NAS_IP:81` (NPM admin port is fixed to `81` in this stack).
2. Change default admin credentials immediately.
3. Confirm your SSL certificate is already created before adding proxy hosts.
4. For each app proxy host:
   - Domain Names: use the hostname from your `.env`, for example `SUBDOMAIN_JELLYFIN.DOMAIN_NAME`
   - Forward Hostname / IP: use the internal target from your setup guide
   - Forward Port: use the matching internal app port
   - Enable Websockets if the app expects them
   - Select your SSL certificate and enable force SSL if appropriate
5. After saving a proxy host, test it in the browser before moving to the next app.


---

## 16. Utility Apps

---

### Portainer

1. Access through NPM proxy (internal port `9000`)
2. Create admin user.
3. Connect the local Docker endpoint when prompted.
4. Confirm you can see all running containers before leaving setup.

### Duplicati

1. Access through NPM proxy (internal port `8200`)
2. 🔐 **Default credentials:** `admin` / `changeme` (change immediately after first login)
3. Ensure `.secrets.env` includes `DUPLICATI_SETTINGS_ENCRYPTION_KEY` before first start
4. ⚠️ If showing "Missing encryption key", update the key and recreate:

   ```bash
   bash scripts/ops/safe-recreate-container.sh duplicati
   ```

5. In the Duplicati proxy host in NPM, enable `Websockets Support` (required for stable HTML5 UI behavior)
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

### Recyclarr

1. What Recyclarr does:
   - Syncs Sonarr and Radarr quality definitions, profiles, and custom formats from TRaSH Guides.
2. In this stack, Recyclarr uses this live config folder:
   - `/volume1/docker/config/media/recyclarr`
3. Keep your example template in helper folder (recommended):
   - [compose/helper/recyclarr.yml.example](../compose/helper/recyclarr.yml.example)
4. Copy template into the live config location:

   ```bash
   cd /volume1/docker/docker-compose
   mkdir -p /volume1/docker/config/media/recyclarr
   cp compose/helper/recyclarr.yml.example /volume1/docker/config/media/recyclarr/recyclarr.yml
   ```

5. Get API keys from:
   - Sonarr -> `Settings -> General -> Security -> API Key`
   - Radarr -> `Settings -> General -> Security -> API Key`
6. Replace placeholder keys in the live config file:

   ```bash
   nano /volume1/docker/config/media/recyclarr/recyclarr.yml
   ```

   Find and replace:
   - `REPLACE_WITH_SONARR_API_KEY` -> your real Sonarr API key
   - `REPLACE_WITH_RADARR_API_KEY` -> your real Radarr API key

7. Recreate Recyclarr safely:

   ```bash
   cd /volume1/docker/docker-compose
   bash scripts/ops/safe-recreate-container.sh recyclarr
   ```

8. Run first sync manually:

   ```bash
   docker exec -it recyclarr recyclarr sync
   ```

   If you get an error like `Unable to find include template ...`, your config is using old include-template IDs.
   Quick fix (recommended): regenerate from official v8 templates, then re-add your API keys:

   ```bash
   docker exec -it recyclarr recyclarr config create -t remux-web-1080p -t web-1080p -f
   ```

   Then edit the generated files under `/config/configs/` in the container (mapped to `/volume1/docker/config/media/recyclarr/configs/` on host), set `base_url` and `api_key`, and run sync again.

9. Verify results:
   - In Sonarr and Radarr, open `Settings -> Profiles` and `Settings -> Custom Formats`.
   - You should see TRaSH-style profiles and custom formats created or updated.
10. Useful commands:

   ```bash
   # Validate config file syntax and templates
   docker exec -it recyclarr recyclarr config list

   # Dry-run style preview (prints planned changes)
   docker exec -it recyclarr recyclarr sync --preview

   # Show recent logs
   docker logs --tail 150 recyclarr
   ```

11. Beginner-safe notes:
   - Start with the basic template first.
   - Run one manual sync and verify Sonarr/Radarr look correct.
   - Only then add custom overrides.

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

