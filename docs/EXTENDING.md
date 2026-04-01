# Extending The Stack

Return to [README](../README.md).

Use this checklist whenever you add a new service or a brand new stack file.

The goal is simple: do not add a container in one place and forget the scripts, docs, backup checks, or image-lock workflow.

## Table of Contents

1. [1. If you add a service to an existing stack](#1-if-you-add-a-service-to-an-existing-stack)
2. [2. Decide update policy for the new service](#2-decide-update-policy-for-the-new-service)
3. [3. Decide if the service needs backup coverage](#3-decide-if-the-service-needs-backup-coverage)
4. [4. Decide if the service needs docs changes](#4-decide-if-the-service-needs-docs-changes)
5. [5. If it is a VPN-sidecar service](#5-if-it-is-a-vpn-sidecar-service)
6. [6. Validate after adding the service](#6-validate-after-adding-the-service)
7. [7. If you add a brand new stack file](#7-if-you-add-a-brand-new-stack-file)
8. [8. Minimum future-addition checklist](#8-minimum-future-addition-checklist)

## 1. If you add a service to an existing stack

### 1. Add the service to the correct compose file

Put it in the correct stack file:

- `compose/core.yml` for base infrastructure
- `compose/media.yml` for ARR, downloaders, and media apps
- `compose/photo.yml` for Immich-related services
- `compose/utility.yml` for monitoring, backup, and admin apps

Use these defaults unless you have a real reason not to:

- `restart: unless-stopped`
- healthcheck if the app supports one
- `deunhealth.restart.on.unhealthy=true` label if you want auto-restart on unhealthy state

## 2. Decide update policy for the new service

Pick one update model on purpose:

### Manual update model

Use this for critical services such as:

- VPN components
- downloaders
- ARR apps
- DNS
- reverse proxy
- home automation

If you want manual control:

1. parameterize the image tag in the compose file
2. add the matching variable name to `.env.example`
3. add the container-to-variable mapping in `scripts/ops/print-image-lock-env.sh`

Example pattern:

```yaml
image: example/service:${MY_SERVICE_IMAGE_TAG:-latest}
```

Then add this to `.env.example`:

```env
# MY_SERVICE_IMAGE_TAG=
```

Then add this to `scripts/ops/print-image-lock-env.sh`:

```bash
[my-service]=MY_SERVICE_IMAGE_TAG
```

### Watchtower-managed model

Use this only for low-risk apps.

If you want Watchtower to update it automatically, add:

```yaml
labels:
  - com.centurylinklabs.watchtower.enable=true
```

Do not also pretend it is manually pinned unless that is an intentional fallback strategy.

## 3. Decide if the service needs backup coverage

If the new service stores important data or configuration, update backup coverage.

Check these places:

1. its config/data path in the compose file
2. [BACKUP.md](BACKUP.md)
3. `scripts/ops/backup-verify.sh` if you want the backup readiness check to validate its path or container

Examples of services that should be added to backup docs/checks:

- databases
- dashboard/config apps
- request systems
- automation tools with local state

## 4. Decide if the service needs docs changes

Update the relevant docs when needed:

- [SETUP.md](SETUP.md) if first-run setup changes
- [APP-CONFIG.md](APP-CONFIG.md) if the service has a web UI or app-level config steps
- [OPERATIONS.md](OPERATIONS.md) if there are new health checks, restart expectations, or operational commands
- [BACKUP.md](BACKUP.md) if the service adds important persistent state
- [UPDATE-STRATEGY.md](UPDATE-STRATEGY.md) if it changes update-risk policy

If the app is exposed through NPM, also update all user-facing access guidance that matters:

- NPM forwarding examples and proxy-host tables
- Pi-hole Local DNS examples if users should create a hostname for it
- Tailscale/Split DNS notes if users should reach it remotely by the same domain
- Cloudflare wildcard/domain examples if the service changes certificate or hostname guidance

Use the shared hostname model for new services instead of hardcoding names in docs or scripts:

- add `SUBDOMAIN_<SERVICE_NAME>` to `.env.example`
- build user-facing hostnames as `<SUBDOMAIN_<SERVICE_NAME>>.<DOMAIN_NAME>` in docs/examples
- if the app needs a host allowlist env var, default it from the same pattern in compose
- update validation if the new variable must be checked centrally
- if you introduce a new grouped hostname pattern like `service.download`, update NPM certificate guidance so users know they also need `*.download.<DOMAIN_NAME>` coverage

## 5. If it is a VPN-sidecar service

If the service runs behind Gluetun:

1. use `network_mode: 'service:gluetun'`
2. add its UI or inbound port to Gluetun `FIREWALL_INPUT_PORTS` if needed
3. add an NPM proxy-host example for it
4. add its domain to Pi-hole local DNS examples if users should reach it by domain
5. document the correct hostname behavior in app docs
6. if you use grouped hostnames, prefer multi-level prefixes such as `service.download` via `SUBDOMAIN_<SERVICE>` instead of hardcoded full domains

Remember:

- sidecar apps use Gluetun's network namespace
- other containers may need to reach them via `localhost` or `gluetun`, depending on where the caller runs
- user-facing browsers should usually reach them through NPM hostnames, not direct NAS ports

## 6. Validate after adding the service

Always run:

```bash
cd /volume2/docker/docker-compose
bash scripts/compose.validate.sh
```

Then restart the affected stack and verify health.

Use the container health helper for a quick status view:

```bash
bash scripts/ops/container-health.sh
```

If the new service touches downloads or VPN behavior, also run:

```bash
bash scripts/ops/vpn-leak-test.sh
```

If it adds new data worth protecting, also run:

```bash
bash scripts/ops/backup-verify.sh
```

After all relevant changes, the simplest final check is:

```bash
bash scripts/ops/preflight-full.sh
```

If the service is remote-access relevant, also re-check:

```bash
bash scripts/ops/tailscale-setup.sh
docker logs --tail 80 npm
```

## 7. If you add a brand new stack file

Start with [compose/_stack-template.yml.example](../compose/_stack-template.yml.example).

Then update all of these:

1. create `compose/<name>.yml`
2. add needed `.env` and `.secrets.env` variables
3. register the file in `scripts/docker-compose-up.sh`
4. register the file in `scripts/docker-compose-restart.sh`
5. register the file in `scripts/compose.validate.sh`
6. decide whether `scripts/ops/container-health.sh` output or troubleshooting docs need updates
7. decide whether `scripts/ops/safe-recreate-container.sh` examples or troubleshooting docs need updates
8. update docs if users need to know how to set it up or operate it

## 8. Minimum future-addition checklist

Use this every time:

- [ ] compose file updated
- [ ] restart policy set intentionally
- [ ] healthcheck added if possible
- [ ] deunhealth label added if desired
- [ ] Watchtower decision made explicitly
- [ ] image tag variable added if service should support manual pinning
- [ ] `scripts/ops/print-image-lock-env.sh` updated if service is pin-capable
- [ ] `.env.example` updated if new env vars were introduced
- [ ] `DOMAIN_NAME` and `SUBDOMAIN_*` conventions reused instead of hardcoded domains
- [ ] `scripts/ops/container-health.sh` still gives useful output for the new service
- [ ] `scripts/ops/safe-recreate-container.sh` still works for the new service
- [ ] backup docs/checks updated if new persistent data exists
- [ ] setup/app/operations docs updated if user-facing behavior changed
- [ ] NPM/Pi-hole/Tailscale docs updated if the service is remotely exposed by domain
- [ ] central validation updated if new hostname/env rules were introduced
- [ ] `bash scripts/compose.validate.sh` passes

If you follow that checklist, future additions should not break the operational model added in this repo.