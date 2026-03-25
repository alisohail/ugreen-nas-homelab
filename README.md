# 🏠 Production Homelab Setup

<p align="center">
  <img src="https://img.shields.io/badge/Docker-Ready-blue?logo=docker">
  <img src="https://img.shields.io/badge/Status-Production%20Ready-success">
  <img src="https://img.shields.io/badge/Security-HTTPS%20%2B%20VPN-green">
  <img src="https://img.shields.io/badge/Zero-Exposed%20Ports-red">
</p>

<p align="center">
  <b>Fully automated, secure, production-grade homelab with Docker</b>
</p>

---

## 📑 Table of Contents

* [🚀 Overview](#-overview)
* [🧠 Architecture](#-architecture)
* [📦 Stack](#-stack-includes)
* [📡 Network Plan](#-network-plan)
* [📂 Setup](#-folder-setup)
* [🌐 macvlan](#-create-macvlan-network)
* [⚙️ Environment](#️-environment-file)
* [📦 Docker Compose](#-docker-compose)
* [🚀 Start Services](#-start-services)
* [🌍 Reverse Proxy](#-nginx-proxy-manager)
* [✅ Final Result](#-final-result)

---

## 🚀 Overview

This setup gives you:

* 🔒 **Zero exposed ports**
* 🌍 **Full HTTPS (Cloudflare + NPM)**
* 🔐 **VPN-isolated downloads**
* 🌐 **Remote access via Tailscale**
* 📊 **Monitoring + backups**
* 🧱 **Clean Docker architecture**

---

## 🧠 Architecture

```mermaid
flowchart TD

    %% Entry Points
    A[Devices: Inside Home Network]
    B[Devices: Outside Home Network]

    %% Remote Access
    B --> C[Tailscale VPN]

    %% Unified LAN Layer
    A --> D[LAN Network]
    C --> D

    %% DNS Layer
    D --> E[Pi-hole DNS]

    %% Reverse Proxy
    E --> F[Nginx Proxy Manager]

    %% Applications
    F --> G[Jellyfin]
    F --> H[Immich]
    F --> I[Homepage]
    F --> J[Portainer]
    F --> K[Uptime Kuma]

    %% Media + VPN Stack
    G --> L[Media Storage]
    L --> M[Gluetun VPN]

    M --> N[Sonarr]
    M --> O[Radarr]
    M --> P[qBittorrent]
    M --> Q[SABnzbd]


```

---

## 📦 Stack Includes

| Category  | Services                                     |
| --------- | -------------------------------------------- |
| Core      | Pi-hole, NPM, Tailscale, Portainer, Homepage |
| Media     | Jellyfin, Sonarr, Radarr, Prowlarr           |
| Downloads | qBittorrent, SABnzbd (VPN)                   |
| Photos    | Immich (Postgres + Redis)                    |
| Utilities | Uptime Kuma, FileBrowser, Duplicati, Dozzle  |

---

## 📡 Network Plan

| Component | IP             |
| --------- | -------------- |
| Gateway   | 192.168.68.1   |
| NAS       | 192.168.68.100 |
| NPM       | 192.168.68.199 |
| Pi-hole   | 192.168.68.200 |
| macvlan   | 192.168.68.250 |

Interface: `eth1`

---

## 📂 Folder Setup

```bash
mkdir -p /volume1/docker-media/data/downloads/{completed,incomplete}
mkdir -p /volume1/docker-media/data/media/{movies,tv}
mkdir -p /volume1/photos

mkdir -p /volume2/docker/{pihole,npm,media,portainer,tailscale,homepage,duplicati,homeassistant,filebrowser,uptime-kuma,dozzle}
mkdir -p /volume2/docker/pihole/{etc-pihole,etc-dnsmasq.d}

mkdir -p /volume2/docker/media/{gluetun,qbittorrent,sabnzbd,sonarr,radarr,prowlarr,bazarr,jellyfin/config,jellyfin/cache,seerr,recyclarr}
mkdir -p /volume2/docker/media/immich/{upload,postgres,redis}
mkdir -p /volume2/docker/media/flaresolverr

mkdir -p /volume1/docker-backup

mkdir -p /volume2/docker/stack/homelab
cd /volume2/docker/stack/homelab
```

---

## 🌐 Create macvlan Network

```bash
docker network create -d macvlan \
  --subnet=192.168.68.0/24 \
  --gateway=192.168.68.1 \
  -o parent=eth1 \
  macvlan_lan
```

---

## 🔧 Fix Host ↔ macvlan

```bash
nano /usr/local/bin/macvlan.sh
```

```bash
#!/bin/sh

ip link show macvlan0 || ip link add macvlan0 link eth1 type macvlan mode bridge
ip addr show macvlan0 | grep 192.168.68.250 || ip addr add 192.168.68.250/24 dev macvlan0
ip link set macvlan0 up
```

```bash
chmod +x /usr/local/bin/macvlan.sh
/usr/local/bin/macvlan.sh
```

---

## ⚙️ Environment File

```bash
nano .env
```

```env
TZ=America/Toronto
PUID=1000
PGID=1000

DOMAIN=mydomain.com
CF_DNS_API_TOKEN=YOUR_CF_TOKEN

TS_AUTHKEY=tskey-xxxx
TS_HOSTNAME=nas-homelab

NPM_IP=192.168.68.199
PIHOLE_IP=192.168.68.200

CONFIG_ROOT=/volume2/docker

MEDIA_DOWNLOADS=/volume1/docker-media/data/downloads
MEDIA_MOVIES=/volume1/docker-media/data/media/movies
MEDIA_TV=/volume1/docker-media/data/media/tv
PHOTOS_ROOT=/volume1/photos
BACKUP_ROOT=/volume1/docker-backup

PIHOLE_PASSWORD=strongpassword

IMMICH_DB_USER=immich
IMMICH_DB_PASSWORD=strongpassword
IMMICH_DB_NAME=immich
IMMICH_DB_PORT=5432
```

---

## 📦 Docker Compose

```bash
nano docker-compose.yml
```

👉 Paste your full compose file

---

## 🚀 Start Services

```bash
docker compose --profile core up -d
```

```bash
docker exec -it tailscale tailscale up \
  --authkey=${TS_AUTHKEY} \
  --hostname=${TS_HOSTNAME} \
  --advertise-routes=192.168.68.0/22 \
  --accept-routes \
  --accept-dns \
  --reset
```

```bash
docker compose --profile media up -d
docker compose --profile utility up -d
```

---

## 🌍 Nginx Proxy Manager

Access:

```
http://192.168.68.199:81
```

Default:

```
admin@example.com
changeme
```

---

## 🔁 Proxy Routing

### VPN Apps

```
sonarr → gluetun:8989
radarr → gluetun:7878
prowlarr → gluetun:9696
sabnzbd → gluetun:8080
qbittorrent → gluetun:8080
```

### Apps

```
jellyfin → jellyfin:8096
immich → immich-server:2283
homepage → homepage:3000
portainer → portainer:9000
uptime → uptime-kuma:3001
```

---

## ✅ Final Result

* 🔒 Zero exposed ports
* 🌍 HTTPS everywhere
* 🔐 VPN-protected downloads
* 🌐 Remote access working
* 📊 Monitoring + backups

---

## 🧱 Future Improvements

* 🔒 Add Fail2Ban + headers
* ⚡ Enable GPU acceleration
* 📊 Add Grafana + Prometheus
* 📦 Automated backups to cloud

---

<p align="center">
  <b>💪 Your homelab is now production-ready</b>
</p>
