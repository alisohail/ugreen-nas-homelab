# qBittorrent Extended Setup Guide

Return to [APP-CONFIG.md](APP-CONFIG.md).

This is an optional advanced guide for qBittorrent tuning and safer local access behavior.

If your basic qBittorrent setup already works, you can skip this page.


---

## Table of Contents

1. [Before You Start](#1-before-you-start)
2. [Core Download Path Checks](#2-core-download-path-checks)
3. [TRaSH-Style qBittorrent Tuning](#3-trash-style-qbittorrent-tuning)
4. [Auth Bypass for Local Networks](#4-auth-bypass-for-local-networks)
5. [Optional: Enable VueTorrent](#5-optional-enable-vuetorrent)
6. [VPN Validation](#6-vpn-validation)
7. [Common Problems](#7-common-problems)
8. [Credit](#8-credit)


---

## 1. Before You Start

In this stack, qBittorrent runs behind Gluetun and is not meant to be exposed directly to the public internet.

Key values from `.env` that matter here:

- `SUBDOMAIN_QBITTORRENT`
- `DOMAIN_NAME`
- `LAN_SUBNET`
- `PROXY_SUBNET`
- `TORRENT_PORT`

Important behavior in this stack:

- qBittorrent shares Gluetun's network namespace
- Sonarr and Radarr reach qBittorrent internally on `localhost:8085`
- normal browser access should be through your NPM hostname


---

## 2. Core Download Path Checks

Before tuning, confirm the basics in qBittorrent UI.

1. Tools -> Options -> Downloads
2. Default Torrent Management Mode: `Automatic`
3. Categories should point to:
   - `tv` -> `/data/torrents/tv`
   - `movies` -> `/data/torrents/movies`

Why this matters:

- These paths match Sonarr and Radarr expectations.
- Wrong categories or paths will break import flow.


---

## 3. TRaSH-Style qBittorrent Tuning

These settings are adapted from common TRaSH recommendations for a NAS download stack.

### Tools -> Options -> Connection

Set:

- Enable UPnP / NAT-PMP: Off

Reason:

- qBittorrent is already behind Gluetun, so automatic port forwarding at the router is not needed here.

### Tools -> Options -> Speed

Set:

- Apply rate limit to µTP protocol: On
- Apply rate limit to peers on LAN: On

### Tools -> Options -> BitTorrent

Set:

- Encryption mode: `Allow encryption`
- Seeding Limits -> When inactive for: `30` minutes -> `Stop torrent`

Reason:

- This helps Sonarr and Radarr identify stalled downloads and move on to alternatives.

### Tools -> Options -> Speed -> Queue

Set:

- Maximum active downloads: `5`
- Maximum active uploads: `5`
- Maximum active torrents: `10`

Reason:

- This reduces overload on the NAS when many torrents are present.


---

## 4. Auth Bypass for Local Networks

This helps avoid WebUI lockouts or repeated failed-login problems from internal apps and scripts.

In qBittorrent:

1. Tools -> Options -> Web UI -> Authentication
2. Enable `Bypass authentication for clients on localhost`
3. Enable `Bypass authentication for clients in whitelisted IP subnets`
4. Set whitelisted subnets to:

```text
172.20.0.0/24, 192.168.68.0/22, 127.0.0.0/8
```

Replace `192.168.68.0/22` if your real `LAN_SUBNET` is different.

What these mean in this stack:

- `172.20.0.0/24` -> your proxy Docker network (`PROXY_SUBNET`)
- `192.168.68.0/22` -> your LAN (`LAN_SUBNET`)
- `127.0.0.0/8` -> localhost

Why this is normally safe here:

- qBittorrent is behind the VPN namespace and not directly exposed on the internet in this setup.
- These subnets are internal only.


---

## 5. Optional: Enable VueTorrent

If you want a better mobile-friendly UI:

1. Tools -> Options -> Web UI
2. Enable `Use alternative WebUI`
3. Set path to:

```text
/vuetorrent
```

This stack includes VueTorrent support in the image path expected by linuxserver qBittorrent builds.


---

## 6. VPN Validation

After changing qBittorrent settings, verify it is still exiting through Gluetun.

Run:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/vpn-leak-test.sh
```

Pass means:

- qBittorrent is still routed through Gluetun
- qBittorrent public IP does not match your NAS host public IP


---

## 7. Common Problems

### qBittorrent WebUI says Unauthorized

Run:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/fix-qbittorrent-webui.sh --restart
```

This applies the known WebUI host-header fix safely.

### Sonarr or Radarr cannot connect

Check these values in the apps:

- Host: `localhost`
- Port: `8085`

That is correct in this stack because they share Gluetun's network namespace.

### Browser can open qBittorrent, but mobile experience is poor

Enable VueTorrent from the optional section above.

### Torrent traffic is working but NAS becomes sluggish

Reduce concurrency further:

- Maximum active downloads: `3`
- Maximum active uploads: `3`
- Maximum active torrents: `6`


---

## 8. Credit

This extended guide is adapted to this repository's compose layout and helper scripts, with tuning references from:

- https://github.com/Pharkie/ultimate-arr-stack/blob/main/docs/APP-CONFIG-ADVANCED.md#qbittorrent-tuning-trash-recommended
