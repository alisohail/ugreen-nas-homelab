# SABnzbd Extended Setup Guide

Return to [APP-CONFIG.md](APP-CONFIG.md).

This is an optional advanced guide for SABnzbd hardening and stability tuning.

If your basic SABnzbd setup already works, you can skip this page.


---

## Table of Contents

1. [Before You Start](#1-before-you-start)
2. [Core Folder and API Checks](#2-core-folder-and-api-checks)
3. [TRaSH-Style Hardening Settings](#3-trash-style-hardening-settings)
4. [Hostname Whitelist and Local Ranges](#4-hostname-whitelist-and-local-ranges)
5. [Safe Restart and Validation](#5-safe-restart-and-validation)
6. [Common Problems](#6-common-problems)
7. [Credit](#7-credit)


---

## 1. Before You Start

In this stack, SABnzbd runs behind Gluetun and is normally reached through NPM.

Key values come from `.env`:

- `SABNZBD_HOST_WHITELIST`
- `LAN_SUBNET`
- `PROXY_SUBNET`
- `SUBDOMAIN_SABNZBD`
- `DOMAIN_NAME`

Useful config path in this stack:

- `${SSD_VOLUME_ROOT}${CONFIG_ROOT}/media/sabnzbd/sabnzbd.ini`

If SABnzbd starts rejecting requests after domain changes, use the helper script shown later in this guide.


---

## 2. Core Folder and API Checks

In SABnzbd UI, confirm these basics first:

1. Config -> Folders
2. Temporary Download Folder: `/data/usenet/incomplete`
3. Completed Download Folder: `/data/usenet/complete`
4. Config -> General: copy your API key

Why this matters:

- Sonarr and Radarr rely on stable absolute `/data/...` paths.
- Wrong folders or relative paths can break imports.


---

## 3. TRaSH-Style Hardening Settings

These settings are based on common TRaSH guidance and adapted for this stack.

### Config -> Sorting

Set all sorting options off:

- Enable TV Sorting: Off
- Enable Movie Sorting: Off
- Enable Date Sorting: Off

Reason:

- Sonarr and Radarr should control final organization, not SABnzbd.

### Config -> Switches

Recommended values:

- Propagation delay: `5` minutes
- Check result of unpacking: On
- Deobfuscate final filenames: On

### Config -> Special

Set unwanted extensions blacklist using the TRaSH list:

- Reference: https://trash-guides.info/Downloaders/SABnzbd/Basic-Setup/#unwanted-extensions


---

## 4. Hostname Whitelist and Local Ranges

If you use reverse proxy and local DNS, this section prevents "Hostname verification failed" errors.

### Recommended method (script)

Run:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/fix-sabnzbd-hostname.sh --restart
```

What it updates:

- `host_whitelist` in `sabnzbd.ini`
- `local_ranges` in `sabnzbd.ini`

Defaults are read from `.env`:

- host whitelist: `SABNZBD_HOST_WHITELIST` or `SUBDOMAIN_SABNZBD.DOMAIN_NAME`
- local ranges: `LAN_SUBNET` and `PROXY_SUBNET`

### Manual method (UI)

In SABnzbd:

1. Config -> Special
2. Set `host_whitelist` to your SABnzbd hostname(s)
3. Set `local_ranges` to your LAN + Docker proxy subnet
4. Save and restart SABnzbd

Example values:

- `host_whitelist`: `sabnzbd.download.domain.com`
- `local_ranges`: `192.168.68.0/22,172.20.0.0/24`


---

## 5. Safe Restart and Validation

Restart only SABnzbd:

```bash
cd /volume1/docker/docker-compose
bash scripts/docker-compose-restart.sh sabnzbd
```

Then verify from inside stack:

1. SABnzbd opens through your NPM hostname
2. Sonarr test connection to SABnzbd succeeds
3. Radarr test connection to SABnzbd succeeds
4. New NZB job downloads and imports correctly


---

## 6. Common Problems

### Error: Hostname verification failed

Run:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/fix-sabnzbd-hostname.sh --restart
```

If needed, set subnet manually:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/fix-sabnzbd-hostname.sh --local-ranges 192.168.68.0/22 --restart
```

### Sonarr/Radarr cannot import files

Check:

- SABnzbd folders still point to `/data/usenet/...`
- Sonarr/Radarr root folders point to `/data/media/...`
- No relative paths are used

### SABnzbd reachable locally but not through hostname

Check:

- DNS record exists for your SABnzbd hostname
- NPM proxy host forwards to `gluetun:8080`
- `SABNZBD_HOST_WHITELIST` matches your hostname


---

## 7. Credit

This extended guide is adapted to this repository's variables and scripts, with hardening references from:

- https://github.com/Pharkie/ultimate-arr-stack/blob/main/docs/APP-CONFIG-ADVANCED.md#sabnzbd-hardening-trash-recommended
