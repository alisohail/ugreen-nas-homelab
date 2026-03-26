# 🏠 UGREEN NAS Homelab

<p align="center">
  <img src="https://img.shields.io/badge/Docker-Ready-blue?logo=docker">
  <img src="https://img.shields.io/badge/Status-Production%20Ready-success">
  <img src="https://img.shields.io/badge/Security-HTTPS%20%2B%20VPN-green">
  <img src="https://img.shields.io/badge/Platform-UGREEN%20UGO-orange">
</p>

<p align="center">
  <b>Step-by-step homelab setup guide for UGREEN NAS (UGO environment)</b>
</p>

---

## 📑 Table of Contents

1. [Overview](#-overview)
2. [What's Included](#-whats-included)
3. [Network Architecture](#-network-architecture)
4. [Prerequisites](#-prerequisites)
5. [Step 1 — SSH into your NAS](#step-1--ssh-into-your-nas)
6. [Step 2 — Find your NIC name](#step-2--find-your-nic-name)
7. [Step 3 — Upload files to the NAS](#step-3--upload-files-to-the-nas)
8. [Step 4 — Configure your .env file](#step-4--configure-your-env-file)
9. [Step 5 — Install the macvlan bridge](#step-5--install-the-macvlan-bridge)
10. [Step 6 — Start your stacks](#step-6--start-your-stacks)
11. [Step 7 — Pi-hole setup](#step-7--pi-hole-setup)
12. [Step 8 — Nginx Proxy Manager setup](#step-8--nginx-proxy-manager-setup)
13. [Step 9 — Tailscale setup](#step-9--tailscale-setup)
14. [Step 10 — Uptime Kuma monitors](#step-10--uptime-kuma-monitors)
15. [Managing your stacks](#-managing-your-stacks)
    - [Updating the .env file](#updating-the-env-file)
16. [Service access reference](#-service-access-reference)
17. [Troubleshooting](#troubleshooting)

---

## 🚀 Overview

This is a self-hosted homelab designed for UGREEN NAS running the UGO environment. It gives you:

- 🌐 **DNS-level ad blocking** via Pi-hole (on its own LAN IP via macvlan)
- 🔒 **HTTPS reverse proxy** via Nginx Proxy Manager
- 🛡️ **VPN-tunnelled downloads** via Gluetun (all torrent/usenet traffic goes through VPN)
- 📡 **Remote access** via Tailscale (no port forwarding needed)
- 🎬 **Media server** via Jellyfin + the full ARR stack (Sonarr, Radarr, Prowlarr)
- 📷 **Photo library** via Immich
- 🏠 **Home automation** via Home Assistant
- 📊 **Monitoring & backups** via Uptime Kuma, Dozzle, Duplicati

---

## 📦 What's Included

| Profile | Services |
|---------|----------|
| **core** | Pi-hole, Nginx Proxy Manager, Tailscale, Portainer, Watchtower, Homepage, Deunhealth |
| **media** | Gluetun (VPN), qBittorrent, SABnzbd, Sonarr, Radarr, Prowlarr, Bazarr, Flaresolverr, Jellyfin, Overseerr, Recyclarr |
| **photo** | Immich (server + machine learning + Postgres + Redis) |
| **utility** | Home Assistant, Dozzle, Duplicati, Uptime Kuma |

---

## 🌐 Network Architecture

```
Your LAN (192.168.68.0/24)
├── Router/Gateway          192.168.68.1
├── UGREEN NAS              192.168.68.x  (assigned by router)
│   └── macvlan-host bridge 192.168.68.239  ← lets host reach Pi-hole
└── Pi-hole                 192.168.68.241  ← real LAN IP via macvlan

Docker bridge networks (internal only):
├── proxy     172.20.0.0/24  ← most containers + Pi-hole (dual-homed)
├── internal  172.21.0.0/24  ← Immich database (isolated)
└── vpn       172.22.0.0/24  ← Gluetun + VPN traffic
```

> **Why macvlan for Pi-hole?**
> Port 53 (DNS) is already used by the UGREEN UGO OS and cannot be disabled.
> macvlan gives Pi-hole its own unique LAN IP so it can bind port 53 freely.
> The `macvlan-host` bridge interface is what allows the NAS itself to still reach Pi-hole.
> Pi-hole is also attached to the `proxy` bridge network so Docker containers reach it directly without going through the LAN.

---

## ✅ Prerequisites

Before starting, make sure you have:

- [ ] UGREEN NAS with UGO environment set up
- [ ] At least 2 volumes: **volume1** (HDD — media storage) and **volume2** (SSD — config/docker)
- [ ] Docker installed via UGREEN App Center
- [ ] SSH enabled on the NAS (UGREEN Control Panel → System → SSH)
- [ ] A VPN subscription (for Gluetun — OpenVPN or WireGuard)
- [ ] A Tailscale account (free) — https://tailscale.com
- [ ] A domain name (optional, for HTTPS — Cloudflare recommended)
- [ ] An SSH client: Terminal (Mac/Linux) or PuTTY/Windows Terminal (Windows)
- [ ] An SFTP client to upload files: FileZilla or Cyberduck

---

## Step 1 — SSH into your NAS

Find your NAS IP in your router's admin panel, then connect:

```bash
ssh root@192.168.68.x
```

> Replace `192.168.68.x` with your NAS's actual IP address. Default port is 22.

---

## Step 2 — Find your NIC name

Pi-hole's macvlan needs to know your physical network interface name.

```bash
ip link show
```

Look for an interface that is `UP` and has your network traffic. Common names on UGREEN:
- `eth0`
- `enp3s0`
- `enp2s0`

Note it down — you'll need it in the `.env` file as `LAN_PARENT`.

---

## Step 3 — Upload files to the NAS

Using FileZilla or Cyberduck, connect via SFTP to your NAS and upload the following files to:

```
/volume2/docker/
```

Files to upload:
```
ugreen-nas-compose-v2.yml
.env                          ← rename .env_v2 to .env first
docker-macvlan-init.sh
docker-macvlan-uninstall.sh
docker-compose-up.sh
docker-compose-restart.sh
```

Then SSH in and make the scripts executable:

```bash
chmod +x /volume2/docker/*.sh
```

---

## Step 4 — Configure your .env file

```bash
nano /volume2/docker/.env
```

---

### 🌐 Understanding the network settings

This is the part most people get wrong. Take 5 minutes to read this before editing.

**First, find out what subnet your home network uses.**

On the NAS over SSH:
```bash
ip route show default
# Example output: default via 192.168.68.1 dev eth0
#                                ^^^^^^^^^^^^^ this is your gateway
```

```bash
ip addr show eth0
# Example output: inet 192.168.68.100/24
#                      ^^^^^^^^^^^^^^^^ this is your NAS IP and subnet
```

Your subnet is everything before the last number. If your NAS is `192.168.68.100`, your subnet is `192.168.68.0/24`.

> **Common home network subnets:**
> - `192.168.1.0/24` — gateway `192.168.1.1`
> - `192.168.0.0/24` — gateway `192.168.0.1`
> - `192.168.68.0/24` — gateway `192.168.68.1` (UGREEN default)
> - `10.0.0.0/24` — gateway `10.0.0.1`

---

**Network settings in `.env` explained:**

```env
##############################
# DOCKER BRIDGE NETWORKS
# These are internal Docker-only networks.
# You can leave these as default UNLESS they clash with your home subnet.
# If your home network is 172.20.x.x, change these to something else.
##############################
PROXY_SUBNET=172.20.0.0/24      # Internal — containers talk to each other here
INTERNAL_SUBNET=172.21.0.0/24   # Internal — Immich DB isolated network
VPN_SUBNET=172.22.0.0/24        # Internal — Gluetun VPN network

##############################
# MACVLAN — This is where you must use YOUR actual home network values
##############################

# Your physical NIC name (from Step 2)
LAN_PARENT=eth0

# Your home network subnet (from ip route / ip addr above)
MACVLAN_SUBNET=192.168.68.0/24

# Your router/gateway IP
MACVLAN_GATEWAY=192.168.68.1

# A small block of IPs to reserve for macvlan containers.
# These IPs must be:
#   ✅ Inside your home subnet (e.g. 192.168.68.x)
#   ✅ Outside your router's DHCP range (so your router never assigns them)
#   ✅ Not already in use by any device
# /28 = 16 addresses (.240 to .255), /29 = 8 addresses (.240 to .247)
# Check your router's DHCP range — usually starts at .100 or .2 and ends at .200 or .150.
# The .240-.255 range is almost always safe to use.
# ⚠️ Also used by docker-macvlan-init.sh to add a host route — required by the init script.
MACVLAN_IP_RANGE=192.168.68.240/28

# Pi-hole's LAN IP — must be inside MACVLAN_IP_RANGE above
PIHOLE_MACVLAN_IP=192.168.68.241

# Host bridge IP — lets the NAS itself reach Pi-hole
# Must be in your home subnet but OUTSIDE MACVLAN_IP_RANGE
# (.240/28 = .240 to .255, so .239 is safe)
HOST_MACVLAN_IP=192.168.68.239

# Your full home subnet — used by Gluetun to allow LAN traffic through the VPN firewall
LAN_SUBNET=192.168.68.0/24
```

**How to find your router's DHCP range** (so you can pick safe IPs):
- Open your router admin panel (usually http://192.168.68.1)
- Look for DHCP settings — it will show something like "DHCP range: .100 to .200"
- Pick your `MACVLAN_IP_RANGE` outside that range — `.240/28` is safe on most home routers

**Example for a different home network (192.168.1.0/24):**
```env
LAN_PARENT=eth0
MACVLAN_SUBNET=192.168.1.0/24
MACVLAN_GATEWAY=192.168.1.1
MACVLAN_IP_RANGE=192.168.1.240/28
PIHOLE_MACVLAN_IP=192.168.1.241
HOST_MACVLAN_IP=192.168.1.239
LAN_SUBNET=192.168.1.0/24
```

---

**Required changes — go through these one by one:**

```env
# --- Your NIC name from Step 2 ---
LAN_PARENT=eth0

# --- Timezone ---
TZ=America/Toronto          # Change to your timezone

# --- Pi-hole ---
PIHOLE_PASSWORD=changeme    # Set a strong password

# --- Tailscale ---
TS_AUTHKEY=tskey-xxxx       # Get from: https://login.tailscale.com/admin/settings/keys

# --- VPN (for media downloads) ---
VPN_SERVICE_PROVIDER=yourvpn
VPN_TYPE=openvpn            # or wireguard
VPN_COUNTRIES=Canada
VPN_USER=your@email.com
VPN_PWD=yourpassword

# --- Immich database (change passwords) ---
IMMICH_DB_PASSWORD=immichpass
```

**Everything else can stay as default for a first install.**

> 💡 To get your Tailscale auth key: go to https://login.tailscale.com/admin/settings/keys → Generate auth key → tick "Reusable" and "Ephemeral" off, expiry 90 days.

---

## Step 5 — Install the macvlan bridge

This is a **one-time** step. It installs a systemd service that automatically creates the Pi-hole network bridge on every boot.

```bash
cd /volume2/docker
sudo bash docker-macvlan-init.sh --install
```

Expected output at the end:
```
● docker-macvlan-init.service - Create macvlan host bridge so the NAS can reach Pi-hole
     Loaded: loaded (/etc/systemd/system/docker-macvlan-init.service; enabled)
     Active: active (exited)
```

Verify the bridge was created:
```bash
ip addr show macvlan-host
# Should show: inet 192.168.68.239/32

ip route show dev macvlan-host
# Should show: 192.168.68.240/28
```

Check the status log at any time:
```bash
cat /volume2/docker/macvlan-status.log
```

---

## Step 6 — Start your stacks

Run the installer script — it will create all required folders and start your chosen containers:

```bash
cd /volume2/docker
sudo bash docker-compose-up.sh
```

You'll see a menu:

```
===============================
   Docker Stack Installer
===============================

  1) ARR Stack    (core + media)
  2) Photos       (core + photo)
  3) Utility      (core + utility)
  4) All          (core + media + photo + utility)

Enter choice [1-4]:
```

**Recommended for first install: choose `4` (All)**

Wait 2–3 minutes for all containers to start. You can watch progress with:
```bash
docker ps
```

All containers should eventually show `healthy` or `running`.

---

## Step 7 — Pi-hole setup

Pi-hole is your local DNS server. It blocks ads and provides local name resolution for your services — replacing the need to set A records at your domain registrar.

**Access Pi-hole:**
```
http://192.168.68.241/admin
```
Password: whatever you set as `PIHOLE_PASSWORD` in `.env`

---

### 7a — Point your router's DNS to Pi-hole

1. Log into your router admin panel (usually `http://192.168.68.1`)
2. Find DNS settings (usually under DHCP or LAN settings)
3. Set **Primary DNS** to: `192.168.68.241`
4. Set **Secondary DNS** to: `1.1.1.1` (fallback if Pi-hole is down)
5. Save and reboot router

After this, all devices on your network resolve DNS through Pi-hole automatically.

---

### 7b — Add local DNS records for all services

This is the key step that makes `jellyfin.domain.com` resolve to your NAS on your local network — **without touching any A record at your domain registrar**.

In Pi-hole admin → **Local DNS** → **DNS Records**, add one record per service, all pointing to your **NAS IP** (e.g. `192.168.68.100`):

| Subdomain | Points to |
|-----------|----------|
| `npm.domain.com` | NAS IP |
| `pihole.domain.com` | `192.168.68.241` (Pi-hole's own macvlan IP) |
| `portainer.domain.com` | NAS IP |
| `homepage.domain.com` | NAS IP |
| `jellyfin.domain.com` | NAS IP |
| `sonarr.domain.com` | NAS IP |
| `radarr.domain.com` | NAS IP |
| `prowlarr.domain.com` | NAS IP |
| `qbittorrent.domain.com` | NAS IP |
| `sabnzbd.domain.com` | NAS IP |
| `bazarr.domain.com` | NAS IP |
| `overseerr.domain.com` | NAS IP |
| `immich.domain.com` | NAS IP |
| `homeassistant.domain.com` | NAS IP |
| `dozzle.domain.com` | NAS IP |
| `duplicati.domain.com` | NAS IP |
| `uptime.domain.com` | NAS IP |

> Replace `domain.com` with your actual domain and `NAS IP` with your UGREEN NAS's LAN IP.

All these names resolve **only on your local network** via Pi-hole. Nothing is exposed to the internet — the registrar never knows these subdomains exist.

---

## Step 8 — Nginx Proxy Manager setup

NPM terminates HTTPS and forwards traffic to the correct container. Because we're using Pi-hole for local DNS, we need SSL certificates issued via **DNS challenge** (not HTTP challenge) — this works entirely offline without opening any ports to the internet.

**Access NPM:**
```
http://192.168.68.x:81
```

**Default login:**
```
Email:    admin@example.com
Password: changeme
```
> ⚠️ Change these immediately after first login.

---

### 8a — Get a Cloudflare API token

You need Cloudflare to manage your domain's DNS (even if you registered elsewhere) so NPM can complete the DNS-01 ACME challenge.

1. If not already on Cloudflare: log into your registrar, change the nameservers to Cloudflare's (e.g. `alina.ns.cloudflare.com`). This is a one-time change — you still own the domain at your registrar.
2. Go to https://dash.cloudflare.com/profile/api-tokens
3. Click **Create Token** → use the **Edit zone DNS** template
4. Set **Zone Resources** → Include → your domain
5. Create token and copy it — you'll use it in NPM

> You do **not** need to add any A or CNAME records in Cloudflare. The DNS challenge only requires Cloudflare to temporarily create TXT records during certificate issuance — NPM handles this automatically.

---

### 8b — Issue a wildcard SSL certificate

A single wildcard cert covers all subdomains (`*.domain.com`) so you only do this once.

1. In NPM → **SSL Certificates** → **Add SSL Certificate** → **Let's Encrypt**
2. Fill in:
   - Domain Names: `*.domain.com` and `domain.com` (add both)
   - Email: your email
   - Enable **DNS Challenge** ✅
   - DNS Provider: **Cloudflare**
   - Credentials file content:
     ```
     dns_cloudflare_api_token = YOUR_CLOUDFLARE_API_TOKEN
     ```
3. Agree to Let's Encrypt ToS → **Save**

NPM will create a temporary TXT record in Cloudflare, verify it, and issue the cert. Takes about 30 seconds.

---

### 8c — Add proxy hosts for all services

For each service below, go to **Proxy Hosts** → **Add Proxy Host** and fill in the details. Under the **SSL** tab, select the wildcard cert you just created and enable **Force SSL**.

> **Important:** Services running behind Gluetun (VPN) use `gluetun` as the forward hostname, not their own container name. Everything else uses the container name directly.

| Service | Domain | Forward Host | Port | Notes |
|---------|--------|-------------|------|-------|
| NPM Admin | `npm.domain.com` | `npm` | `81` | |
| Pi-hole | `pihole.domain.com` | `pihole` | `80` | |
| Portainer | `portainer.domain.com` | `portainer` | `9000` | |
| Homepage | `homepage.domain.com` | `homepage` | `3000` | |
| Jellyfin | `jellyfin.domain.com` | `jellyfin` | `8096` | Enable WebSockets |
| Overseerr | `overseerr.domain.com` | `seerr` | `5055` | |
| Sonarr | `sonarr.domain.com` | `gluetun` | `8989` | Behind VPN |
| Radarr | `radarr.domain.com` | `gluetun` | `7878` | Behind VPN |
| Prowlarr | `prowlarr.domain.com` | `gluetun` | `9696` | Behind VPN |
| qBittorrent | `qbittorrent.domain.com` | `gluetun` | `8085` | Behind VPN |
| SABnzbd | `sabnzbd.domain.com` | `gluetun` | `8080` | Behind VPN |
| Bazarr | `bazarr.domain.com` | `bazarr` | `6767` | |
| Immich | `immich.domain.com` | `immich-server` | `2283` | Enable WebSockets |
| Home Assistant | `homeassistant.domain.com` | `192.168.68.x` | `8123` | Use NAS IP (host mode) |
| Dozzle | `dozzle.domain.com` | `dozzle` | `8080` | |
| Duplicati | `duplicati.domain.com` | `duplicati` | `8200` | |
| Uptime Kuma | `uptime.domain.com` | `uptime-kuma` | `3001` | |

---

### 8d — Enable WebSockets for Jellyfin and Immich

WebSockets are required for both services. Without them:
- **Jellyfin**: playback sessions won't sync, the dashboard activity feed won't update in real time, and remote-control features break
- **Immich**: upload progress bars freeze (jumping from 0% to 100% only when the upload finishes), real-time job notifications don't work, and the live timeline view won't refresh

**Steps — do this for Jellyfin first, then repeat for Immich:**

1. In NPM → **Proxy Hosts** → find the entry → click **⋮** → **Edit**
2. On the **Details** tab, confirm the forward settings are correct:
   - Jellyfin: Forward Host `jellyfin`, Port `8096`
   - Immich: Forward Host `immich-server`, Port `2283`
3. Click the **Advanced** tab
4. Toggle **Websockets Support** → ✅ enabled
5. Click **Save**

> Behind the scenes, this toggle adds the following headers to the Nginx config:
> ```nginx
> proxy_set_header Upgrade $http_upgrade;
> proxy_set_header Connection "upgrade";
> proxy_http_version 1.1;
> ```
> If you have custom Nginx directives in the Advanced tab's config block, make sure none of them override `Upgrade`, `Connection`, or `proxy_http_version`.

**Verify WebSockets are active:**

_Jellyfin_ — open `https://jellyfin.domain.com`, press **F12** → **Network** tab → filter by **WS**. After logging in you should see a persistent WebSocket connection to `/socket`.

_Immich_ — open `https://immich.domain.com` and upload a photo. The progress bar should increment smoothly in real time. If it sits at 0% and jumps to 100% only when the upload finishes, the WebSocket connection is not being established — re-check the toggle was saved.

---

**For Home Assistant** — it requires a trusted proxy header. In HA config (`configuration.yaml`):
```yaml
http:
  use_x_forwarded_for: true
  trusted_proxies:
    - 172.20.0.0/24   # proxy bridge subnet
```

---

## Step 9 — Tailscale setup

Tailscale is already configured — the `TS_AUTHKEY` in your `.env` file activates it automatically when the container starts. No manual steps needed.

**Verify it connected:**
```bash
docker exec tailscale tailscale status
```

Your NAS will appear in the Tailscale admin panel at https://login.tailscale.com/admin/machines within a minute of starting the core profile.

**Remote access from outside your home:**

Install Tailscale on your phone/laptop (https://tailscale.com/download). Once connected to the Tailscale network, all your `domain.com` subdomains work remotely too — as long as you also configure Pi-hole as the DNS server in Tailscale:

In Tailscale admin → **DNS** → **Add nameserver** → **Custom** → `192.168.68.241` → enable **Override local DNS**.

This routes all DNS resolution through your Pi-hole even when you're away from home, making `jellyfin.domain.com` resolve correctly from anywhere on the Tailscale network.

---

## Step 10 — Uptime Kuma monitors

Uptime Kuma gives you a persistent status dashboard for all critical services. Access it at `https://uptime.domain.com` (or `http://<NAS-IP>:3001` before NPM is set up).

All monitors below are added via **Uptime Kuma → Add New Monitor**. Uptime Kuma runs on the `proxy` network so it can reach other containers by name.

---

### Pi-hole DNS

| Field | Value |
|-------|-------|
| Monitor type | DNS |
| Hostname | `192.168.68.241` |
| Port | `53` |
| Resolve type | `A` |
| Resolve value | `google.com` |
| Friendly name | `Pi-hole DNS` |

This confirms Pi-hole is actually answering DNS queries on its macvlan IP, not just that the container is running.

---

### Gluetun VPN exit IP

| Field | Value |
|-------|-------|
| Monitor type | HTTP(s) |
| URL | `http://gluetun:8000/v1/vpn/status` |
| Expected status code | `200` |
| Keyword | `running` |
| Friendly name | `Gluetun VPN` |

Gluetun exposes a control API on port 8000. This checks that the VPN tunnel is active (`"status":"running"`), not just that the container is up.

---

### Immich API

| Field | Value |
|-------|-------|
| Monitor type | HTTP(s) |
| URL | `http://immich-server:2283/api/server/ping` |
| Expected status code | `200` |
| Friendly name | `Immich` |

---

### Jellyfin API

| Field | Value |
|-------|-------|
| Monitor type | HTTP(s) |
| URL | `http://jellyfin:8096/health` |
| Expected status code | `200` |
| Friendly name | `Jellyfin` |

---

### NPM — ports 80 and 443

Add two separate TCP monitors so you know if HTTP redirects or HTTPS termination breaks independently.

**Monitor 1:**

| Field | Value |
|-------|-------|
| Monitor type | TCP Port |
| Hostname | `npm` |
| Port | `80` |
| Friendly name | `NPM HTTP (80)` |

**Monitor 2:**

| Field | Value |
|-------|-------|
| Monitor type | TCP Port |
| Hostname | `npm` |
| Port | `443` |
| Friendly name | `NPM HTTPS (443)` |

---

### Home Assistant

Home Assistant uses `network_mode: host`, so it's not reachable by container name — use the NAS IP.

| Field | Value |
|-------|-------|
| Monitor type | HTTP(s) |
| URL | `http://192.168.68.x:8123` |
| Expected status code | `200` |
| Friendly name | `Home Assistant` |

> Replace `192.168.68.x` with your actual NAS IP.

---

## 🔧 Managing your stacks

### Updating the .env file

Edit the file on the NAS:

```bash
nano /volume2/docker/.env
```

After saving, changes don't take effect automatically. You need to recreate the affected containers:

```bash
cd /volume2/docker
bash docker-compose-up.sh
```

If you only changed a single service (e.g. Pi-hole password), you can restart just that container instead:

```bash
bash docker-compose-restart.sh pihole
```

> ⚠️ **Exception — macvlan variables:** if you change `LAN_PARENT`, `HOST_MACVLAN_IP`, `PIHOLE_MACVLAN_IP`, `MACVLAN_IP_RANGE`, or any other `MACVLAN_*` variable, you must also reinstall the bridge service so it picks up the new values:
> ```bash
> sudo bash docker-macvlan-init.sh --install
> ```

---

### Common management commands

**Restart a specific container or multiple containers:**
```bash
bash docker-compose-restart.sh pihole
bash docker-compose-restart.sh sonarr radarr
```

**Restart an entire profile (launches the profile picker menu):**
```bash
bash docker-compose-restart.sh
```

**Stream live logs for a container:**
```bash
docker logs -f pihole
docker logs -f gluetun
```

**Check health status of all running containers:**
```bash
docker ps --format "table {{.Names}}\t{{.Status}}"
```

**Remove the macvlan bridge (e.g. before a full reset):**
```bash
sudo bash docker-macvlan-uninstall.sh
```

---

## 📋 Service access reference

Most services have no direct port exposed and are accessed exclusively through Nginx Proxy Manager over HTTPS. The table below shows how to reach each service after setup is complete.

**Direct access** (available immediately, no NPM required):

| Service | URL |
|---------|-----|
| Pi-hole admin | `http://192.168.68.241/admin` |
| NPM admin | `http://<NAS-IP>:81` |
| Jellyfin | `http://<NAS-IP>:8096` |
| Immich | `http://<NAS-IP>:2283` |
| Home Assistant | `http://<NAS-IP>:8123` |

**Via NPM only** (requires SSL setup from Step 8, works on LAN and over Tailscale):

| Service | HTTPS URL |
|---------|-----------|
| Pi-hole | `https://pihole.domain.com` |
| NPM | `https://npm.domain.com` |
| Portainer | `https://portainer.domain.com` |
| Homepage | `https://homepage.domain.com` |
| Jellyfin | `https://jellyfin.domain.com` |
| Overseerr | `https://overseerr.domain.com` |
| Sonarr | `https://sonarr.domain.com` |
| Radarr | `https://radarr.domain.com` |
| Prowlarr | `https://prowlarr.domain.com` |
| qBittorrent | `https://qbittorrent.domain.com` |
| SABnzbd | `https://sabnzbd.domain.com` |
| Bazarr | `https://bazarr.domain.com` |
| Immich | `https://immich.domain.com` |
| Home Assistant | `https://homeassistant.domain.com` |
| Dozzle | `https://dozzle.domain.com` |
| Duplicati | `https://duplicati.domain.com` |
| Uptime Kuma | `https://uptime.domain.com` |

> Replace `domain.com` with your actual domain. These subdomains resolve locally via Pi-hole DNS and remotely via Tailscale — nothing is exposed to the internet.

---

## Troubleshooting

**Always check this first after a reboot** — most issues are caused by macvlan not being ready:

```bash
systemctl status docker-macvlan-init
cat /volume2/docker/macvlan-status.log
```

---

### Pi-hole is not reachable

```bash
# Verify the macvlan bridge interface is up with a /32 address
ip addr show macvlan-host

# Verify the route to the macvlan container range exists
ip route show dev macvlan-host

# If either is missing, restart the macvlan service
sudo systemctl restart docker-macvlan-init
```

---

### Gluetun / VPN won't connect

```bash
docker logs gluetun
```

Check `VPN_SERVICE_PROVIDER`, `VPN_TYPE`, `VPN_USER`, and `VPN_PWD` in your `.env`. Confirm your VPN provider supports the selected type (OpenVPN vs WireGuard).

---

### A container is stuck in "unhealthy"

```bash
docker logs <container-name>
```

Deunhealth monitors all containers and will automatically restart anything that stays unhealthy. If a container keeps cycling, the logs will show why.

---

### Tailscale shows disconnected

```bash
docker exec tailscale tailscale status
docker restart tailscale
```

If it keeps disconnecting, regenerate your auth key at https://login.tailscale.com/admin/settings/keys and update `TS_AUTHKEY` in `.env`.

---

### Immich smart search / face recognition not working

```bash
docker logs immich_machine_learning
```

Make sure you started the `photo` profile — the machine learning container is part of that profile and is required for AI features.

---

<p align="center">
  Made for UGREEN NAS • UGO Environment • Docker Compose
</p>

