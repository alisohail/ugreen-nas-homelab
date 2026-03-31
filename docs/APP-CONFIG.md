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
- Finish Step 8 in [docs/SETUP.md](docs/SETUP.md) before configuring Gluetun-backed app UIs. This guide assumes NPM hostnames are already working.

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

Pi-hole, Nginx Proxy Manager, SSL, and Tailscale are handled earlier in Step 8 of [docs/SETUP.md](docs/SETUP.md). This guide starts after those access prerequisites are already working.
12. Utility apps (Homepage, Portainer, Duplicati, Uptime Kuma, Home Assistant)

## 3. Path model used by this stack

Your media stack uses one shared container mount root for downloader and ARR apps:

- Shared mount root: /data
- Downloads: /data/torrents and /data/usenet
- Library: /data/media

This is hardlink-friendly and matches TRaSH guidance.

## 4. Connection map (important)

Use this section as your source of truth when entering host and port values.

### 4A) App-to-app API mapping (inside app settings)

| From app | To app | Host/URL to enter | Port | Why |
| --- | --- | --- | --- | --- |
| Sonarr | qBittorrent | `localhost` | `8085` | Same `network_mode: service:gluetun` namespace |
| Radarr | qBittorrent | `localhost` | `8085` | Same `network_mode: service:gluetun` namespace |
| Sonarr | SABnzbd | `localhost` | `8080` | Same `network_mode: service:gluetun` namespace |
| Radarr | SABnzbd | `localhost` | `8080` | Same `network_mode: service:gluetun` namespace |
| Prowlarr | Sonarr | `http://localhost` | `8989` | Same `network_mode: service:gluetun` namespace |
| Prowlarr | Radarr | `http://localhost` | `7878` | Same `network_mode: service:gluetun` namespace |
| Prowlarr | FlareSolverr | `http://localhost` | `8191` | Same `network_mode: service:gluetun` namespace |
| Overseerr | Jellyfin | `http://jellyfin` | `8096` | Both on `proxy` network |
| Overseerr | Sonarr | `http://gluetun` | `8989` | Sonarr endpoint is exposed by Gluetun |
| Overseerr | Radarr | `http://gluetun` | `7878` | Radarr endpoint is exposed by Gluetun |
| Bazarr | Sonarr | `http://gluetun` | `8989` | Sonarr endpoint is exposed by Gluetun |
| Bazarr | Radarr | `http://gluetun` | `7878` | Radarr endpoint is exposed by Gluetun |
| Immich Server | Postgres | `immich-postgres` | `5432` | Internal network service name |
| Immich Server | Redis | `immich-redis` | `6379` | Internal network service name |

Why localhost for some services: qBittorrent, SABnzbd, Sonarr, Radarr, Prowlarr, and FlareSolverr all run in Gluetun's shared network namespace.

### 4B) NPM proxy routing map (browser access)

You can customize hostname labels in `.env` using `SUBDOMAIN_*` variables and set the shared base domain with `DOMAIN_NAME`.
Multi-level prefixes are supported, so `SUBDOMAIN_SONARR=sonarr.download` becomes `sonarr.download.<DOMAIN_NAME>`.

| Domain in browser | NPM Forward Host | NPM Forward Port |
| --- | --- | --- |
| `<SUBDOMAIN_SONARR>.<DOMAIN_NAME>` | `gluetun` | `8989` |
| `<SUBDOMAIN_RADARR>.<DOMAIN_NAME>` | `gluetun` | `7878` |
| `<SUBDOMAIN_PROWLARR>.<DOMAIN_NAME>` | `gluetun` | `9696` |
| `<SUBDOMAIN_QBITTORRENT>.<DOMAIN_NAME>` | `gluetun` | `8085` |
| `<SUBDOMAIN_SABNZBD>.<DOMAIN_NAME>` | `gluetun` | `8080` |
| `<SUBDOMAIN_JELLYFIN>.<DOMAIN_NAME>` | `jellyfin` | `8096` |
| `<SUBDOMAIN_OVERSEERR>.<DOMAIN_NAME>` | `seerr` | `5055` |
| `<SUBDOMAIN_BAZARR>.<DOMAIN_NAME>` | `bazarr` | `6767` |
| `<SUBDOMAIN_IMMICH>.<DOMAIN_NAME>` | `immich-server` | `2283` |
| `<SUBDOMAIN_HOMEPAGE>.<DOMAIN_NAME>` | `homepage` | `3000` |
| `<SUBDOMAIN_PORTAINER>.<DOMAIN_NAME>` | `portainer` | `9000` |
| `<SUBDOMAIN_DUPLICATI>.<DOMAIN_NAME>` | `duplicati` | `8200` |
| `<SUBDOMAIN_UPTIME>.<DOMAIN_NAME>` | `uptime-kuma` | `3001` |
| `<SUBDOMAIN_HOMEASSISTANT>.<DOMAIN_NAME>` | `NAS_IP` | `8123` |
| `<SUBDOMAIN_PIHOLE>.<DOMAIN_NAME>` | `pihole` | `80` |

For HTTPS via NPM, make `<SUBDOMAIN_PIHOLE>.<DOMAIN_NAME>` resolve to `NAS_IP` (or CNAME it to `<SUBDOMAIN_NPM>.<DOMAIN_NAME>`) so traffic reaches NPM first.

## 5. Jellyfin

1. Access: `http://NAS_IP:JELLYFIN_PORT` (from `.env`, default `http://NAS_IP:8096`).
2. Complete the first-run wizard and create an admin account.
3. Add libraries:
   - Movies -> /data/media/movies
   - TV Shows -> /data/media/tv
4. In Dashboard -> Libraries, enable automatic library scan on changes.
5. If you use remote playback, consider enabling hardware transcoding in Jellyfin settings.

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

### Troubleshooting: "Unauthorized" WebUI error

If the qBittorrent WebUI shows **Unauthorized** when accessed through NPM, run the fix script:

```bash
bash scripts/ops/fix-qbittorrent-webui.sh --restart
```

This stops the container, adds `WebUI\HostHeaderValidation=false` to `qBittorrent.conf`, then starts it back up. A timestamped backup of the conf file is created before any changes are made.

> **Why stop the container first?** qBittorrent writes its full config to disk when it shuts down, so any edits made while it is running are silently overwritten. The script handles this automatically.

## 7. SABnzbd (optional)

1. Access: via your NPM proxied hostname only (recommended). Direct LAN access is not available because this UI is intentionally kept behind Gluetun.
2. Run setup wizard with your provider credentials.
3. Set absolute folders:
   - Temporary Download Folder -> /data/usenet/incomplete
   - Completed Download Folder -> /data/usenet/complete
4. Copy API key (Config -> General).

Do not use relative paths in SABnzbd folders.

### Troubleshooting: "Access denied - Hostname verification failed"

If you see hostname verification errors when using NPM (for example `<SUBDOMAIN_SABNZBD>.<DOMAIN_NAME>`), allow that host in your env file and recreate SABnzbd:

```bash
nano /volume2/docker/.env
# add or update:
# SABNZBD_HOST_WHITELIST=<SUBDOMAIN_SABNZBD>.<DOMAIN_NAME>

docker compose --env-file /volume2/docker/.env --env-file /volume2/docker/.secrets.env \
   -f /volume2/docker/compose/base.yml \
   -f /volume2/docker/compose/core.yml \
   -f /volume2/docker/compose/media.yml \
   up -d --no-deps --force-recreate sabnzbd
```

Use a comma-separated list if you have multiple hostnames.

If the error still happens after the recreate, SABnzbd is usually still using the saved value inside `/config/sabnzbd.ini`.

Check what it currently has:

   docker exec sabnzbd grep -n '^host_whitelist' /config/sabnzbd.ini || true

Set the exact hostname you use in your browser (wildcards like * do NOT work) Replace SUBDOMAIN_SABNZBD and DOMAIN_NAME with proper values:

```bash
   docker exec sabnzbd sed -i 's/^host_whitelist.*/host_whitelist = <SUBDOMAIN_SABNZBD>.<DOMAIN_NAME>/' /config/sabnzbd.ini
   docker restart sabnzbd
```

If you use more than one hostname, separate them with commas:

```bash
   docker exec sabnzbd sed -i 's/^host_whitelist.*/host_whitelist = <SUBDOMAIN_SABNZBD>.<DOMAIN_NAME>,another.domain.com/' /config/sabnzbd.ini
   docker restart sabnzbd
```

Note: SABnzbd does not support * as a wildcard. You must list each allowed hostname explicitly.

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
3. Set upstream DNS providers.
4. Choose your DNS/proxy setup path in Section 15 (script path is recommended).
5. Optionally set router DHCP DNS to Pi-hole IP for whole-LAN ad blocking.

### 14A) Real domain model (important)

Use one of these patterns for local domain resolution:

1. CNAME model (recommended):
   - `<SUBDOMAIN_NPM>.<DOMAIN_NAME>` -> A -> `NAS_IP`
   - app hostnames -> CNAME -> `<SUBDOMAIN_NPM>.<DOMAIN_NAME>`
2. A-record model (manual fallback):
   - each app hostname -> A -> `NAS_IP`

Both models work with this stack because NPM receives traffic on `NAS_IP:80/443` and routes by hostname.

Why this helps:

- Local clients stay local (faster, no hairpin dependency).
- No public exposure is required just to use HTTPS certificates on LAN.

Important scope note:

- This pattern is for internal/LAN (and VPN) access.
- If you want public internet access from anywhere, then add public DNS records and proper router/firewall rules.

## 15. Nginx Proxy Manager

1. Access: `http://NAS_IP:81` (NPM admin port is fixed to `81` in this stack).
2. Change default admin credentials immediately.
3. Choose one setup path below and follow only that path.

### 15A) Option 1 - Script-driven setup (recommended)

Use this when you want both Pi-hole DNS and NPM proxy hosts created automatically.

Step 1: Create Pi-hole DNS entries (UI-visible, via Pi-hole API):

```bash
cd /volume2/docker
bash scripts/ops/pihole-dns-setup.sh \
   --nas-ip NAS_IP \
   --pihole-password 'PIHOLE_PASSWORD' \
   --apply
```

Step 2: Create your wildcard certificate in NPM first (Section 15B), then note cert id.

Step 3: Run bulk setup (CNAME model):

```bash
cd /volume2/docker
bash scripts/ops/add-all-proxy-dns-hosts.sh \
   --dns-target NAS_IP \
   --npm-subdomain npm \
   --npm-email NPM_ADMIN_EMAIL \
   --npm-password 'NPM_ADMIN_PASSWORD' \
   --npm-cert-id 1 \
   --update-existing \
   --apply
```

What this script does:

- NPM proxy hosts:
  - Creates all standard app hosts for this compose layout
   - Sets WebSocket support off by default, and on only for Home Assistant (`ha`)

Tip:

- Run once without `--apply` first to preview.
- Use `PIHOLE_PASSWORD` from `.secrets.env`.
- If hosts already exist, add `--update-existing` to force the script to apply current mapping/SSL/websocket settings.

### 15B) Option 2 - Manual setup

Use this if you want to add DNS and proxy hosts by hand.

#### 15B.1) Let's Encrypt certificate setup (Cloudflare)

Use this section if you use Cloudflare for your domain and want trusted HTTPS with the simplest supported path.

1. In Cloudflare dashboard, open your homelab domain.
2. Go to `My Profile` -> `API Tokens` -> `Create Token`.
3. Choose the `Edit zone DNS` template.
4. Limit it to your domain only.
5. Create the token and copy it.
6. In NPM, go to `SSL Certificates` -> `Add SSL Certificate` -> `Let's Encrypt`.
7. Fill in:
   - Domain Names: `*.DOMAIN_NAME` and `DOMAIN_NAME` (replace `DOMAIN_NAME` with your real domain)
   - Email Address: your real email
   - Enable terms checkbox
   - Use DNS Challenge: enabled
   - DNS Provider: Cloudflare
   - Credentials File Content:

```text
dns_cloudflare_api_token = YOUR_CLOUDFLARE_API_TOKEN
```

8. Save and wait for certificate issuance.
9. In Pi-hole Local DNS, map each service hostname to `NAS_IP`.

Notes:

- Router port forwarding for 80/443 is not required for DNS-01 certificate issuance.
- Public A records to your WAN IP are not required for local-only or Tailscale-only usage.
- A wildcard certificate is the simplest choice for this stack because it covers all your app subdomains.
- Nested wildcard groups need their own entries. Example: `*.<DOMAIN_NAME>` does not cover `sonarr.download.<DOMAIN_NAME>`; for that, also add `*.download.<DOMAIN_NAME>`.
- The helper scripts create DNS records and NPM proxy hosts only. Certificate creation is still done manually in NPM, which is the preferred path for now.

Certificate planning examples:

| Hostname style you use | Add these certificate names in NPM |
| --- | --- |
| Flat hosts only (example `jellyfin.<DOMAIN_NAME>`) | `*.<DOMAIN_NAME>`, `<DOMAIN_NAME>` |
| Download group (example `sonarr.download.<DOMAIN_NAME>`) | `*.download.<DOMAIN_NAME>`, `download.<DOMAIN_NAME>` |
| Media group (example `jellyfin.media.<DOMAIN_NAME>`) | `*.media.<DOMAIN_NAME>`, `media.<DOMAIN_NAME>` |
| Admin group (example `homepage.admin.<DOMAIN_NAME>`) | `*.admin.<DOMAIN_NAME>`, `admin.<DOMAIN_NAME>` |

Tip: you can include multiple groups in one certificate. Add each wildcard/root pair you actually use.

If issuance fails:

- Confirm the token can edit DNS for the correct Cloudflare zone.
- Confirm the credential text is exactly `dns_cloudflare_api_token = YOUR_TOKEN`.
- Confirm you selected DNS Challenge, not HTTP Challenge.

#### 15B.2) Add Pi-hole Local DNS entries manually

In Pi-hole: Local DNS -> DNS Records, add entries like this.

| Hostname | Target in Pi-hole | Why |
| --- | --- | --- |
| `<SUBDOMAIN_JELLYFIN>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to Jellyfin |
| `<SUBDOMAIN_SONARR>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to Sonarr |
| `<SUBDOMAIN_RADARR>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to Radarr |
| `<SUBDOMAIN_PROWLARR>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to Prowlarr |
| `<SUBDOMAIN_QBITTORRENT>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to qBittorrent |
| `<SUBDOMAIN_SABNZBD>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to SABnzbd |
| `<SUBDOMAIN_OVERSEERR>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to Overseerr |
| `<SUBDOMAIN_BAZARR>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to Bazarr |
| `<SUBDOMAIN_IMMICH>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to Immich |
| `<SUBDOMAIN_HOMEPAGE>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to Homepage |
| `<SUBDOMAIN_PORTAINER>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to Portainer |
| `<SUBDOMAIN_DUPLICATI>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to Duplicati |
| `<SUBDOMAIN_UPTIME>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to Uptime Kuma |
| `<SUBDOMAIN_HOMEASSISTANT>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to Home Assistant |
| `<SUBDOMAIN_PIHOLE>.<DOMAIN_NAME>` | `NAS_IP` | Routed by NPM to Pi-hole for trusted HTTPS |

#### 15B.3) Add NPM proxy hosts manually

1. Go to Hosts -> Proxy Hosts -> Add Proxy Host.
2. For each app, set Domain Names, Scheme, Forward Hostname/IP, and Forward Port.
3. In the SSL tab, choose your Let's Encrypt certificate, enable Force SSL, and save.
4. Repeat for each hostname in the table below.

Important HTTPS note:

- Public access should be `https://your-hostname`.
- In NPM, `Scheme` is usually `http` because traffic from NPM to internal containers is local/plain HTTP.
- NPM terminates TLS at the proxy using your Let's Encrypt certificate.
- Only use `https` as Forward Scheme if the backend container itself is configured for HTTPS.

### 15C) Real domain proxy hosts table (source of truth)

Use these values when creating NPM proxy hosts.

| Public hostname (use HTTPS) | Forward Scheme in NPM | Forward hostname/IP | Forward port | Notes |
| --- | --- | --- | --- | --- |
| `<SUBDOMAIN_JELLYFIN>.<DOMAIN_NAME>` | `http` | `jellyfin` | `8096` | WebSocket disabled by default |
| `<SUBDOMAIN_SONARR>.<DOMAIN_NAME>` | `http` | `gluetun` | `8989` | VPN-routed app |
| `<SUBDOMAIN_RADARR>.<DOMAIN_NAME>` | `http` | `gluetun` | `7878` | VPN-routed app |
| `<SUBDOMAIN_PROWLARR>.<DOMAIN_NAME>` | `http` | `gluetun` | `9696` | VPN-routed app |
| `<SUBDOMAIN_QBITTORRENT>.<DOMAIN_NAME>` | `http` | `gluetun` | `8085` | VPN-routed app |
| `<SUBDOMAIN_SABNZBD>.<DOMAIN_NAME>` | `http` | `gluetun` | `8080` | VPN-routed app |
| `<SUBDOMAIN_OVERSEERR>.<DOMAIN_NAME>` | `http` | `seerr` | `5055` |  |
| `<SUBDOMAIN_BAZARR>.<DOMAIN_NAME>` | `http` | `bazarr` | `6767` |  |
| `<SUBDOMAIN_IMMICH>.<DOMAIN_NAME>` | `http` | `immich-server` | `2283` | WebSocket disabled by default |
| `<SUBDOMAIN_HOMEPAGE>.<DOMAIN_NAME>` | `http` | `homepage` | `3000` |  |
| `<SUBDOMAIN_PORTAINER>.<DOMAIN_NAME>` | `http` | `portainer` | `9000` |  |
| `<SUBDOMAIN_DUPLICATI>.<DOMAIN_NAME>` | `http` | `duplicati` | `8200` |  |
| `<SUBDOMAIN_UPTIME>.<DOMAIN_NAME>` | `http` | `uptime-kuma` | `3001` |  |
| `<SUBDOMAIN_HOMEASSISTANT>.<DOMAIN_NAME>` | `http` | `NAS_IP` | `8123` | Home Assistant host mode |
| `<SUBDOMAIN_PIHOLE>.<DOMAIN_NAME>` | `http` | `pihole` | `80` | Open as `https://<SUBDOMAIN_PIHOLE>.<DOMAIN_NAME>/admin` |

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
   - duplicati:8200
   - uptime-kuma:3001
- Keep WebSocket support disabled by default.
- Enable WebSocket only for Home Assistant (`<SUBDOMAIN_HOMEASSISTANT>.<DOMAIN_NAME>`) to match the helper scripts.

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

### Duplicati

1. Access through NPM proxy host (container internal port is `8200`; direct host port is not published).
2. Before first start, ensure `.secrets.env` includes `DUPLICATI_SETTINGS_ENCRYPTION_KEY` (any long random string).
3. If Duplicati shows `Missing encryption key`, add/update `DUPLICATI_SETTINGS_ENCRYPTION_KEY` and recreate only Duplicati:

```bash
bash scripts/ops/safe-recreate-container.sh duplicati
```

4. Create backup job:
   - Source: config root mount (/source in container)
   - Destination: /backups or remote target
5. Enable encryption and schedule nightly backups.

### Uptime Kuma

1. Access through NPM proxy host (container internal port is `3001`; direct host port is not published).
2. Add HTTP/DNS/TCP monitors for core services.
3. Add notifications (Discord, Telegram, email, etc.).

### Home Assistant

1. Access: `http://NAS_IP:8123` (host-network service; fixed port in this stack).
2. Complete onboarding and create user.
3. If behind NPM, configure trusted proxies using this helper:

```bash
cd /volume2/docker
bash scripts/ops/fix-homeassistant-proxy.sh --config-file /volume2/docker/config/homeassistant/configuration.yaml --proxies 172.20.0.11 --restart
```

4. If you use a different NPM IP/subnet in the proxy network, pass that value instead of `172.20.0.11`.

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
