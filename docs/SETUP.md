# Setup Guide

Return to [README](../README.md).

This is the complete Step 1 to Step 10 setup path, written for first-time and non-technical users.

If a value feels confusing (especially networking), use the **"Where do I find this?"** notes in each step.

## Command Mode Legend

- 🔎 Preview (view-only): safe to run, no files/services are changed
- ✅ Apply (writes changes): updates files, settings, or service configuration

Use Preview first when available, then run Apply only after confirming output looks correct.



---

## Table of Contents

1. [Step 1 - Before You Begin](#1-step-1-before-you-begin)
2. [Step 2 - Copy Files To The NAS](#2-step-2-copy-files-to-the-nas)
    - Choose one:
      - [2A) Using Git](#step-2a---option-1-using-git)
      - [2B) Manual Copy](#step-2b---option-2-manually-copying-files)
    - Then required:
      - [2C) Set Permissions & Env Files](#step-2c---required-for-everyone-file-permissions-and-env-files)
3. [Step 3 - Fill In Your Settings (Most Important Step)](#3-step-3-fill-in-your-settings-most-important-step)
    - Choose one:
      - [3A) Auto-Fill Network Values](#step-3a---option-1-auto-fill-network-values-recommended)
      - [3B) Manual Setup](#step-3b---option-2-manual-network-values)
    - Then required:
      - [3C) Defaults + Required Values](#step-3c---required-for-everyone-defaults-and-required-values)
      - [3C.2) Values you must verify](#3c2-values-you-must-verify)
      - [3C.3) Secrets values](#3c3-secrets-secretsenv-values)
      - [3C.4) VPN setup](#3c4-torguard-wireguard-file)
      - [3C.5) Tailscale settings](#3c5-tailscale-settings)
4. [Step 4 - Install The Macvlan Bridge](#4-step-4-install-the-macvlan-bridge)
5. [Step 5 - Validate The Compose Config](#5-step-5-validate-the-compose-config)
6. [Step 6 - Start The Stack](#6-step-6-start-the-stack)
7. [Step 7 - Configure DNS, HTTPS, and Remote Access](#7-step-7-configure-dns-https-and-remote-access)
    - [7A) Pi-hole DNS](#7a-pi-hole-dns)
    - [7B) Nginx Proxy Manager](#7b-nginx-proxy-manager)
    - [7C) Tailscale](#7c-tailscale)
8. [Step 8 - Turn On Monitoring, Safety Checks, and Backups](#8-step-8-turn-on-monitoring-safety-checks-and-backups)
    - [8A) Verify VPN kill switch](#8a-verify-vpn-kill-switch)
    - [8B) Add Uptime Kuma monitors](#8b-add-uptime-kuma-monitors)
    - [8C) Verify backup readiness](#8c-verify-backup-readiness)
    - [8D) Configure Duplicati backup jobs](#8d-configure-duplicati-backup-jobs)
9. [Step 9 - Configure Each App](#9-step-9-configure-each-app)
10. [Step 10 - Final Acceptance Checklist](#10-step-10-final-acceptance-checklist)


---

## 1. Step 1 - Before You Begin

🧾 **Checklist:**

- [ ] Docker is installed on the NAS
- [ ] Git is installed (or you'll copy files manually/SCP)
- [ ] SSH is enabled in NAS settings
- [ ] Ports 80 & 443 are free (not used by NAS)
- [ ] VPN credentials ready (for Gluetun)
- [ ] Tailscale account created
- [ ] Domain registered (optional, for public HTTPS)

🔐 **Root Access:**

You don't need to permanently use root, but you'll need root privileges for several setup commands.

Open a terminal where you can SSH, then do the following:

```bash
ssh YOUR_SSH_USER@YOUR_NAS_IP
sudo -i
id -u
```

Note: If `id -u` returns `0`, you are in a root shell and can move to Step 2.

If `sudo` is not available on your NAS shell:

```bash
su -
id -u
```

💡 Recommended storage split (optional):

If you have both HDD and SSD, do the following:

If you do not, use the same volume later in the env setup.

| Volume | Used for |
| --- | --- |
| `/volume1` | Docker parent folder (`/volume1/docker/docker-compose` repo + `/volume1/docker/config` app state) | Usually your SSD
| `/volume2` | media library, photos, backups | Usually your HDD


---

## 2. Step 2 - Copy Files To The NAS

🧭 **Skip Links (Step 2):**

- Have Git on NAS: go to [Step 2A - Option 1 (Using Git)](#step-2a---option-1-using-git)
- No Git on NAS: go to [Step 2B - Option 2 (Manual Copy)](#step-2b---option-2-manually-copying-files)
- Already copied files: go to [Step 2C - Required for everyone](#step-2c---required-for-everyone-file-permissions-and-env-files)


### Step 2A - Option 1 (Using Git)

🔎 Quick Git check (run over SSH on your NAS):

```bash
git --version
```

If that command fails, Git is not installed. Install it before continuing.

💡 Recommended install paths:

- **NAS App Store (e.g. UGREEN NASSync / Synology Package Center):** search for `git` and install from the UI.
- **Debian/Ubuntu shell (most common on UGREEN NAS):** run the following:

```bash
sudo apt update && sudo apt install git
```

After installing, confirm it worked:

```bash
git --version
```

▶️ Recommended (clone with git):

```bash
mkdir -p /volume1/docker
cd /volume1/docker
git clone https://github.com/alisohail/ugreen-nas-homelab.git docker-compose
cd /volume1/docker/docker-compose
```

If you have done this step, go to [Step 2C](#step-2c---required-for-everyone-file-permissions-and-env-files).

### Step 2B - Option 2 (Manually Copying Files)

If `git` is not available on your NAS, you can still copy files manually/SCP as long as the final path is exactly `/volume1/docker/docker-compose`.

✅ Expected layout:

```text
/volume1/docker/docker-compose/
|- compose/
|- docs/
|- scripts/
|  |- ops/
|  |- compose.validate.sh
|  |- docker-compose-restart.sh
|  |- docker-compose-up.sh
|  |- docker-macvlan-init.sh
|  `- docker-macvlan-uninstall.sh
|- .env.example
|- .secrets.env.example
`- README.md
```

### Step 2C - Required for everyone (File Permissions and Env Files)

After finishing **either Step 2A or Step 2B**, complete this required section.

▶️ Make sure to set script permissions:

```bash
chmod +x ./scripts/*.sh ./scripts/ops/*.sh
```

▶️ Tell git to ignore file permission-only changes on the NAS:

```bash
git config core.fileMode false
```

🔐 Create the env files and secure the secrets file:
```bash
cd /volume1/docker/docker-compose
cp .env.example .env
cp .secrets.env.example .secrets.env
chmod 600 .secrets.env
```

💡 Why this matters:

- `.env` holds normal settings (paths, ports, network values).
- `.secrets.env` holds passwords and keys.
- `core.fileMode=false` stops git from showing chmod-only noise when NAS file permissions change.

🛠️ Helpful later, after pulling repo updates:

If `.env.example` or `.secrets.env.example` gains new variables in a future update, you do not need to manually compare files line by line.
Use this helper to add only missing keys into your real env files without changing the values you already set:

🔎 Preview (view-only, no file changes):

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/env-sync-missing-keys.sh
```

✅ Apply (writes changes to `.env` and `.secrets.env`):

```bash
bash scripts/ops/env-sync-missing-keys.sh --apply
```


---

## 3. Step 3 - Fill In Your Settings (Most Important Step)

You have two ways to do this step:

1. Use the helper script for the network-related values (recommended for most users)
2. Fill everything manually

🧭 **Skip Links (Step 3):**

- Choose one:
  - Easier path (auto network): [Step 3A](#step-3a---option-1-auto-fill-network-values-recommended)
  - Manual path: [Step 3B](#step-3b---option-2-manual-network-values)
- Then required for everyone:
  - Go to [Step 3C - Required for everyone](#step-3c---required-for-everyone-defaults-and-required-values)


### Step 3A - Option 1 (Auto-fill Network Values, Recommended)

If you want the easiest path, use the helper script first:

🔎 Preview (view-only, no file changes):

```bash
cd /volume1/docker/docker-compose
bash scripts/env-network-autofill.sh
```

✅ Apply (writes network values into `.env`):

```bash
bash scripts/env-network-autofill.sh --write
```

💡 The script updates these keys in `.env` file. `PROXY_SUBNET`, `INTERNAL_SUBNET`, `VPN_SUBNET`, `LAN_PARENT`, `LAN_SUBNET`, `MACVLAN_SUBNET`, `MACVLAN_GATEWAY`, `MACVLAN_IP_RANGE`, `HOST_MACVLAN_IP`, `PIHOLE_MACVLAN_IP`.

ℹ️ NOTE:
It checks candidate IPs against local interface addresses, ping replies, and neighbor cache before selecting them, and it also checks Docker network subnets to avoid overlap when assigning `PROXY_SUBNET`, `INTERNAL_SUBNET`, and `VPN_SUBNET`.

After that, open both files and review them:

```bash
nano /volume1/docker/docker-compose/.env
nano /volume1/docker/docker-compose/.secrets.env
```

For default or expected key values, go to Section 3C.2 below.

You can usually keep the auto-filled network values if they match your LAN.

### Step 3B - Option 2 (Manual Network Values)

If you prefer to enter the network values yourself, use these lookup commands first:

```bash
# Show active interfaces and IPv4 addresses (helps pick LAN_PARENT and NAS IP)
ip -br -4 addr

# Show default gateway (MACVLAN_GATEWAY is usually this router IP)
ip route | awk '/default/ {print $3}'

# Show connected route/subnet from NAS side (helps verify LAN_SUBNET/MACVLAN_SUBNET)
ip route | awk '$1 ~ /\// {print $1}'
```

If your router uses a different subnet (for example `192.168.1.x`), replace all `192.168.68.x` examples with your own network.

Then edit both files manually:

```bash
nano /volume1/docker/docker-compose/.env
nano /volume1/docker/docker-compose/.secrets.env
```

If you use the manual path, the reference table in Section 3C.2 below tells you what each value means and where to find it.

### Step 3C - Required for everyone (Defaults and Required Values)

After finishing **either Step 3A or Step 3B**, complete this required section.

#### 3C.1 ⚠️ Important Note about Defaults

- Docker internal subnets (`PROXY_SUBNET`, `INTERNAL_SUBNET`, `VPN_SUBNET`) are usually fine as-is unless you are already using that IP range.
- Most ports are already set and usually do not need changing.
- `COMPOSE_PROJECT_NAME` can stay as `homelab` unless you intentionally want a different stack namespace.

#### 3C.2 Values you must verify

| Variable | What it means | How to find it | Command example | Example |
| --- | --- | --- | --- | --- |
| `TZ` | Time zone for all containers | Match your city format from IANA TZ database | `grep '^TZ=' /volume1/docker/docker-compose/.env` | `TZ=America/Toronto` |
| `COMPOSE_PROJECT_NAME` | Compose project namespace used by scripts | Keep `homelab`, or set a custom project name | `grep '^COMPOSE_PROJECT_NAME=' /volume1/docker/docker-compose/.env` | `COMPOSE_PROJECT_NAME=homelab` |
| `DOMAIN_NAME` | Base domain used by DNS/NPM helper scripts | Your DNS zone root (no protocol), for example `domain.com` | `grep '^DOMAIN_NAME=' /volume1/docker/docker-compose/.env` | `DOMAIN_NAME=domain.com` |
| `TS_EXTRA_ARGS` | Extra startup flags passed to `tailscale up` on container boot | Required if you set non-default tailscale options (advertised routes, custom hostname) | `grep '^TS_EXTRA_ARGS=' /volume1/docker/docker-compose/.env` | `TS_EXTRA_ARGS="--accept-routes=false --advertise-routes=192.168.68.0/22 --hostname=homehub"` |
| `SUBDOMAIN_*` | App hostname prefixes used by DNS/NPM helper scripts | Set to your preferred names (for example `SUBDOMAIN_JELLYFIN=tvmedia` or `SUBDOMAIN_SONARR=sonarr.download`) | `grep '^SUBDOMAIN_' /volume1/docker/docker-compose/.env` | `SUBDOMAIN_JELLYFIN=tvmedia` |
| `SABNZBD_HOST_WHITELIST` | Hostname(s) SABnzbd accepts through reverse proxy | Use your SABnzbd URL host (comma-separated if multiple) | `grep '^SABNZBD_HOST_WHITELIST=' /volume1/docker/docker-compose/.env` | `SABNZBD_HOST_WHITELIST=sabnzbd.domain.com` |
| `LAN_PARENT` | NAS network interface | Interface used by default route (often `eth0`) | `grep '^LAN_PARENT=' /volume1/docker/docker-compose/.env` | `LAN_PARENT=eth0` |
| `MACVLAN_SUBNET` | Your home network block | LAN subnet on your home router | `grep '^MACVLAN_SUBNET=' /volume1/docker/docker-compose/.env` | `MACVLAN_SUBNET=192.168.68.0/22` |
| `MACVLAN_GATEWAY` | Router IP | Usually the default gateway | `grep '^MACVLAN_GATEWAY=' /volume1/docker/docker-compose/.env` | `MACVLAN_GATEWAY=192.168.68.1` |
| `LAN_SUBNET` | LAN range Gluetun should allow | Usually same as `MACVLAN_SUBNET` in this stack | `grep '^LAN_SUBNET=' /volume1/docker/docker-compose/.env` | `LAN_SUBNET=192.168.68.0/22` |
| `MACVLAN_IP_RANGE` | Reserved block for macvlan IPs | Pick small range outside DHCP pool, then confirm saved value | `grep '^MACVLAN_IP_RANGE=' /volume1/docker/docker-compose/.env` | `MACVLAN_IP_RANGE=192.168.71.240/28` |
| `PIHOLE_MACVLAN_IP` | Pi-hole fixed IP | Any free IP inside `MACVLAN_IP_RANGE` | `grep '^PIHOLE_MACVLAN_IP=' /volume1/docker/docker-compose/.env` | `PIHOLE_MACVLAN_IP=192.168.71.241` |
| `HOST_MACVLAN_IP` | NAS-side bridge IP | Free IP on LAN (not used by other devices) | `grep '^HOST_MACVLAN_IP=' /volume1/docker/docker-compose/.env` | `HOST_MACVLAN_IP=192.168.71.239` |


#### 3C.3 Secrets `.secrets.env` values

This file should only be visible to root.

```env
PIHOLE_PASSWORD=change-this
TS_AUTHKEY=tskey-example
IMMICH_DB_PASSWORD=change-this-too
DUPLICATI_SETTINGS_ENCRYPTION_KEY=change-this-duplicati-key
DIUN_NOTIF_MAIL_PASSWORD=change-this-smtp-password
```

🔐 Where do I find these?

- `TS_AUTHKEY`: Tailscale admin console -> Settings -> Keys
- `PIHOLE_PASSWORD`, `IMMICH_DB_PASSWORD`, `DUPLICATI_SETTINGS_ENCRYPTION_KEY`, and `DIUN_NOTIF_MAIL_PASSWORD`: create strong values yourself
- `DIUN_NOTIF_MAIL_PASSWORD`: use your SMTP app password (not your normal email login password)
- For Gmail, create an App Password: https://support.google.com/accounts/answer/185833
- `DIUN_NOTIF_MAIL_PASSWORD` can be left blank only if your SMTP relay does not require authentication

#### 3C.4 TorGuard WireGuard File

This guide uses a TorGuard example, but you can use any VPN supported by Gluetun (check the Gluetun wiki for supported providers).

TorGuard WireGuard config file setup (required for Gluetun):

1. Open TorGuard WireGuard guide and follow the config generation steps:
  - https://blog.torguard.net/fun-with-gluetun-how-to-use-torguard-wireguard-in-docker/
2. Download your `wg0.conf` from the TorGuard member area.
3. Place `wg0.conf` in the following path:
  - `/volume1/docker/config/media/gluetun/`

▶️ How to upload `wg0.conf` to the NAS:

First create the directory, then open the file.
Then paste the full TorGuard-generated config, save, and exit:

```bash
mkdir -p /volume1/docker/config/media/gluetun
nano /volume1/docker/config/media/gluetun/wg0.conf
```

4. Set safe permissions after saving the file:

```bash
chmod 755 /volume1/docker/config/media/gluetun
chown root:root /volume1/docker/config/media/gluetun/wg0.conf
chmod 600 /volume1/docker/config/media/gluetun/wg0.conf
```

💡 Why these permissions:

- the directory needs execute/traverse permission so Docker and Gluetun can reach the file
- `wg0.conf` should not be world-readable because it contains private VPN keys
- `600` is the safest normal setting for this file in this stack

Do not use `----------` on `wg0.conf` because mode `000` can prevent the container from reading it on some NAS setups.

5. Ensure the file is readable by Docker.

✅ Quick permission check:

```bash
ls -ld /volume1/docker/config/media/gluetun
ls -l /volume1/docker/config/media/gluetun/wg0.conf
```

#### 3C.5 Tailscale Settings

⚠️ TS_AUTHKEY settings (important to avoid auth loops):

1. In Tailscale admin, create an auth key for this NAS stack.
2. Enable `Reusable` (so recreating the container does not break auth).
3. Set a long expiry or no-expiry if your policy allows it.
4. Prefer a scoped key with least-privilege tags instead of full admin key.
5. Do not use an ephemeral key for this persistent NAS deployment.
6. Paste it into `.secrets.env` as `TS_AUTHKEY=...`.

Also set `TS_EXTRA_ARGS` in `.env` so Tailscale restarts keep the same non-default settings:

```env
TS_EXTRA_ARGS="--accept-routes=false --advertise-routes=192.168.68.0/22 --hostname=homehub"
```

Why this matters:

- Tailscale requires all non-default `tailscale up` flags to be present on future starts.
- If routes/hostname were set once but not persisted in `TS_EXTRA_ARGS`, container restarts can fail with `changing settings via 'tailscale up' requires mentioning all non-default flags`.

If Tailscale keeps asking to re-authenticate, common causes are:

- non-reusable key used for container redeploys
- expired key
- key removed/revoked in Tailscale admin



---

## 4. Step 4 - Install The Macvlan Bridge

The macvlan bridge is a virtual network interface that lets the NAS talk to Pi-hole's dedicated LAN IP.
Without it, Pi-hole is unreachable from the NAS host - even if the container is running and healthy.

The bridge is not persistent by default. It disappears after every reboot.
The `--install` flag below registers a systemd service so it is recreated automatically on every boot.

**Always use `--install`.** Running it without `--install` creates the bridge once but it will vanish on the next reboot and Pi-hole DNS will stop working.

▶️ Run:

```bash
cd /volume1/docker/docker-compose
sudo bash scripts/docker-macvlan-init.sh --install
```

✅ Verify:

```bash
ip addr show macvlan-host
ip route show dev macvlan-host
cat /volume1/docker/docker-compose/macvlan-status.log
```

✅ Expected result:

- `macvlan-host` exists
- it shows `HOST_MACVLAN_IP`
- route includes `MACVLAN_IP_RANGE`

If after a reboot the macvlan bridge is missing again, it means the systemd service did not register correctly. Re-run with `--install` to fix it:

```bash
sudo bash scripts/docker-macvlan-init.sh --install
```

If this fails:

- Re-check `LAN_PARENT` and all macvlan IP values in `.env`
- Confirm those IPs are not already in use by another device


---

## 5. Step 5 - Validate The Compose Config

▶️ Run:

```bash
cd /volume1/docker/docker-compose
bash scripts/compose.validate.sh
```

⚠️ Do not continue until this passes.

💡 What this catches:

- syntax mistakes in compose files
- missing or invalid env values
- missing Immich helper file for photo stack


---

## 6. Step 6 - Start The Stack

▶️ Run:

```bash
cd /volume1/docker/docker-compose
sudo bash scripts/docker-compose-up.sh
```

💡 Recommended first run option:

```text
4) All
```

✅ Check containers:

```bash
docker ps --format "table {{.Names}}\t{{.Status}}"
```

💡 Tip:

- The first startup may take a few minutes while images download.
- Gluetun sometimes takes a long time to get your VPN IP, which can cause it to fail or delay other Docker containers.
- If any container fails, restart it.

✅ Check health:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/container-health.sh
```

If one container failed on first run:

```bash
# Safe first attempt: restart only that container
bash scripts/docker-compose-restart.sh <container-name>

# If it is still stuck, inspect logs
docker logs --tail 100 <container-name>
```

If a container is stuck in `created`, `exited`, or keeps restarting, the safe redo pattern is:

```bash
bash scripts/ops/safe-recreate-container.sh <container-name>
```

Before configuring qBittorrent, SABnzbd, Sonarr, Radarr, or Prowlarr, finish DNS, NPM, SSL, and Tailscale setup first so their normal hostnames are already working.


---

## 7. Step 7 - Configure DNS, HTTPS, and Remote Access

⚠️ [IMPORTANT] This step should be completed before you start the per-app guide. The normal sequence is:

1. Pi-hole DNS
2. Nginx Proxy Manager
3. Tailscale remote access

After those three are working, go to Step 9 and configure each app through its normal hostname.

🧭 **Skip Links (Step 7):**

- Start DNS first: go to [7A) Pi-hole DNS](#7a-pi-hole-dns)
- DNS done, now reverse proxy: go to [7B) Nginx Proxy Manager](#7b-nginx-proxy-manager)
- DNS and proxy done, now remote access: go to [7C) Tailscale](#7c-tailscale)
- Step 7 already complete: go to [Step 8](#8-step-8-turn-on-monitoring-safety-checks-and-backups)

💡 Quick path tip:

Two helper scripts are available to speed up this step:

Do not run them yet. Review them first:

- `scripts/ops/pihole-dns-setup.sh` - adds all Pi-hole DNS records automatically via the Pi-hole v6 API.
- `scripts/ops/add-all-proxy-dns-hosts.sh` - creates all NPM proxy hosts in bulk. 

ℹ️ NOTE 1: This script auto-points to the default SSL domain. If you use multiple subdomain groups, update them manually after it runs.

ℹ️ NOTE 2: You still need to create the SSL certificate manually in NPM (Step 7B).

### 7A) Pi-hole DNS
Nested Section: Step 7 -> 7A

Open:

```text
http://PIHOLE_MACVLAN_IP/admin
```

Do this:

1. Log in with `PIHOLE_PASSWORD` from `.secrets.env`
2. Add local DNS records for your apps

⚠️ [IMPORTANT NOTE] Since Pi-hole acts as your DNS server, set the Pi-hole IP as DNS on your router, or Nginx Proxy Manager hostnames may not resolve.

Choose one of the options below:

**Option 1) Automate Using Script:** 

🔎 Preview (view-only, no DNS changes):

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/pihole-dns-setup.sh \
  --nas-ip NAS_IP \
  --pihole-password 'PIHOLE_PASSWORD'
```

✅ Apply (writes DNS records in Pi-hole):

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/pihole-dns-setup.sh \
  --nas-ip NAS_IP \
  --pihole-password 'PIHOLE_PASSWORD' \
  --apply
```

Replace `NAS_IP` with your NAS IP address.
Replace `PIHOLE_PASSWORD` with the value from `.secrets.env`.
`DOMAIN_NAME`, `PIHOLE_MACVLAN_IP`, and all `SUBDOMAIN_*` values are read from `.env` automatically.

Open Pi-hole and confirm that local DNS A and CNAME records are populated.

**Option 2) Manually Add:**
Otherwise, add them manually in the Pi-hole UI. Follow these steps:

**Step 1: Log in to Pi-hole**
```
http://PIHOLE_MACVLAN_IP/admin
```
Use `PIHOLE_PASSWORD` from `.secrets.env`.


**Step 2: Add Pi-hole A Record**

Navigate to: **Local DNS** -> **DNS Records**

Do this for A Records:

- **Domain:** `pihole.<DOMAIN_NAME>`
- **Target IP:** Your Pi-hole macvlan IP (`PIHOLE_MACVLAN_IP` from `.env`)
- Click **Add**


**Step 3: Add A Records**

Navigate to: **Local DNS** -> **DNS Records**

Do this for CNAME Records:

For each service, create a **CNAME record** with:
- **Domain:** `<your-subdomain>.<DOMAIN_NAME>` (example: `jellyfin.homelab.local`)
- **Target IP:** Your NAS IP address (from `.env`, usually `192.168.68.x`)
- Click **Add**

| Hostname | Target |
| --- | --- |
| `<SUBDOMAIN_JELLYFIN>.<DOMAIN_NAME>` | NAS IP |
| `<SUBDOMAIN_SONARR>.<DOMAIN_NAME>` | NAS IP |
| `<SUBDOMAIN_RADARR>.<DOMAIN_NAME>` | NAS IP |
| `<SUBDOMAIN_PROWLARR>.<DOMAIN_NAME>` | NAS IP |
| `<SUBDOMAIN_QBITTORRENT>.<DOMAIN_NAME>` | NAS IP |
| `<SUBDOMAIN_SABNZBD>.<DOMAIN_NAME>` | NAS IP |
| `<SUBDOMAIN_OVERSEERR>.<DOMAIN_NAME>` | NAS IP |
| `<SUBDOMAIN_IMMICH>.<DOMAIN_NAME>` | NAS IP |
| `<SUBDOMAIN_BAZARR>.<DOMAIN_NAME>` | NAS IP |
| `<SUBDOMAIN_PORTAINER>.<DOMAIN_NAME>` | NAS IP |
| `<SUBDOMAIN_DUPLICATI>.<DOMAIN_NAME>` | NAS IP |
| `<SUBDOMAIN_KUMA>.<DOMAIN_NAME>` | NAS IP |
| `<SUBDOMAIN_HOMEASSISTANT>.<DOMAIN_NAME>` | NAS IP |
| `<SUBDOMAIN_PIHOLE>.<DOMAIN_NAME>` | Pi-hole macvlan IP |

After adding all records, continue to the next section.


💡 Explanation:

- Why this points to NAS IP: Nginx Proxy Manager listens on NAS port 80/443 in this stack, so service hostnames must resolve to the NAS IP first, then NPM routes to the correct container.
- Hostname labels are fully customizable. Set `SUBDOMAIN_*` values in `.env` if you prefer names like `tvmedia.<DOMAIN_NAME>` instead of `jellyfin.<DOMAIN_NAME>`.
- Multi-level prefixes are supported too. Example: `SUBDOMAIN_SONARR=sonarr.download` becomes `sonarr.download.<DOMAIN_NAME>`.
- CNAME is also valid if you prefer cleaner management. Example pattern:
  - `<SUBDOMAIN_NPM>.<DOMAIN_NAME>` -> A record -> NAS IP
  - `<SUBDOMAIN_JELLYFIN>.<DOMAIN_NAME>` -> CNAME -> `<SUBDOMAIN_NPM>.<DOMAIN_NAME>`
  - `<SUBDOMAIN_SONARR>.<DOMAIN_NAME>` -> CNAME -> `<SUBDOMAIN_NPM>.<DOMAIN_NAME>`
  - repeat for other app hostnames
- For non-public/local use only, names like `jellyfin.home` also work in Pi-hole local DNS.

### 7B) Nginx Proxy Manager
Nested Section: Step 7 -> 7B

ℹ️ NOTE: This guide uses Cloudflare as the registrar example. You can use another registrar, but SSL credential steps may differ, so check your provider documentation.

Open:

```text
http://NAS_IP:81
```

Do this in your domain registrar dashboard:

1. In Cloudflare dashboard, open your domain.
2. Go to `My Profile` -> `API Tokens` -> `Create Token`.
3. Start from the `Edit zone DNS` template.
4. Limit the token to your homelab zone only.
5. Create the token and copy it.
6. In NPM (http://NAS_IP:81), go to `SSL Certificates` -> `Add SSL Certificate` -> `Let's Encrypt`.
7. Enter these values:
  - Domain Names: `*.<DOMAIN_NAME>` and `<DOMAIN_NAME>`
  - Email Address: your real email
  - Use a DNS Challenge: enabled
  - DNS Provider: Cloudflare
  - Credentials File Content:

```text
dns_cloudflare_api_token = YOUR_CLOUDFLARE_API_TOKEN
```

8. Save and wait for the certificate to be issued. If it fails, try again after a short wait because DNS changes can take time to propagate.
9. After the certificate is ready, create your proxy hosts.

⚠️ Important wildcard scope rule:

- `*.<DOMAIN_NAME>` covers `app.<DOMAIN_NAME>` only.
- It does not cover nested names like `sonarr.download.<DOMAIN_NAME>`.
- If you use grouped or multi-level hostnames, add extra certificate names such as `*.download.<DOMAIN_NAME>` and `download.<DOMAIN_NAME>`.

Example if you use download-group hostnames:

- `*.<DOMAIN_NAME>`
- `<DOMAIN_NAME>`
- `*.download.<DOMAIN_NAME>`
- `download.<DOMAIN_NAME>`

Certificate planning examples:

| Hostname style you use | Add these certificate names in NPM |
| --- | --- |
| Flat hosts only (example `jellyfin.<DOMAIN_NAME>`) | `*.<DOMAIN_NAME>`, `<DOMAIN_NAME>` |
| Download group (example `sonarr.download.<DOMAIN_NAME>`) | `*.download.<DOMAIN_NAME>`, `download.<DOMAIN_NAME>` |
| Media group (example `jellyfin.media.<DOMAIN_NAME>`) | `*.media.<DOMAIN_NAME>`, `media.<DOMAIN_NAME>` |

💡 Tip: you can include multiple groups in one certificate. Just add every wildcard/root pair you actually use.


How to add proxy host:

You have two options:

**Option 1) Automate Using Script:**

🔎 Preview (view-only, no NPM changes):

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/add-all-proxy-dns-hosts.sh \
  --dns-target NAS_IP \
  --npm-email NPM_ADMIN_EMAIL \
  --npm-password 'NPM_ADMIN_PASSWORD' \
  --npm-cert-id YOUR_CERT_ID \
  --update-existing
```

✅ Apply (writes/updates NPM proxy hosts):

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/add-all-proxy-dns-hosts.sh \
  --dns-target NAS_IP \
  --npm-email NPM_ADMIN_EMAIL \
  --npm-password 'NPM_ADMIN_PASSWORD' \
  --npm-cert-id YOUR_CERT_ID \
  --update-existing \
  --apply
```

- Replace `--npm-cert-id YOUR_CERT_ID` with your real NPM certificate id. Find it under `SSL Certificates` in the NPM UI, or run:

Make sure to replace EMAIL and PASSWORD will real values before running the command:

```bash
NPM_URL="http://127.0.0.1:81/api"
TOKEN=$(curl -sS -X POST "$NPM_URL/tokens" -H "Content-Type: application/json" -d '{"identity":"EMAIL","secret":"PASSWORD"}' | jq -r '.token')
curl -sS "$NPM_URL/nginx/certificates" -H "Authorization: Bearer $TOKEN" | jq -r '.[] | "id=\(.id) | domains=\((.domain_names // []) | join(","))"'
```

Open NPM and confirm that all proxy hosts are populated.

ℹ️ Reminder: This script auto-points to the default SSL domain. If you use multiple subdomain groups, update them manually after it runs.

**Option 2) Manually Add:**
Otherwise, add them manually here and continue.

Forwarding rules:

| App | Forward host | Port |
| --- | --- | --- |
| Sonarr | `gluetun` | `8989` |
| Radarr | `gluetun` | `7878` |
| Prowlarr | `gluetun` | `9696` |
| qBittorrent | `gluetun` | `8085` |
| SABnzbd | `gluetun` | `8080` |
| Jellyfin | `jellyfin` | `8096` |
| Seerr | `seerr` | `5055` |
| Immich | `immich-server` | `2283` |
| Duplicati | `duplicati` | `8200` |
| Home Assistant | `NAS_IP` | `8123` |

Why some apps use `gluetun`:

- Those apps run through Gluetun's network namespace by design.

WebSockets setting in NPM (important):

- Turn on **Websockets Support** for **Jellyfin**, **Immich**, **Duplicati**, and **Home Assistant** proxy hosts.


### 7C) Tailscale
Nested Section: Step 7 -> 7C

🎯 Goal:

- Access your homelab services remotely using the same hostnames (for example `<SUBDOMAIN_JELLYFIN>.<DOMAIN_NAME>`).

▶️ Before you start:

```bash
cd /volume1/docker/docker-compose
grep -E '^(COMPOSE_PROJECT_NAME|LAN_SUBNET|MACVLAN_SUBNET|PIHOLE_MACVLAN_IP|HOST_MACVLAN_IP)=' .env
docker exec tailscale tailscale status
```

💡 What these values mean:

- `LAN_SUBNET`: your NAS LAN subnet where NPM/NAS IP lives
- `MACVLAN_SUBNET`: subnet used by Pi-hole macvlan IP
- `PIHOLE_MACVLAN_IP`: DNS server IP you will use in Tailscale DNS settings

🧭 Step-by-step:

1. Make sure Tailscale container is online:

```bash
docker exec tailscale tailscale status
```

Optional helper (recommended):

🔎 Preview (view-only, prints suggested command and DNS settings):

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/tailscale-setup.sh
```

✅ Apply (runs configuration changes):

```bash
bash scripts/ops/tailscale-setup.sh --apply
```

This helper reads `LAN_SUBNET`, `MACVLAN_SUBNET`, and `PIHOLE_MACVLAN_IP` from `.env`, builds the correct `tailscale up` command, and prints the DNS settings you still need to apply in Tailscale admin.

After a successful apply, copy the same non-default flags into `TS_EXTRA_ARGS` in `.env` so restart behavior stays stable.

2. Advertise the required subnet routes from NAS:

```bash
# If LAN_SUBNET and MACVLAN_SUBNET are the same, advertise one subnet.
# If they are different, advertise both.
docker exec tailscale tailscale up --accept-dns=false --accept-routes=false --advertise-routes=LAN_SUBNET,MACVLAN_SUBNET --hostname=mynas
```

Replace `LAN_SUBNET` and `MACVLAN_SUBNET` with real values from `.env`.

Example (same subnet, /22 home LAN):

```bash
docker exec tailscale tailscale up --accept-dns=false --accept-routes=false --advertise-routes=192.168.68.0/22 --hostname=mynas
```

3. In Tailscale admin console:

- Approve the routes you advertised for your NAS node.
- DNS settings:
  - keep MagicDNS enabled
  - keep your normal/global DNS unchanged at first
  - add Split DNS for your domain only (for example `<DOMAIN_NAME>`)
  - point only that Split DNS suffix to Pi-hole IP (`PIHOLE_MACVLAN_IP`)

4. On mobile clients (Android/iOS):

- connect Tailscale
- enable `Use Tailscale DNS`
- verify that you can reach one of your container URLs.


🛠️ Common issues and fixes:

- `communication error to PIHOLE_MACVLAN_IP#53`: route not approved, subnet missing from advertised routes, or wrong Pi-hole IP.
- `ERR_CONNECTION_REFUSED` on service domain: DNS resolved, but NPM target IP/port is not reachable over advertised subnets.
- Internet fails when Tailscale is enabled: Pi-hole was probably set as global DNS too early; keep global DNS unchanged and use Split DNS for your homelab domain first.
- `tailscale up` complains about non-default flags: rerun command including all existing non-default flags exactly as suggested by Tailscale.

If remote access still fails after Tailscale setup, check NPM and container health again:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/container-health.sh
docker logs --tail 80 npm
```


---

## 8. Step 8 - Turn On Monitoring, Safety Checks, and Backups

🧭 **Skip Links (Step 8):**

- VPN safety check first: [8A) Verify VPN kill switch](#8a-verify-vpn-kill-switch)
- Monitoring setup: [8B) Add Uptime Kuma monitors](#8b-add-uptime-kuma-monitors)
- Backup readiness check: [8C) Verify backup readiness](#8c-verify-backup-readiness)
- Backup jobs in Duplicati: [8D) Configure Duplicati backup jobs](#8d-configure-duplicati-backup-jobs)
- All checks done here: go to [Step 9](#9-step-9-configure-each-app)

### 8A) Verify VPN kill switch
Nested Section: Step 8 -> 8A

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/vpn-leak-test.sh
```

Pass means qBittorrent is routed through Gluetun and not exposing your host public IP.

### 8B) Add Uptime Kuma monitors
Nested Section: Step 8 -> 8B

💡 Suggested monitors:

| Monitor | Type | Target |
| --- | --- | --- |
| Pi-hole DNS | DNS | `PIHOLE_MACVLAN_IP:53` |
| Gluetun | HTTP | `http://gluetun:8000/v1/vpn/status` |
| Jellyfin | HTTP | `http://jellyfin:8096/health` |
| Immich | HTTP | `http://immich-server:2283/api/server/ping` |
| NPM 80 | TCP | `npm:80` |
| NPM 443 | TCP | `npm:443` |

💡 Tip:

- Replace placeholder values with your actual IPs from `.env` before saving monitors.

### 8C) Verify backup readiness
Nested Section: Step 8 -> 8C

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/backup-verify.sh
```

### 8D) Configure Duplicati backup jobs
Nested Section: Step 8 -> 8D

**Step 1: Create backup source directories**

Create the directories that Duplicati will use for backup sources and local backup destination. Run these commands over SSH:

```bash

# Docker configs and compose files (should already exist, but ensure they do)
mkdir -p /volume1/docker/config /volume1/docker/docker-compose/compose

# Media library (replace /volume2/docker-media/data/media with your actual MEDIA_ROOT if different)
mkdir -p /volume2/docker-media/data/media

# Photos library (replace /volume2/photos with your actual PHOTOS_ROOT if different)
mkdir -p /volume2/photos

# Local backup destination folder (replace if your BACKUP_ROOT is different)
mkdir -p /volume2/nas-backup

```

💡 Explanation:

- `/volume1/docker/config` - contains all app configuration and state
- `/volume1/docker/docker-compose/compose` - contains per-app compose YAML files  
- `/volume2/photos` - your photos library root
- `/volume2/docker-media/data/media` - your media library root
- `/volume2/nas-backup` - default local backup destination folder (`BACKUP_ROOT`)

If you use different volumes or paths, adjust the commands above to match your setup from `.env`.

**Step 2: Recommended backup jobs**

Use Duplicati UI to create these backup jobs. For each job, add the source path(s) from the table below:

Inside the Duplicati container, `/volume1` and `/volume2` are mounted at the same paths as the NAS, so browse to those exact folders in the UI.

⚠️ Important:

- You can use `/volume1/...`, `/volume2/...`, or `/backups/...` as backup sources or local destinations inside Duplicati.
- `/backups` points to `${HHD_VOLUME_ROOT}${BACKUP_ROOT}` from `.env` and is still the simplest default local destination.
- If you want a different default local backup folder for `/backups`, change `BACKUP_ROOT` in `.env` first, then recreate the Duplicati container.

| Job | Source Paths |
| --- | --- |
| `docker-configs` | `/volume1/docker/config`, `/volume1/docker/docker-compose/compose`, `/volume1/docker/docker-compose/.env` |
| `photos-library` | `/volume2/photos` (or your `PHOTOS_ROOT`) |
| `media-library` | `/volume2/docker-media/data/media` (or your `MEDIA_ROOT` path) |

🧭 How to add a job in Duplicati UI:

1. Open your Duplicati NPM URL (for example `https://<SUBDOMAIN_DUPLICATI>.<DOMAIN_NAME>`)
2. Click **"Add backup"**
3. Choose your encryption password or use no encryption (not recommended)
4. Choose your storage backend (S3, B2, Google Drive, etc.)
5. Set the schedule (daily, weekly, etc.)
6. Add source paths from the table above
7. If you are saving locally on the NAS, choose a folder such as `/backups/docker-backup` or `/volume2/nas-backup/docker-backup`
8. Run the backup test before saving


---

## 9. Step 9 - Configure Each App

Do this only after Step 8 is complete and you can successfully reach your services through Pi-hole and NPM.

Use the dedicated guide:

- [APP-CONFIG.md](APP-CONFIG.md)

⚠️ Important access note:

- qBittorrent, SABnzbd, Sonarr, Radarr, and Prowlarr are intentionally not exposed directly on your LAN.
- The normal setup path is: finish Pi-hole + NPM + SSL + Tailscale first, then configure those apps through their NPM hostnames.
- If NPM is not working yet, stop here and go back to Step 7 before continuing with the app guide.

🧭 Recommended order:

1. Jellyfin
2. qBittorrent
3. SABnzbd
4. Sonarr
5. Radarr
6. Prowlarr
7. Seerr
8. Bazarr
9. Immich
10. Utility apps

💡 Why this order:

- access, DNS, proxy, SSL, and remote access are already configured in earlier steps
- downloader and ARR configuration works best after their normal hostnames are already reachable



---

## 10. Step 10 - Final Acceptance Checklist

✅ You are done when all checks below are true:

- `bash scripts/ops/preflight-full.sh` passes
- `bash scripts/compose.validate.sh` passes
- `docker ps` shows expected containers running
- `bash scripts/ops/vpn-leak-test.sh` passes
- `bash scripts/ops/backup-verify.sh` has no failures
- Pi-hole answers DNS on its macvlan IP
- NPM proxy hosts open correctly
- Tailscale shows NAS online
- Jellyfin sees media libraries
- Sonarr and Radarr can talk to download clients
- Immich loads and uploads work

If one item fails, fix that item first and re-run only that check before re-running full preflight.

