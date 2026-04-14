# Update and Extension Strategy

Return to [README](../README.md).

This guide is the single source of truth for:

- updating existing containers safely
- extending the stack with new services
- adding a brand new compose stack file

🧭 Use this page for all change-management tasks.


---

## Table of Contents

1. [1. Why pin versions](#1-why-pin-versions)
2. [2. Baseline first-time workflow](#2-baseline-first-time-workflow)
3. [3. Quick decision map](#3-quick-decision-map)
4. [4. Method A: update one container](#4-method-a-update-one-container)
5. [5. Method B: update a stack group](#5-method-b-update-a-stack-group)
6. [6. Method C: add new service to existing stack](#6-method-c-add-new-service-to-existing-stack)
7. [7. Method D: add a brand new stack file](#7-method-d-add-a-brand-new-stack-file)
8. [8. Practical example: add and maintain Diun](#8-practical-example-add-and-maintain-diun)
9. [9. Final safety checklist](#9-final-safety-checklist)


---

## 1. Why pin versions

⚠️ Floating tags like `latest` are easy for first boot but risky later.

✅ Pinned values help you:

- keep behavior reproducible across restarts and restores
- upgrade intentionally instead of accidentally
- rollback faster when something breaks

💡 This repo supports `tag` and `tag@digest` style values. `tag@digest` is best for reproducibility.


---

## 2. Baseline first-time workflow

### Step 1: Get healthy first

▶️ Run baseline checks before any change.

```bash
cd /volume1/docker/docker-compose
bash scripts/compose.validate.sh
bash scripts/ops/container-health.sh
bash scripts/ops/preflight-full.sh
bash scripts/ops/backup-verify.sh
```

### Step 2: Freeze currently running versions

✅ Capture a known-good version snapshot.

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/print-image-lock-env.sh
```

Paste output into `.env`, then run:

```bash
bash scripts/compose.validate.sh
bash scripts/docker-compose-restart.sh
bash scripts/ops/container-health.sh
```


---

## 3. Quick decision map

🧭 Use this map to pick the right method quickly:

| What you are changing | Recommended method | Main script |
| --- | --- | --- |
| One container version only | [Method A](#4-method-a-update-one-container) | `scripts/ops/update-one-container.sh` |
| Several containers in one stack | [Method B](#5-method-b-update-a-stack-group) | `scripts/docker-compose-restart.sh` |
| Add a service to core/media/photo/utility | [Method C](#6-method-c-add-new-service-to-existing-stack) | `scripts/compose.validate.sh` + restart helpers |
| Create a new compose stack file | [Method D](#7-method-d-add-a-brand-new-stack-file) | register file in startup/restart/validate scripts |


---

## 4. Method A: update one container

🛠️ Best for low blast-radius updates.

### Recommended automated path

▶️ Fastest safe path for one-container updates.

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/update-one-container.sh <container-name> <new-version>
```

Examples:

```bash
bash scripts/ops/update-one-container.sh diun v4.31.0
bash scripts/ops/update-one-container.sh diun v4.31.0@sha256:4102bf5d788fd0580ee5adb367cf48fc269a154b8fd284e6315e0dd8b24bb03c
```

💡 What this script does:

- updates the correct image env key in `.env`
- runs `scripts/compose.validate.sh`
- runs `scripts/ops/safe-recreate-container.sh <container-name>`
- prints health/logs
- appends records to `update.log` (`started`, `success`, `rolled_back`, `failed`)

### If update fails

🛠️ Use logs and targeted health checks first.

```bash
docker logs --tail 120 <container-name>
bash scripts/ops/container-health.sh <container-name>
```

The helper will rollback env value automatically when validation fails.

### Script touchpoints for Method A

💡 Usually no script edits are needed for routine one-container updates.

Review these only if behavior is missing:

- `scripts/ops/update-one-container.sh` if the container name is unsupported in its mapping table
- `scripts/ops/print-image-lock-env.sh` if you want freeze output for that container


---

## 5. Method B: update a stack group

🧭 Use this when several related services change together.

### Step 1: Edit only the needed image variables in `.env`

⚙️ Keep scope small to reduce risk.

Examples: `SONARR_IMAGE_TAG`, `RADARR_IMAGE_TAG`, `DIUN_IMAGE_TAG`.

### Step 2: Validate before restart

✅ Confirm config integrity before recycling services.

```bash
cd /volume1/docker/docker-compose
bash scripts/compose.validate.sh
bash scripts/ops/container-health.sh
```

### Step 3: Restart affected stack/containers

▶️ Restart only what changed when possible.

```bash
bash scripts/docker-compose-restart.sh
```

or targeted:

```bash
bash scripts/docker-compose-restart.sh sonarr radarr
```

### Stack mapping quick reference

🧭 Pick the smallest matching restart scope.

| If you changed | Restart choice |
| --- | --- |
| ARR, downloaders, Jellyfin, Gluetun | `1) ARR Stack (core + media)` |
| Immich services | `2) Photos (core + photo)` |
| Utility apps (`homeassistant`, `duplicati`, `uptime-kuma`, `diun`) | `3) Utility (core + utility)` |
| Core services or mixed stack changes | `4) All` |

### Step 4: Post-update checks

✅ Verify health, safety checks, and backups.

```bash
bash scripts/ops/container-health.sh
bash scripts/ops/preflight-full.sh
bash scripts/ops/backup-verify.sh
```

If Gluetun/qBittorrent changed:

```bash
bash scripts/ops/vpn-leak-test.sh
```

### Script touchpoints for Method B

💡 Group updates usually use existing scripts as-is.

Review these when the group update flow does not include your target services:

- `scripts/docker-compose-restart.sh` for restart menu/group coverage
- `scripts/docker-compose-up.sh` if first-run installer flow should include a newly introduced group
- `scripts/compose.validate.sh` if new required env validation rules were introduced


---

## 6. Method C: add new service to existing stack

🧩 Method C is for adding one new service safely.

### Step 1: Choose correct compose file

🧭 Place services in the right stack domain.

- `compose/core.yml`
- `compose/media.yml`
- `compose/photo.yml`
- `compose/utility.yml`

### Step 2: Add service with safe defaults

✅ Prefer restart policy + healthcheck defaults.

- `restart: unless-stopped`
- healthcheck when supported
- `deunhealth.restart.on.unhealthy=true` label when desired

### Step 3: Wire config and update policy

⚙️ Add pinning hooks if the service will be maintained long-term.

If service should be pin-capable:

1. use env-variable image tag in compose
2. add tag variable to `.env.example`
3. add container mapping in `scripts/ops/print-image-lock-env.sh`

### Step 4: Add any new env keys safely

▶️ Sync new keys without overwriting existing values.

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

### Step 5: Validate and deploy only changed service

▶️ Validate, recreate target only, then confirm health.

```bash
bash scripts/compose.validate.sh
bash scripts/ops/safe-recreate-container.sh <container-name>
bash scripts/ops/container-health.sh <container-name>
```

### Step 6: script touchpoints for new containers

🧭 When you introduce a new container, review these scripts on purpose:

| Script | Update needed when |
| --- | --- |
| `scripts/ops/print-image-lock-env.sh` | Service should support image pinning/freezing via `*_IMAGE_TAG` |
| `scripts/ops/update-one-container.sh` | You want one-command upgrades for that container |
| `scripts/docker-compose-up.sh` | Service is in a new stack file, or installer flow must include it |
| `scripts/docker-compose-restart.sh` | Service is in a new stack file, or restart menu/flow must include it |
| `scripts/compose.validate.sh` | New stack file or new required env validation rules are added |
| `scripts/ops/container-health.sh` | Health output needs custom handling for the new service |
| `scripts/ops/backup-verify.sh` | Service adds important data paths/backup prerequisites |
| `scripts/ops/add-all-proxy-dns-hosts.sh` | Service is user-facing behind NPM and should be auto-managed |
| `scripts/ops/pihole-dns-setup.sh` | Service hostname should be auto-added to Pi-hole local DNS |

⚠️ Minimum rule: if a helper script has a static service map/table, add the new container there if you expect that helper to manage it.

### Step 7: update docs and checks

📝 Step 7: update docs and checks

Review and update when needed:

- [SETUP.md](SETUP.md)
- [APP-CONFIG.md](APP-CONFIG.md)
- [OPERATIONS.md](OPERATIONS.md)
- [BACKUP.md](BACKUP.md)

If exposed via domain, also update hostname guidance and automation references.


---

## 7. Method D: add a brand new stack file

🧩 Start from [compose/_stack-template.yml.example](../compose/_stack-template.yml.example).

🧭 Then do all of these:

1. create `compose/<name>.yml`
2. add `.env` and `.secrets.env` variables
3. register file in `scripts/docker-compose-up.sh`
4. register file in `scripts/docker-compose-restart.sh`
5. register file in `scripts/compose.validate.sh`
6. verify health output still useful in `scripts/ops/container-health.sh`
7. verify recreate flow in `scripts/ops/safe-recreate-container.sh`
8. update docs for setup/operations/backup as required

### Script touchpoints for Method D

⚙️ Brand-new stack files require script registration in all lifecycle helpers:

- `scripts/docker-compose-up.sh`
- `scripts/docker-compose-restart.sh`
- `scripts/compose.validate.sh`

💡 And usually require review of operational helpers:

- `scripts/ops/container-health.sh`
- `scripts/ops/backup-verify.sh` (if new persistent data is introduced)
- `scripts/ops/print-image-lock-env.sh` and `scripts/ops/update-one-container.sh` (if new containers should support pin/update automation)


---

## 8. Practical example: add and maintain Diun

### Add Diun

▶️ Configure env values, then deploy.

Default schedule in this repo:

- Diun checks and email notifications run weekly on Sunday at 00:00 (`0 0 * * 0`).
- Schedule source: `.env` -> `DIUN_WATCH_SCHEDULE` (used by `compose/utility.yml`).
- If you want daily or another cadence, change `.env` and recreate `diun`.

1. Set in `.env`: `DIUN_NOTIF_MAIL_HOST`, `DIUN_NOTIF_MAIL_PORT`, `DIUN_NOTIF_MAIL_FROM`, `DIUN_NOTIF_MAIL_TO`, optional `DIUN_NOTIF_MAIL_USERNAME`, optional `DIUN_NOTIF_MAIL_TEMPLATETITLE`
2. Set in `.secrets.env`: `DIUN_NOTIF_MAIL_PASSWORD`
3. Validate + deploy:

```bash
cd /volume1/docker/docker-compose
bash scripts/compose.validate.sh
bash scripts/ops/safe-recreate-container.sh diun
bash scripts/ops/container-health.sh diun
docker logs --tail 120 diun
```

### Keep Diun updated later

▶️ Use the one-container update helper.

```bash
cd /volume1/docker/docker-compose
bash scripts/ops/update-one-container.sh diun <new-version>
```

### Freeze after good state

✅ Save the final pinned version after verification.

```bash
bash scripts/ops/print-image-lock-env.sh
```

Copy generated `DIUN_IMAGE_TAG=...` into `.env`.


---

## 9. Final safety checklist

🧾 Before changing anything:

- [ ] backup path and artifacts are healthy
- [ ] `bash scripts/compose.validate.sh` passes
- [ ] you know exactly which service(s) are changing

✅ After changing:

- [ ] `bash scripts/ops/container-health.sh` looks healthy
- [ ] critical UIs still open
- [ ] VPN leak check still passes if download stack changed
- [ ] backup verification still passes

⚠️ If hostname/domain values changed (`DOMAIN_NAME`, `SUBDOMAIN_*`, `SABNZBD_HOST_WHITELIST`):

- [ ] rerun host automation scripts (`add-all-proxy-dns-hosts.sh`, `pihole-dns-setup.sh`) as needed
- [ ] verify service domains resolve and route correctly
