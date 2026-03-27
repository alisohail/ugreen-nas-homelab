# App Configuration Guide

Return to [README](../README.md).

Your stack is running. This guide walks through configuring each app so everything connects correctly with your compose layout.

## Configuration order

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
10. Pi-hole (DNS)
11. Nginx Proxy Manager (reverse proxy)
12. Utility apps (Homepage, Portainer, Dozzle, Duplicati, Uptime Kuma, Home Assistant)

## Path model used by this stack

Your media stack uses one shared container mount root for downloader and ARR apps:

- Shared mount root: /data
- Downloads: /data/torrents and /data/usenet
- Library: /data/media

This is hardlink-friendly and matches TRaSH guidance.

## Connection map (important)

Use these hostnames inside app settings:

- Sonarr or Radarr to qBittorrent: localhost:8085
- Sonarr or Radarr to SABnzbd: localhost:8080
- Prowlarr to Sonarr: localhost:8989
- Prowlarr to Radarr: localhost:7878
- Prowlarr to FlareSolverr: http://localhost:8191
- Overseerr to Jellyfin: jellyfin:8096
- Overseerr to Sonarr: gluetun:8989
- Overseerr to Radarr: gluetun:7878
- Bazarr to Sonarr: gluetun:8989
- Bazarr to Radarr: gluetun:7878

Why localhost for some services: qBittorrent, SABnzbd, Sonarr, Radarr, Prowlarr, and FlareSolverr all share gluetun network namespace.

## 1) Jellyfin

1. Access: http://NAS_IP:8096
2. Complete the first-run wizard and create an admin account.
3. Add libraries:
   - Movies -> /data/media/movies
   - TV Shows -> /data/media/tv
4. In Dashboard -> Libraries, enable automatic library scan on changes.
5. If you use remote playback, consider enabling hardware transcoding in Jellyfin settings.

## 2) qBittorrent

1. Access: http://NAS_IP:8085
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

## 3) SABnzbd (optional)

1. Access: http://NAS_IP:8080
2. Run setup wizard with your provider credentials.
3. Set absolute folders:
   - Temporary Download Folder -> /data/usenet/incomplete
   - Completed Download Folder -> /data/usenet/complete
4. Copy API key (Config -> General).

Do not use relative paths in SABnzbd folders.

## 4) Sonarr

1. Access: http://NAS_IP:8989
2. Create admin user if prompted.
3. Add Root Folder:
   - /data/media/tv
4. Add download clients:
   - qBittorrent: host localhost, port 8085, category tv
   - SABnzbd (optional): host localhost, port 8080, category tv, API key from SABnzbd
5. Enable Completed Download Handling.
6. Enable rename episodes and configure naming profile of your preference.
7. Optional but recommended: enable NFO metadata in Metadata settings.

## 5) Radarr

1. Access: http://NAS_IP:7878
2. Create admin user if prompted.
3. Add Root Folder:
   - /data/media/movies
4. Add download clients:
   - qBittorrent: host localhost, port 8085, category movies
   - SABnzbd (optional): host localhost, port 8080, category movies, API key
5. Enable Completed Download Handling.
6. Enable rename movies and configure naming profile.
7. Optional but recommended: enable NFO metadata.

## 6) Prowlarr

1. Access: http://NAS_IP:9696
2. Add indexers (torrent and optional usenet).
3. Add FlareSolverr:
   - URL: http://localhost:8191
4. Add apps:
   - Sonarr URL: http://localhost:8989
   - Radarr URL: http://localhost:7878
5. Use each app API key from Sonarr and Radarr.
6. Run Sync App Indexers.

## 7) Overseerr

1. Access: http://NAS_IP:5055
2. Sign in with Jellyfin.
3. Jellyfin server URL:
   - http://jellyfin:8096
4. Add services:
   - Radarr: host gluetun, port 7878
   - Sonarr: host gluetun, port 8989
5. Pick default quality profiles and root folders in each service mapping.
6. Sync Jellyfin libraries from Overseerr settings.

If requests remain stuck at Requested, verify Jellyfin library sync and Sonarr/Radarr matching metadata.

## 8) Bazarr

1. Access: http://NAS_IP:6767
2. Enable authentication.
3. Add Sonarr:
   - URL: http://gluetun:8989
4. Add Radarr:
   - URL: http://gluetun:7878
5. Add subtitle providers and test credentials.
6. Optionally enable subtitle synchronization.

## 9) Immich

1. Access: http://NAS_IP:2283
2. Create admin account.
3. Confirm storage is healthy and machine learning service is connected.
4. This repo already includes the OpenVINO helper used by Immich ML in [compose/helper/hwaccel.ml.yml](../compose/helper/hwaccel.ml.yml). Leave it as-is unless you are intentionally changing hardware backend.
5. Recommended library approach for this stack:
   - Keep phone backups and uploads managed by Immich under its upload path.
   - Optionally mount external readonly photos under /photos for import workflows.

Compose already wires Immich to Postgres and Redis on internal network.

## 10) Pi-hole

1. Access: http://PIHOLE_MACVLAN_IP/admin
2. Login with PIHOLE_PASSWORD from your secrets file.
3. Set upstream DNS providers.
4. Add Local DNS records for your service domains.
5. Optionally set router DHCP DNS to Pi-hole IP for whole-LAN ad blocking.

If your NAS uses DHCP and IP changes, Pi-hole and local DNS will become unreliable. Prefer static/reserved NAS IP.

## 11) Nginx Proxy Manager

1. Access: http://NAS_IP:81
2. Change default admin credentials immediately.
3. Add proxy hosts to each app.
4. For VPN-routed app UIs, forward to gluetun on the correct port:
   - Sonarr 8989
   - Radarr 7878
   - Prowlarr 9696
   - qBittorrent 8085
   - SABnzbd 8080
5. For normal app UIs, forward to container hostname and port:
   - jellyfin:8096
   - seerr:5055
   - bazarr:6767
   - immich-server:2283
   - homepage:3000
   - portainer:9000
   - dozzle:8080
   - duplicati:8200
   - uptime-kuma:3001
6. Enable WebSocket support for Jellyfin and Immich proxy hosts.

Home Assistant runs in host mode. In NPM, forward Home Assistant to NAS_IP:8123, not container name.

## 12) Utility apps

### Homepage

1. Access: http://NAS_IP:3000 (or via your proxy host).
2. Edit config files under your homepage config volume to add links/widgets.

### Portainer

1. Access: http://NAS_IP:9000
2. Create admin user and connect local Docker endpoint.

### Dozzle

1. Access through NPM proxy host (container internal port is 8080).
2. Use it for quick live log inspection.

### Duplicati

1. Access through NPM proxy host or directly at NAS_IP:8200.
2. Create backup job:
   - Source: config root mount (/source in container)
   - Destination: /backups or remote target
3. Enable encryption and schedule nightly backups.

### Uptime Kuma

1. Access through NPM proxy host or directly at NAS_IP:3001.
2. Add HTTP/DNS/TCP monitors for core services.
3. Add notifications (Discord, Telegram, email, etc.).

### Home Assistant

1. Access: http://NAS_IP:8123
2. Complete onboarding and create user.
3. If behind NPM, configure trusted proxies in Home Assistant settings.

## Troubleshooting quick checks

1. ARR import fails or copies instead of hardlink:
   - Verify Sonarr/Radarr root folders use /data/media
   - Verify qBittorrent and SAB paths are under /data/torrents or /data/usenet
2. Overseerr cannot connect to Sonarr/Radarr:
   - Use gluetun hostname, not localhost
3. Sonarr/Radarr cannot connect to qBittorrent:
   - Use localhost:8085 from inside Sonarr/Radarr
4. Prowlarr cannot use FlareSolverr:
   - Use http://localhost:8191
5. Home Assistant unreachable via NPM:
   - Forward to NAS_IP:8123 (host networking)

## Optional next docs

- Main setup and operations: [README](../README.md)
- Stack template for new files: [compose/_stack-template.yml.example](../compose/_stack-template.yml.example)
- VPN leak test: [scripts/ops/vpn-leak-test.sh](../scripts/ops/vpn-leak-test.sh)
- Backup verification: [scripts/ops/backup-verify.sh](../scripts/ops/backup-verify.sh)
