# App Configuration Guide

Return to [README](../README.md).

Your stack is running. This guide walks through configuring each app so everything connects correctly with your compose layout.

## Table of Contents

1. [1. Before You Start (Beginner Notes)](#1-before-you-start-beginner-notes)
2. [2. Configuration order](#2-configuration-order)
3. [3. Path model used by this stack](#3-path-model-used-by-this-stack)
4. [4. Connection map (important)](#4-connection-map-important)
5. [5. Jellyfin](#5-jellyfin)
6. [6. qBittorrent](#6-qbittorrent)
7. [7. SABnzbd (optional)](#7-sabnzbd-optional)
8. [8. Sonarr](#8-sonarr)
9. [9. Radarr](#9-radarr)
10. [10. Prowlarr](#10-prowlarr)
11. [11. Overseerr](#11-overseerr)
12. [12. Bazarr](#12-bazarr)
13. [13. Immich](#13-immich)
14. [14. Pi-hole](#14-pi-hole)
15. [15. Nginx Proxy Manager](#15-nginx-proxy-manager)
16. [16. Utility apps](#16-utility-apps)
17. [17. Troubleshooting quick checks](#17-troubleshooting-quick-checks)
18. [18. Optional next docs](#18-optional-next-docs)

## 1. Before You Start (Beginner Notes)

If you are non-technical, keep this simple rule:

- When the guide says `NAS_IP`, use your NAS local IP (example `192.168.68.10`).
- When the guide says `PIHOLE_MACVLAN_IP`, use the value you set in `.env`.
- When the guide says API key, copy it from that app's Settings page.

Quick lookup table:

| Needed value | Where to get it |
| --- | --- |
| NAS IP | NAS web UI network page, router client list, or `ip -4 addr` in SSH |
| PIHOLE_MACVLAN_IP | `/volume2/docker/.env` |
| PIHOLE_PASSWORD | `/volume2/docker/.secrets.env` |
| Sonarr API key | Sonarr -> Settings -> General -> Security -> API Key |
| Radarr API key | Radarr -> Settings -> General -> Security -> API Key |
| SABnzbd API key | SABnzbd -> Config -> General -> API Key |

Env variable references used in this guide:

| Purpose | Env variable |
| --- | --- |
| NAS web access IP | not in `.env` (check NAS network UI or `ip -4 addr`) |
| Pi-hole admin IP | `PIHOLE_MACVLAN_IP` |
| Sonarr port | `SONARR_PORT` |
| Radarr port | `RADARR_PORT` |
| Prowlarr port | `PROWLARR_PORT` |
| qBittorrent port | `TORRENT_PORT` |
| SABnzbd port | `SABNZBD_PORT` |
| Bazarr port | `BAZARR_PORT` |
| Jellyfin port | `JELLYFIN_PORT` |
| Overseerr port | `SEERR_PORT` |
| Immich port | `IMMICH_SERVER_PORT` |
| Duplicati port | `DUPLICATI_PORT` |
| Uptime Kuma port | `UPTIME_KUMA_PORT` |

Quick command to print current values:

```bash
grep -E '^(PIHOLE_MACVLAN_IP|SONARR_PORT|RADARR_PORT|PROWLARR_PORT|TORRENT_PORT|SABNZBD_PORT|BAZARR_PORT|JELLYFIN_PORT|SEERR_PORT|IMMICH_SERVER_PORT|DUPLICATI_PORT|UPTIME_KUMA_PORT)=' /volume2/docker/.env
```

Tip:

- If one app cannot connect to another, confirm both host and port are exactly as listed in this guide.

## 2. Configuration order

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

## 3. Path model used by this stack

Your media stack uses one shared container mount root for downloader and ARR apps:

- Shared mount root: /data
- Downloads: /data/torrents and /data/usenet
- Library: /data/media

This is hardlink-friendly and matches TRaSH guidance.

## 4. Connection map (important)

Use these hostnames inside app settings:

| From app | To app | Host/URL to enter | Port | Notes |
| --- | --- | --- | --- | --- |
| Sonarr | qBittorrent | `localhost` | `8085` | Same network namespace via Gluetun |
| Radarr | qBittorrent | `localhost` | `8085` | Same network namespace via Gluetun |
| Sonarr | SABnzbd | `localhost` | `8080` | Optional usenet |
| Radarr | SABnzbd | `localhost` | `8080` | Optional usenet |
| Prowlarr | Sonarr | `localhost` | `8989` |  |
| Prowlarr | Radarr | `localhost` | `7878` |  |
| Prowlarr | FlareSolverr | `http://localhost` | `8191` | URL form in Prowlarr |
| Overseerr | Jellyfin | `jellyfin` | `8096` | Container-to-container |
| Overseerr | Sonarr | `gluetun` | `8989` | Sonarr lives behind Gluetun |
| Overseerr | Radarr | `gluetun` | `7878` | Radarr lives behind Gluetun |
| Bazarr | Sonarr | `gluetun` | `8989` |  |
| Bazarr | Radarr | `gluetun` | `7878` |  |

Why localhost for some services: qBittorrent, SABnzbd, Sonarr, Radarr, Prowlarr, and FlareSolverr all share gluetun network namespace.

## 5. Jellyfin

1. Access: `http://NAS_IP:JELLYFIN_PORT` (from `.env`, default `http://NAS_IP:8096`).
2. Complete the first-run wizard and create an admin account.
3. Add libraries:
   - Movies -> /data/media/movies
   - TV Shows -> /data/media/tv
4. In Dashboard -> Libraries, enable automatic library scan on changes.
5. If you use remote playback, consider enabling hardware transcoding in Jellyfin settings.

## 6. qBittorrent

1. Access: via the NPM proxied hostname (recommended, e.g. `https://qbittorrent.yourdomain.example`). If NPM is not yet configured, use SSH port-forwarding from your workstation: `ssh -L <TORRENT_PORT>:127.0.0.1:<TORRENT_PORT> YOUR_SSH_USER@NAS_IP` then open `http://localhost:<TORRENT_PORT>` (replace `<TORRENT_PORT>` with the value from your `.env`, default `8085`). Direct LAN access (`http://NAS_IP:TORRENT_PORT`) is **not** available — the port is bound to `127.0.0.1` on the NAS.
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

## 7. SABnzbd (optional)

1. Access: via the NPM proxied hostname (recommended). If NPM is not yet configured, SSH port-forward: `ssh -L <SABNZBD_PORT>:127.0.0.1:<SABNZBD_PORT> YOUR_SSH_USER@NAS_IP` then open `http://localhost:<SABNZBD_PORT>` (replace `<SABNZBD_PORT>` with the value from your `.env`, default `8080`). Direct LAN access is **not** available — port is bound to `127.0.0.1`.
2. Run setup wizard with your provider credentials.
3. Set absolute folders:
   - Temporary Download Folder -> /data/usenet/incomplete
   - Completed Download Folder -> /data/usenet/complete
4. Copy API key (Config -> General).

Do not use relative paths in SABnzbd folders.

## 8. Sonarr

1. Access: via the NPM proxied hostname (recommended). If NPM is not yet configured, SSH port-forward: `ssh -L <SONARR_PORT>:127.0.0.1:<SONARR_PORT> YOUR_SSH_USER@NAS_IP` then open `http://localhost:<SONARR_PORT>` (replace `<SONARR_PORT>` with the value from your `.env`, default `8989`). Direct LAN access is **not** available — port is bound to `127.0.0.1`.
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

1. Access: via the NPM proxied hostname (recommended). If NPM is not yet configured, SSH port-forward: `ssh -L <RADARR_PORT>:127.0.0.1:<RADARR_PORT> YOUR_SSH_USER@NAS_IP` then open `http://localhost:<RADARR_PORT>` (replace `<RADARR_PORT>` with the value from your `.env`, default `7878`). Direct LAN access is **not** available — port is bound to `127.0.0.1`.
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

1. Access: via the NPM proxied hostname (recommended). If NPM is not yet configured, SSH port-forward: `ssh -L <PROWLARR_PORT>:127.0.0.1:<PROWLARR_PORT> YOUR_SSH_USER@NAS_IP` then open `http://localhost:<PROWLARR_PORT>` (replace `<PROWLARR_PORT>` with the value from your `.env`, default `9696`). Direct LAN access is **not** available — port is bound to `127.0.0.1`.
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
3. Set upstream DNS providers.
4. Add Local DNS records for your service domains.
5. Optionally set router DHCP DNS to Pi-hole IP for whole-LAN ad blocking.

### 14A) Real domain model with Pi-hole + NPM (important)

If you use a real domain (example: `yourdomain.com`), use this pattern:

1. Use NPM + Let's Encrypt with DNS-01 challenge to issue certificates for your domain.
2. You do not need public A records to your home WAN IP for this local-only model.
3. In Pi-hole Local DNS, create service hostnames and point them to `NAS_IP`.
4. NPM receives traffic on `NAS_IP:80/443` and routes each hostname to the correct container.

Why this helps:

- Local clients stay local (faster, no hairpin dependency).
- No public exposure is required just to use HTTPS certificates on LAN.

Important scope note:

- This pattern is for internal/LAN (and VPN) access.
- If you want public internet access from anywhere, then add public DNS records and proper router/firewall rules.

### 14B) Pi-hole Local DNS records table (for this stack)

In Pi-hole: Local DNS -> DNS Records, add entries like this.

| Hostname | Target in Pi-hole | Why |
| --- | --- | --- |
| `jellyfin.yourdomain.com` | `NAS_IP` | Routed by NPM to Jellyfin |
| `sonarr.yourdomain.com` | `NAS_IP` | Routed by NPM to Sonarr |
| `radarr.yourdomain.com` | `NAS_IP` | Routed by NPM to Radarr |
| `prowlarr.yourdomain.com` | `NAS_IP` | Routed by NPM to Prowlarr |
| `qbittorrent.yourdomain.com` | `NAS_IP` | Routed by NPM to qBittorrent |
| `sabnzbd.yourdomain.com` | `NAS_IP` | Routed by NPM to SABnzbd |
| `overseerr.yourdomain.com` | `NAS_IP` | Routed by NPM to Overseerr |
| `bazarr.yourdomain.com` | `NAS_IP` | Routed by NPM to Bazarr |
| `immich.yourdomain.com` | `NAS_IP` | Routed by NPM to Immich |
| `homepage.yourdomain.com` | `NAS_IP` | Routed by NPM to Homepage |
| `portainer.yourdomain.com` | `NAS_IP` | Routed by NPM to Portainer |
| `dozzle.yourdomain.com` | `NAS_IP` | Routed by NPM to Dozzle |
| `duplicati.yourdomain.com` | `NAS_IP` | Routed by NPM to Duplicati |
| `uptime.yourdomain.com` | `NAS_IP` | Routed by NPM to Uptime Kuma |
| `ha.yourdomain.com` | `NAS_IP` | Routed by NPM to Home Assistant |
| `pihole.yourdomain.com` | `PIHOLE_MACVLAN_IP` | Direct to Pi-hole admin |

Tip:

- Replace `yourdomain.com`, `NAS_IP`, and `PIHOLE_MACVLAN_IP` with your real values.

If your NAS uses DHCP and IP changes, Pi-hole and local DNS will become unreliable. Prefer static/reserved NAS IP.

## 15. Nginx Proxy Manager

1. Access: `http://NAS_IP:81` (NPM admin port is fixed to `81` in this stack).
2. Change default admin credentials immediately.
3. Configure Let's Encrypt first (recommended), then add proxy hosts.

### 15A) Let's Encrypt certificate setup (with your domain)

Use this section if you own a domain and want trusted HTTPS.

1. Pick your domain style:
   - Single host certs: jellyfin.yourdomain.com, sonarr.yourdomain.com
   - Wildcard cert: *.yourdomain.com (recommended, one cert for many apps)
2. In NPM, go to SSL Certificates -> Add SSL Certificate -> Let's Encrypt.
3. Fill in:
   - Domain Names: your hostnames (or *.yourdomain.com plus yourdomain.com)
   - Email Address: your real email
   - Enable terms checkbox
   - Use DNS Challenge: enabled (best for wildcard certs)
   - DNS Provider: your DNS provider (Cloudflare, Route53, etc.)
   - DNS provider credentials: paste the API token/key from your DNS provider
4. Save and wait for certificate issuance.
5. In Pi-hole Local DNS, map each service hostname to `NAS_IP`.

Notes for DNS-01 model:

- Router port forwarding for 80/443 is not required for DNS challenge issuance.
- Public A records to your WAN IP are not required for local-only usage.

If issuance fails:

- Confirm API token has DNS edit permission for that domain.
- Confirm you selected DNS challenge and correct DNS provider.
- If wildcard issuance fails, ensure provider token can edit TXT records.

### 15B) Add proxy hosts

1. Go to Hosts -> Proxy Hosts -> Add Proxy Host.
2. For each app, set Domain Names, Scheme, Forward Hostname/IP, and Forward Port.
3. In the SSL tab, choose your Let's Encrypt certificate, enable Force SSL, and save.
4. Repeat for each hostname in the table below.

Important HTTPS note:

- Public access should be `https://your-hostname`.
- In NPM, `Scheme` is usually `http` because traffic from NPM to internal containers is local/plain HTTP.
- NPM terminates TLS at the proxy using your Let's Encrypt certificate.
- Only use `https` as Forward Scheme if the backend container itself is configured for HTTPS.

### 15C) Real domain proxy hosts table (for this stack)

Use these values when creating NPM proxy hosts.

| Public hostname (use HTTPS) | Forward Scheme in NPM | Forward hostname/IP | Forward port | Notes |
| --- | --- | --- | --- | --- |
| `jellyfin.yourdomain.com` | `http` | `jellyfin` | `8096` | Enable WebSocket |
| `sonarr.yourdomain.com` | `http` | `gluetun` | `8989` | VPN-routed app |
| `radarr.yourdomain.com` | `http` | `gluetun` | `7878` | VPN-routed app |
| `prowlarr.yourdomain.com` | `http` | `gluetun` | `9696` | VPN-routed app |
| `qbittorrent.yourdomain.com` | `http` | `gluetun` | `8085` | VPN-routed app |
| `sabnzbd.yourdomain.com` | `http` | `gluetun` | `8080` | VPN-routed app |
| `overseerr.yourdomain.com` | `http` | `seerr` | `5055` |  |
| `bazarr.yourdomain.com` | `http` | `bazarr` | `6767` |  |
| `immich.yourdomain.com` | `http` | `immich-server` | `2283` | Enable WebSocket |
| `homepage.yourdomain.com` | `http` | `homepage` | `3000` |  |
| `portainer.yourdomain.com` | `http` | `portainer` | `9000` |  |
| `dozzle.yourdomain.com` | `http` | `dozzle` | `8080` |  |
| `duplicati.yourdomain.com` | `http` | `duplicati` | `8200` |  |
| `uptime.yourdomain.com` | `http` | `uptime-kuma` | `3001` |  |
| `ha.yourdomain.com` | `http` | `NAS_IP` | `8123` | Home Assistant host mode |

### 15D) Forward targets quick list

- For VPN-routed app UIs, forward to gluetun on the correct port:
   - Sonarr 8989
   - Radarr 7878
   - Prowlarr 9696
   - qBittorrent 8085
   - SABnzbd 8080
- For normal app UIs, forward to container hostname and port:
   - jellyfin:8096
   - seerr:5055
   - bazarr:6767
   - immich-server:2283
   - homepage:3000
   - portainer:9000
   - dozzle:8080
   - duplicati:8200
   - uptime-kuma:3001
- Enable WebSocket support for Jellyfin and Immich proxy hosts.

Tip:

- If you only use this stack at home and do not own a domain, you can skip Let's Encrypt and use HTTP internally, or use local/self-signed certificates.

Home Assistant runs in host mode. In NPM, forward Home Assistant to NAS_IP:8123, not container name.

## 16. Utility apps

### Homepage

1. Access through NPM proxy host (container internal port is `3000`; direct host port is not published in this stack by default).
2. Edit config files under your homepage config volume to add links/widgets.

### Portainer

1. Access through NPM proxy host (container internal port is `9000`; direct host port is not published).
2. Create admin user and connect local Docker endpoint.

### Dozzle

1. Access through NPM proxy host (container internal port is `8080`; direct host port is not published).
2. Use it for quick live log inspection.

### Duplicati

1. Access through NPM proxy host (container internal port is `8200`; direct host port is not published).
2. Create backup job:
   - Source: config root mount (/source in container)
   - Destination: /backups or remote target
3. Enable encryption and schedule nightly backups.

### Uptime Kuma

1. Access through NPM proxy host (container internal port is `3001`; direct host port is not published).
2. Add HTTP/DNS/TCP monitors for core services.
3. Add notifications (Discord, Telegram, email, etc.).

### Home Assistant

1. Access: `http://NAS_IP:8123` (host-network service; fixed port in this stack).
2. Complete onboarding and create user.
3. If behind NPM, configure trusted proxies in Home Assistant settings.

## 17. Troubleshooting quick checks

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

## 18. Optional next docs

- Main setup and operations: [README](../README.md)
- Stack template for new files: [compose/_stack-template.yml.example](../compose/_stack-template.yml.example)
- VPN leak test: [scripts/ops/vpn-leak-test.sh](../scripts/ops/vpn-leak-test.sh)
- Backup verification: [scripts/ops/backup-verify.sh](../scripts/ops/backup-verify.sh)
