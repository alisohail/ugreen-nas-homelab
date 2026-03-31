# Setup Guide

Return to [README](../README.md).

This is the complete Step 1 to Step 11 setup path, written for first-time and non-technical users.

If a value feels confusing (especially networking), use the "Where do I find this?" notes in each step.

Before you start, keep these terms in mind: NAS IP (your NAS address), Router/Gateway IP (your router address), Subnet (your home network block), DHCP range (auto-assigned router IP range), macvlan IP range (reserved IP block outside DHCP for this stack), and `LAN_PARENT` (the NAS network interface, usually `eth0`).

## Table of Contents

1. [1. Step 1 - Before You Begin](#1-step-1-before-you-begin)
2. [2. Step 2 - Copy Files To The NAS](#2-step-2-copy-files-to-the-nas)
3. [3. Step 3 - Create Local Env Files](#3-step-3-create-local-env-files)
4. [4. Step 4 - Fill In Your Settings (Most Important Step)](#4-step-4-fill-in-your-settings-most-important-step)
5. [5. Step 5 - Install The Macvlan Bridge](#5-step-5-install-the-macvlan-bridge)
6. [6. Step 6 - Validate The Compose Config](#6-step-6-validate-the-compose-config)
7. [7. Step 7 - Start The Stack](#7-step-7-start-the-stack)
8. [8. Step 8 - Configure DNS, HTTPS, and Remote Access](#8-step-8-configure-dns-https-and-remote-access)
9. [9. Step 9 - Configure Each App](#9-step-9-configure-each-app)
10. [10. Step 10 - Turn On Monitoring, Safety Checks, and Backups](#10-step-10-turn-on-monitoring-safety-checks-and-backups)
11. [11. Step 11 - Final Acceptance Checklist](#11-step-11-final-acceptance-checklist)

## 1. Step 1 - Before You Begin

Check these off first:

- Docker is installed on the NAS
- Git is installed on the NAS (or you plan to copy files manually/SCP)
- SSH is enabled
- Make sure port 80 and 443 are free and not used by your NAS.
- You have VPN credentials for Gluetun
- You have a Tailscale account
- You have a domain (only needed if you want public HTTPS hostnames)

Root permissions (important):

- You do not need to permanently change your account to root.
- You do need root privileges to run several setup commands.

Recommended flow:

```bash
ssh YOUR_SSH_USER@YOUR_NAS_IP
sudo -i
id -u
```

If `id -u` returns `0`, you are in a root shell and can continue.

If `sudo` is not available on your NAS shell:

```bash
su -
id -u
```

Recommended storage split:

| Volume | Used for |
| --- | --- |
| `/volume1` | media library, photos, backups |
| `/volume2` | Docker config and this repo |

## 2. Step 2 - Copy Files To The NAS

Quick Git check (run over SSH on your NAS):

```bash
git --version
```

If that command fails, install Git from your NAS package manager/app store first, then continue.

Recommended install paths:

- UGREEN / Synology / QNAP style UI: open Package Center/App Center, search for `git`, install.
- Debian/Ubuntu shell: `apt update && apt install -y git`
- Alpine shell: `apk add git`

Recommended (clone with git):

```bash
ssh root@YOUR_NAS_IP
mkdir -p /volume2
cd /volume2
git clone https://github.com/alisohail/ugreen-nas-homelab.git docker
cd /volume2/docker
```

If `/volume2/docker` already exists and is a git repo, update it instead:

```bash
ssh root@YOUR_NAS_IP
cd /volume2/docker
git pull --ff-only
```

If `git` is not available on your NAS, you can still copy files manually/SCP as long as the final path is exactly `/volume2/docker`.

Expected layout:

```text
/volume2/docker/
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

Then set script permissions:

```bash
ssh root@YOUR_NAS_IP
cd /volume2/docker
chmod +x ./scripts/*.sh ./scripts/ops/*.sh
```

Tip:

- Why this points to NAS IP:
```bash
cd /volume2/docker
cp .env.example .env
cp .secrets.env.example .secrets.env
chmod 600 .secrets.env
```

Why this matters:

- `.env` holds normal settings (paths, ports, network values).
- `.secrets.env` holds passwords and keys.

## 4. Step 4 - Fill In Your Settings (Most Important Step)

You have two ways to do this step:

1. Use the helper script for the network-related values (recommended for most users)
2. Fill everything manually

In both cases, you still need to open `.env` and `.secrets.env` and verify the final values.

### 4A) Option 1 - Use the helper script for network values

If you want the easiest path, use the helper script first:

```bash
cd /volume2/docker
bash scripts/env-network-autofill.sh
```

If the detected values look correct, apply them:

```bash
bash scripts/env-network-autofill.sh --write
```

The script updates these keys in `.env`: `PROXY_SUBNET`, `INTERNAL_SUBNET`, `VPN_SUBNET`, `LAN_PARENT`, `LAN_SUBNET`, `MACVLAN_SUBNET`, `MACVLAN_GATEWAY`, `MACVLAN_IP_RANGE`, `HOST_MACVLAN_IP`, `PIHOLE_MACVLAN_IP`.
It checks candidate IPs against local interface addresses, ping replies, and neighbor cache before selecting them, and it also checks Docker network subnets to avoid overlap when assigning `PROXY_SUBNET`, `INTERNAL_SUBNET`, and `VPN_SUBNET`.

After that, open both files and review them:

```bash
nano /volume2/docker/.env
nano /volume2/docker/.secrets.env
```

You can usually keep the auto-filled network values if they match your LAN.

### 4B) Option 2 - Fill the network values manually

If you prefer to enter the network values yourself, use these lookup commands first:

```bash
# Show active interfaces and IPv4 addresses (helps pick LAN_PARENT and NAS IP)
ip -br -4 addr

# Show default gateway (MACVLAN_GATEWAY is usually this router IP)
ip route | awk '/default/ {print $3}'

# Show connected route/subnet from NAS side (helps verify LAN_SUBNET/MACVLAN_SUBNET)
ip route | awk '$1 ~ /\// {print $1}'
```

Then edit both files manually:

```bash
nano /volume2/docker/.env
nano /volume2/docker/.secrets.env
```

If you use the manual path, the reference tables below tell you what each value means and where to find it.

### 4C) Safe defaults you can keep for now

- Docker internal subnets (`PROXY_SUBNET`, `INTERNAL_SUBNET`, `VPN_SUBNET`) are usually fine as-is.
- Most ports are already set and usually do not need changing.
- `COMPOSE_PROJECT_NAME` can stay as `homelab` unless you intentionally want a different stack namespace.

### 4D) Values you must verify

| Variable | What it means | How to find it | Command example | Example |
| --- | --- | --- | --- | --- |
| `TZ` | Time zone for all containers | Match your city format from IANA TZ database | `grep '^TZ=' /volume2/docker/.env` | `TZ=America/Toronto` |
| `COMPOSE_PROJECT_NAME` | Compose project namespace used by scripts | Keep `homelab`, or set a custom project name | `grep '^COMPOSE_PROJECT_NAME=' /volume2/docker/.env` | `COMPOSE_PROJECT_NAME=homelab` |
| `DOMAIN_NAME` | Base domain used by DNS/NPM helper scripts | Your DNS zone root (no protocol), for example `domain.com` | `grep '^DOMAIN_NAME=' /volume2/docker/.env` | `DOMAIN_NAME=domain.com` |
| `SUBDOMAIN_*` | App hostname prefixes used by DNS/NPM helper scripts | Set to your preferred names (for example `SUBDOMAIN_JELLYFIN=tvmedia` or `SUBDOMAIN_SONARR=sonarr.download`) | `grep '^SUBDOMAIN_' /volume2/docker/.env` | `SUBDOMAIN_JELLYFIN=tvmedia` |
| `HOMEPAGE_ALLOWED_HOSTS` | Hostname(s) Homepage accepts through reverse proxy | Use your Homepage URL host (comma-separated if multiple) | `grep '^HOMEPAGE_ALLOWED_HOSTS=' /volume2/docker/.env` | `HOMEPAGE_ALLOWED_HOSTS=<SUBDOMAIN_HOMEPAGE>.<DOMAIN_NAME>` |
| `SABNZBD_HOST_WHITELIST` | Hostname(s) SABnzbd accepts through reverse proxy | Use your SABnzbd URL host (comma-separated if multiple) | `grep '^SABNZBD_HOST_WHITELIST=' /volume2/docker/.env` | `SABNZBD_HOST_WHITELIST=<SUBDOMAIN_SABNZBD>.<DOMAIN_NAME>` |
| `LAN_PARENT` | NAS network interface | Interface used by default route (often `eth0`) | `grep '^LAN_PARENT=' /volume2/docker/.env` | `LAN_PARENT=eth0` |
| `MACVLAN_SUBNET` | Your home network block | LAN subnet on your home router | `grep '^MACVLAN_SUBNET=' /volume2/docker/.env` | `MACVLAN_SUBNET=192.168.68.0/24` |
| `MACVLAN_GATEWAY` | Router IP | Usually the default gateway | `grep '^MACVLAN_GATEWAY=' /volume2/docker/.env` | `MACVLAN_GATEWAY=192.168.68.1` |
| `LAN_SUBNET` | LAN range Gluetun should allow | Usually same as `MACVLAN_SUBNET` in this stack | `grep '^LAN_SUBNET=' /volume2/docker/.env` | `LAN_SUBNET=192.168.68.0/24` |
| `MACVLAN_IP_RANGE` | Reserved block for macvlan IPs | Pick small range outside DHCP pool, then confirm saved value | `grep '^MACVLAN_IP_RANGE=' /volume2/docker/.env` | `MACVLAN_IP_RANGE=192.168.68.240/28` |
| `PIHOLE_MACVLAN_IP` | Pi-hole fixed IP | Any free IP inside `MACVLAN_IP_RANGE` | `grep '^PIHOLE_MACVLAN_IP=' /volume2/docker/.env` | `PIHOLE_MACVLAN_IP=192.168.68.241` |
| `HOST_MACVLAN_IP` | NAS-side bridge IP | Free IP on LAN (not used by other devices) | `grep '^HOST_MACVLAN_IP=' /volume2/docker/.env` | `HOST_MACVLAN_IP=192.168.68.239` |

### 4E) How to choose macvlan values without conflicts

1. Find router DHCP range (example: `192.168.68.100-192.168.68.199`).
2. Reserve a high range not used by DHCP (example: `192.168.68.240-192.168.68.254`).
3. Set `MACVLAN_IP_RANGE` to that block (`192.168.68.240/28` usable hosts are typically `.241-.254`).
4. Pick a free Pi-hole IP in that reserved block:
  - `PIHOLE_MACVLAN_IP=192.168.68.241`
5. Pick a free host bridge IP on the same LAN and make sure it does not conflict:
  - `HOST_MACVLAN_IP=192.168.68.239` (common choice in this stack)

If your router uses a different subnet (for example `192.168.1.x`), replace all `192.168.68.x` examples with your own network.

### 4F) Minimum `.secrets.env` values

```env
PIHOLE_PASSWORD=change-this
TS_AUTHKEY=tskey-example
IMMICH_DB_PASSWORD=change-this-too
DUPLICATI_SETTINGS_ENCRYPTION_KEY=change-this-duplicati-key
```

Where do I find these?

- `TS_AUTHKEY`: Tailscale admin -> Settings -> Keys
- `PIHOLE_PASSWORD`, `IMMICH_DB_PASSWORD`, and `DUPLICATI_SETTINGS_ENCRYPTION_KEY`: create strong values yourself

TorGuard WireGuard config file setup (required for Gluetun):

1. Open TorGuard WireGuard guide and follow the config generation steps:
  - https://blog.torguard.net/fun-with-gluetun-how-to-use-torguard-wireguard-in-docker/
2. Download your `wg0.conf` from TorGuard members area.
3. Place it on the NAS at:
  - `/volume2/docker/config/media/gluetun/wg0.conf`
4. Ensure the file is readable by Docker.

How to upload `wg0.conf` to the NAS:

Option A (SCP from your local machine):

```bash
# First create the directory on the NAS
ssh root@YOUR_NAS_IP "mkdir -p /volume2/docker/config/media/gluetun"
scp /path/to/wg0.conf root@YOUR_NAS_IP:/volume2/docker/config/media/gluetun/wg0.conf
```

Option B (copy/paste in NAS shell editor):

First create the directory, then open the file:

```bash
mkdir -p /volume2/docker/config/media/gluetun
nano /volume2/docker/config/media/gluetun/wg0.conf
```

Then paste the full TorGuard-generated config, save, and exit.

Quick permission check:

```bash
ls -l /volume2/docker/config/media/gluetun/wg0.conf
```

TS_AUTHKEY settings (important to avoid auth loops):

1. In Tailscale admin, create an auth key for this NAS stack.
2. Enable `Reusable` (so recreating the container does not break auth).
3. Set a long expiry or no-expiry if your policy allows it.
4. Prefer a scoped key with least-privilege tags instead of full admin key.
5. Do not use an ephemeral key for this persistent NAS deployment.
6. Paste it into `.secrets.env` as `TS_AUTHKEY=...`.

If Tailscale keeps asking to re-authenticate, common causes are:

- non-reusable key used for container redeploys
- expired key
- key removed/revoked in Tailscale admin

Quick check commands:

```bash
# Show required values from .env
grep -E '^(TZ|COMPOSE_PROJECT_NAME|LAN_PARENT|MACVLAN_SUBNET|MACVLAN_GATEWAY|MACVLAN_IP_RANGE|PIHOLE_MACVLAN_IP|HOST_MACVLAN_IP|LAN_SUBNET)=' /volume2/docker/.env

# Confirm required secret keys exist without printing secret values
grep -E '^(PIHOLE_PASSWORD|TS_AUTHKEY|IMMICH_DB_PASSWORD|DUPLICATI_SETTINGS_ENCRYPTION_KEY)=' /volume2/docker/.secrets.env | sed 's/=.*$/=***set***/'

# Confirm TorGuard WireGuard config file is present
test -f /volume2/docker/config/media/gluetun/wg0.conf && echo "wg0.conf found"
```

Keep [compose/helper/hwaccel.ml.yml](../compose/helper/hwaccel.ml.yml) in place even if you don't plan to run the photo stack. The validation script (`scripts/compose.validate.sh`) expects this file to exist, and it is also required by `compose/photo.yml` if you enable the photo stack.

## 5. Step 5 - Install The Macvlan Bridge

Run:

```bash
cd /volume2/docker
sudo bash scripts/docker-macvlan-init.sh --install
```

Verify:

```bash
ip addr show macvlan-host
ip route show dev macvlan-host
cat /volume2/docker/macvlan-status.log
```

Expected result:

- `macvlan-host` exists
- it shows `HOST_MACVLAN_IP`
- route includes `MACVLAN_IP_RANGE`

If this fails:

- Re-check `LAN_PARENT` and all macvlan IP values in `.env`
- Confirm those IPs are not already in use by another device

## 6. Step 6 - Validate The Compose Config

Run:

```bash
cd /volume2/docker
bash scripts/compose.validate.sh
```

Do not continue until this passes.

What this catches:

- syntax mistakes in compose files
- missing or invalid env values
- missing Immich helper file for photo stack

## 7. Step 7 - Start The Stack

Run:

```bash
cd /volume2/docker
sudo bash scripts/docker-compose-up.sh
```

Recommended first run option:

```text
4) All
```

Check containers:

```bash
docker ps --format "table {{.Names}}\t{{.Status}}"
```

Tip:

- First startup may take a few minutes while images download.
- If media stack is included, the startup script now waits for Gluetun to become ready before launching the rest of Gluetun-dependent services.

Check health right away:

```bash
cd /volume2/docker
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

## 8. Step 8 - Configure DNS, HTTPS, and Remote Access

This step should be finished before you start the per-app guide. The normal sequence is:

1. Pi-hole DNS
2. Nginx Proxy Manager
3. Tailscale remote access

After those three are working, move on to Step 9 and configure each app through its normal hostname.

Quick path tip:

There is a script (`scripts/ops/add-all-proxy-dns-hosts.sh`) that creates all Pi-hole DNS records and all NPM proxy hosts in one command.
You still need to create the SSL certificate manually in NPM first (see 8B), but once that is done the script handles everything else for 8A and 8B.
If you plan to use it, you can skip the manual DNS entry in 8A and the manual proxy host creation in 8B — jump straight to the [automation section](#optional-automation-recommended-if-you-want-less-manual-entry) after your certificate is ready.

### 8A) Pi-hole DNS

Open:

```text
http://PIHOLE_MACVLAN_IP/admin
```

Do this:

1. Log in with `PIHOLE_PASSWORD` from `.secrets.env`
2. Pick upstream DNS providers
3. Add local DNS records for your apps

Example local DNS records:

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
| `<SUBDOMAIN_PIHOLE>.<DOMAIN_NAME>` | Pi-hole macvlan IP |

> **Using the automation script?** Skip step 3 (adding DNS records manually). The `add-all-proxy-dns-hosts.sh` script in the automation section of 8B creates all Pi-hole records for you. You still need to complete steps 1 and 2 above.

Tip:

- Why this points to NAS IP: Nginx Proxy Manager listens on NAS port 80/443 in this stack, so service hostnames must resolve to the NAS IP first, then NPM routes to the correct container.
- Hostname labels are fully customizable. Set `SUBDOMAIN_*` values in `.env` if you prefer names like `tvmedia.<DOMAIN_NAME>` instead of `jellyfin.<DOMAIN_NAME>`.
- Multi-level prefixes are supported too. Example: `SUBDOMAIN_SONARR=sonarr.download` becomes `sonarr.download.<DOMAIN_NAME>`.
- CNAME is also valid if you prefer cleaner management. Example pattern:
  - `<SUBDOMAIN_NPM>.<DOMAIN_NAME>` -> A record -> NAS IP
  - `<SUBDOMAIN_JELLYFIN>.<DOMAIN_NAME>` -> CNAME -> `<SUBDOMAIN_NPM>.<DOMAIN_NAME>`
  - `<SUBDOMAIN_SONARR>.<DOMAIN_NAME>` -> CNAME -> `<SUBDOMAIN_NPM>.<DOMAIN_NAME>`
  - repeat for other app hostnames
- For non-public/local use only, names like `jellyfin.home` also work in Pi-hole local DNS.

### 8B) Nginx Proxy Manager

Open:

```text
http://NAS_IP:81
```

Do this:

1. Change default admin login immediately
2. Add your Cloudflare DNS-01 wildcard certificate first
3. Create proxy hosts after the certificate is ready

Cloudflare DNS-01 setup (recommended normal path):

1. In Cloudflare dashboard, open your domain.
2. Go to `My Profile` -> `API Tokens` -> `Create Token`.
3. Start from the `Edit zone DNS` template.
4. Limit the token to your homelab zone only.
5. Create the token and copy it.
6. In NPM, go to `SSL Certificates` -> `Add SSL Certificate` -> `Let's Encrypt`.
7. Enter these values:
  - Domain Names: `*.<DOMAIN_NAME>` and `<DOMAIN_NAME>`
  - Email Address: your real email
  - Use a DNS Challenge: enabled
  - DNS Provider: Cloudflare
  - Credentials File Content:

```text
dns_cloudflare_api_token = YOUR_CLOUDFLARE_API_TOKEN
```

8. Save and wait for the certificate to be issued.
9. After the certificate is ready, create your proxy hosts.

Important wildcard scope rule:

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
| Admin group (example `homepage.admin.<DOMAIN_NAME>`) | `*.admin.<DOMAIN_NAME>`, `admin.<DOMAIN_NAME>` |

Tip: you can include multiple groups in one certificate. Just add every wildcard/root pair you actually use.

About automation:

- The helper scripts in this repo create Pi-hole DNS records and NPM proxy hosts.
- They do not create or renew NPM certificates.
- Certificate issuance is still done in NPM and uses the Cloudflare DNS token there.
- After the certificate exists, the scripts can attach it to proxy hosts using `--npm-cert-id`.

Why this is the recommended path:

- it works without opening router ports for certificate issuance
- it gives you one wildcard cert for all homelab subdomains
- it lets you use the same hostnames locally and over Tailscale
- it keeps Cloudflare API credentials inside NPM instead of spreading them into helper scripts

Forwarding rules:

| App | Forward host | Port |
| --- | --- | --- |
| Sonarr | `gluetun` | `8989` |
| Radarr | `gluetun` | `7878` |
| Prowlarr | `gluetun` | `9696` |
| qBittorrent | `gluetun` | `8085` |
| SABnzbd | `gluetun` | `8080` |
| Jellyfin | `jellyfin` | `8096` |
| Overseerr | `seerr` | `5055` |
| Immich | `immich-server` | `2283` |
| Home Assistant | `NAS_IP` | `8123` |

Why some apps use `gluetun`:

- Those apps run through Gluetun's network namespace by design.

Optional automation (recommended if you want less manual entry):

You can auto-create Pi-hole DNS + NPM proxy hosts with one command.
This helper uses the CNAME model:

- A record: `<SUBDOMAIN_NPM>.<DOMAIN_NAME>` -> `NAS_IP`
- CNAME records: app hostnames -> `<SUBDOMAIN_NPM>.<DOMAIN_NAME>`

The helper reads `SUBDOMAIN_*` values from `.env`, so you can rename app hostnames once and reuse them everywhere.
It also reads `DOMAIN_NAME` from `.env`, so `--domain` is optional if you keep that value updated.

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

Example for your current domain style:

```bash
cd /volume2/docker
bash scripts/ops/add-all-proxy-dns-hosts.sh \
  --dns-target 192.168.68.10 \
  --npm-subdomain npm \
  --npm-email your-npm-admin-email \
  --npm-password 'your-npm-admin-password' \
  --npm-cert-id 1 \
  --update-existing \
  --apply
```

Tip:

- Run the same command once without `--apply` first to preview changes.
- Replace `--npm-cert-id 1` with your real NPM certificate id.
- Keep `--update-existing` when you want the script to fix already-created NPM hosts.

Troubleshooting if NPM hosts are created but Pi-hole DNS stays empty:

- Cause: Pi-hole DNS backend mismatch (legacy CLI vs newer image behavior), or Pi-hole was not recreated yet after config updates.
- Quick fix: pull latest repo changes, recreate Pi-hole, then rerun the bulk script.

```bash
cd /volume2/docker
docker compose --env-file .env --env-file .secrets.env \
  -f compose/base.yml -f compose/core.yml up -d pihole

bash scripts/ops/add-all-proxy-dns-hosts.sh \
  --dns-target NAS_IP \
  --npm-subdomain npm \
  --npm-email NPM_ADMIN_EMAIL \
  --npm-password 'NPM_ADMIN_PASSWORD' \
  --npm-cert-id 1 \
  --update-existing \
  --apply

docker exec pihole sh -c "echo 'A records:'; cat /etc/pihole/custom.list 2>/dev/null; echo; echo 'CNAME records:'; cat /etc/dnsmasq.d/05-pihole-custom-cname.conf 2>/dev/null"
```

### 8C) Tailscale

Goal:

- Access your homelab services remotely using the same hostnames (for example `<SUBDOMAIN_JELLYFIN>.<DOMAIN_NAME>`).

Before you start:

```bash
cd /volume2/docker
grep -E '^(COMPOSE_PROJECT_NAME|LAN_SUBNET|MACVLAN_SUBNET|PIHOLE_MACVLAN_IP|HOST_MACVLAN_IP)=' .env
docker exec tailscale tailscale status
```

What these values mean:

- `LAN_SUBNET`: your NAS LAN subnet where NPM/NAS IP lives
- `MACVLAN_SUBNET`: subnet used by Pi-hole macvlan IP
- `PIHOLE_MACVLAN_IP`: DNS server IP you will use in Tailscale DNS settings

Step-by-step:

1. Make sure Tailscale container is online:

```bash
docker exec tailscale tailscale status
```

Optional helper (recommended):

```bash
cd /volume2/docker
bash scripts/ops/tailscale-setup.sh
bash scripts/ops/tailscale-setup.sh --apply
```

This helper reads `LAN_SUBNET`, `MACVLAN_SUBNET`, and `PIHOLE_MACVLAN_IP` from `.env`, builds the correct `tailscale up` command, and prints the DNS settings you still need to apply in Tailscale admin.

2. Advertise the required subnet routes from NAS:

```bash
# If LAN_SUBNET and MACVLAN_SUBNET are the same, advertise one subnet.
# If they are different, advertise both.
docker exec tailscale tailscale up --accept-dns=false --accept-routes=false --advertise-routes=LAN_SUBNET,MACVLAN_SUBNET --hostname=mynas
```

Replace `LAN_SUBNET` and `MACVLAN_SUBNET` with real values from `.env`.

Example (different subnets):

```bash
docker exec tailscale tailscale up --accept-dns=false --accept-routes=false --advertise-routes=192.168.68.0/24,192.168.71.0/24 --hostname=mynas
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
- enable subnet routes/LAN access in Tailscale app (wording varies by platform)
- set Android `Private DNS` to Off or Automatic (not strict hostname mode)
- disable browser Secure DNS/DoH if hostname lookups still fail

5. Validate from NAS first (must pass before client testing):

```bash
dig @PIHOLE_MACVLAN_IP <SUBDOMAIN_JELLYFIN>.<DOMAIN_NAME> +short
```

6. Validate from remote client:

- open `http://PIHOLE_MACVLAN_IP/admin` (proves DNS server is reachable over Tailscale)
- then open your service URL, for example `https://<SUBDOMAIN_JELLYFIN>.<DOMAIN_NAME>`

Common issues and fixes:

- `communication error to PIHOLE_MACVLAN_IP#53`: route not approved, subnet missing from advertised routes, or wrong Pi-hole IP.
- `ERR_CONNECTION_REFUSED` on service domain: DNS resolved, but NPM target IP/port is not reachable over advertised subnets.
- Internet fails when Tailscale is enabled: Pi-hole was probably set as global DNS too early; keep global DNS unchanged and use Split DNS for your homelab domain first.
- `tailscale up` complains about non-default flags: rerun command including all existing non-default flags exactly as suggested by Tailscale.

If remote access still fails after Tailscale setup, check NPM and container health again:

```bash
cd /volume2/docker
bash scripts/ops/container-health.sh
docker logs --tail 80 npm
```

## 9. Step 9 - Configure Each App

Do this only after Step 8 is complete and you can successfully reach your services through Pi-hole and NPM.

Use the dedicated guide:

- [APP-CONFIG.md](APP-CONFIG.md)

Important access note:

- qBittorrent, SABnzbd, Sonarr, Radarr, and Prowlarr are intentionally not exposed directly on your LAN.
- The normal setup path is: finish Pi-hole + NPM + SSL + Tailscale first, then configure those apps through their NPM hostnames.
- If NPM is not working yet, stop here and go back to Step 8 before continuing with the app guide.

Recommended order:

1. Jellyfin
2. qBittorrent
3. SABnzbd
4. Sonarr
5. Radarr
6. Prowlarr
7. Overseerr
8. Bazarr
9. Immich
10. Utility apps

Why this order:

- access, DNS, proxy, SSL, and remote access are already finished in Step 8
- downloader and ARR configuration works best after their normal hostnames are already reachable

## 10. Step 10 - Turn On Monitoring, Safety Checks, and Backups

### 10A) Verify VPN kill switch

```bash
cd /volume2/docker
bash scripts/ops/vpn-leak-test.sh
```

Pass means qBittorrent is routed through Gluetun and not exposing your host public IP.

### 10B) Add Uptime Kuma monitors

Suggested monitors:

| Monitor | Type | Target |
| --- | --- | --- |
| Pi-hole DNS | DNS | `PIHOLE_MACVLAN_IP:53` |
| Gluetun | HTTP | `http://gluetun:8000/v1/vpn/status` |
| Jellyfin | HTTP | `http://jellyfin:8096/health` |
| Immich | HTTP | `http://immich-server:2283/api/server/ping` |
| NPM 80 | TCP | `npm:80` |
| NPM 443 | TCP | `npm:443` |

Tip:

- Replace placeholder values with your actual IPs from `.env` before saving monitors.

### 10C) Verify backup readiness

```bash
cd /volume2/docker
bash scripts/ops/backup-verify.sh
```

### 10D) Configure Duplicati backup jobs

Recommended jobs:

| Job | Source |
| --- | --- |
| `docker-configs` | `/volume2/docker/config`, `/volume2/docker/compose`, `/volume2/docker/.env` |
| `photos-library` | your `PHOTOS_ROOT`, example: `/volume1/photos` |
| `media-library` | your media path under `MEDIA_ROOT`, example: `/volume1/docker-media/data/media` |

## 11. Step 11 - Final Acceptance Checklist

You are done when all checks below are true:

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

