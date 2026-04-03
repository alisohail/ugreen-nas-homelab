# Backup and Restore Guide

Return to [README](../README.md).


---

## Table of Contents

1. [1. What to back up](#1-what-to-back-up)
2. [2. Recommended backup layout](#2-recommended-backup-layout)
3. [3. Manual archive example](#3-manual-archive-example)
4. [4. Duplicati recommendations](#4-duplicati-recommendations)
5. [5. Immich note](#5-immich-note)
6. [6. Backup verification](#6-backup-verification)
7. [7. Restore order](#7-restore-order)
8. [8. Restore checklist](#8-restore-checklist)


---

## 1. What to back up

🧾 Back up these at minimum:

- `/volume1/docker/docker-compose/.env`
- `/volume1/docker/docker-compose/.secrets.env`
- `/volume1/docker/docker-compose/update.log` (if you use `scripts/ops/update-one-container.sh` and want upgrade audit history)
- `/volume1/docker/docker-compose/compose/`
- `/volume1/docker/config/`
- `/volume2/nas-backup/`
- `the path from PHOTOS_ROOT` if using Immich photo storage, for example `/volume2/photos/`
- `the media library under HHD_VOLUME_ROOT + MEDIA_ROOT` if you want the actual media files backed up too, for example `/volume2/docker-media/data/media/`

⚠️ Important: `.env` now contains hostname-routing settings too, including `DOMAIN_NAME`, `SUBDOMAIN_*`, and `SABNZBD_HOST_WHITELIST`. If those values are lost, your Pi-hole and NPM hostnames may stop matching the proxy configuration you expect.


---

## 2. Recommended backup layout

🧭 Use more than one backup job:

| Job | Source |
| --- | --- |
| `docker-configs` | `/volume1/docker/config`, `/volume1/docker/docker-compose/compose`, `/volume1/docker/docker-compose/.env`, `/volume1/docker/docker-compose/.secrets.env`, optional `/volume1/docker/docker-compose/update.log` |
| `photos-library` | `your PHOTOS_ROOT path, for example /volume2/photos` |
| `media-library` | `your media library path under MEDIA_ROOT, for example /volume2/docker-media/data/media` |

> ⚠️ Do not keep your only backup on the same NAS.


---

## 3. Manual archive example

▶️ Manual archive command:

```bash
tar -czf /volume2/nas-backup/docker-config-$(date +%F).tar.gz \
  /volume1/docker/docker-compose/.env \
  /volume1/docker/docker-compose/.secrets.env \
  /volume1/docker/docker-compose/update.log \
  /volume1/docker/docker-compose/compose \
  /volume1/docker/config
```

💡 If `update.log` does not exist yet, remove that line from the command.


---

## 4. Duplicati recommendations

💡 Recommended settings:

- source paths inside Duplicati should use the same mounted NAS paths, such as `/volume1/docker/config`, `/volume1/docker/docker-compose`, `/volume2/photos`, and `/volume2/docker-media/data/media`
- local destination paths can use `/backups/...`, `/volume1/...`, or `/volume2/...` depending on where you want the backup data stored
- if you want the default `/backups` mount to point somewhere else, change `BACKUP_ROOT` in `.env` and recreate the Duplicati container
- encryption enabled
- retention keeps multiple versions
- daily config backups
- periodic remote verification
- destination on another disk, another NAS, or cloud storage


---

## 5. Immich note

▶️ For the safest Immich backup, create a Postgres dump as well:

```bash
docker exec immich-postgres pg_dump -U immich -d immich > /volume2/nas-backup/immich-$(date +%F).sql
```

⚠️ You still need the media files and upload files. The database dump alone is not enough.


---

## 6. Backup verification

▶️ Run:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/backup-verify.sh
```

✅ This checks:

- required backup paths exist
- backup root is writable
- backup root has free space
- recent backup artifact exists
- backup-related containers are healthy enough to trust
- your custom domain-routing env values are still present and valid once you run `bash scripts/compose.validate.sh`


---

## 7. Restore order

🧭 Restore in this order:

1. Restore `/volume1/docker/docker-compose/`
2. Restore `/volume1/docker/config/`
3. Restore `/volume2/photos/` and any media folders
4. Run `chmod +x /volume1/docker/docker-compose/scripts/*.sh /volume1/docker/docker-compose/scripts/ops/*.sh`
5. Re-apply secure permissions for `.secrets.env`
6. Sync any newer missing `.env` and `.secrets.env` keys from the current repo templates
7. Reinstall macvlan bridge
8. Run validation
9. Start the stack

▶️ Restore commands:

```bash
cd /volume1/docker/docker-compose
chmod +x ./scripts/*.sh ./scripts/ops/*.sh
chmod 600 .secrets.env
bash scripts/ops/env-sync-missing-keys.sh
sudo bash scripts/docker-macvlan-init.sh --install
bash scripts/compose.validate.sh
sudo bash scripts/docker-compose-up.sh
```

🔎 Preview (view-only, no file changes):

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/env-sync-missing-keys.sh
```

✅ Apply (writes missing keys into local env files):

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/env-sync-missing-keys.sh --apply
```

✅ After stack startup, run:

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/container-health.sh
bash scripts/ops/preflight-full.sh
```


---

## 8. Restore checklist

✅ After restore, verify:

- `bash scripts/compose.validate.sh` passes
- `bash scripts/ops/env-sync-missing-keys.sh` reports no missing keys
- `docker ps` shows expected containers
- `bash scripts/ops/container-health.sh` shows expected running/healthy state
- Pi-hole answers DNS on the IP set in `PIHOLE_MACVLAN_IP`
- NPM still has its proxy hosts and certificates
- your restored `.env` still contains the intended `DOMAIN_NAME` and `SUBDOMAIN_*` values
- custom hostnames such as `<SUBDOMAIN_JELLYFIN>.<DOMAIN_NAME>` still resolve to the expected NAS IP or CNAME target
- Tailscale reconnects
- Immich can see the existing photos
- Home Assistant opens normally
- Uptime Kuma still has its monitors
- if you use automated per-container updates, `update.log` is restored and still readable
