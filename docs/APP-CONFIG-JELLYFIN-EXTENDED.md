# Jellyfin Extended Setup Guide

Return to [APP-CONFIG.md](APP-CONFIG.md).

This is an optional, advanced Jellyfin guide for users who want better transcoding performance and better remote playback behavior.

If you only need basic setup, use the normal Jellyfin section in [APP-CONFIG.md](APP-CONFIG.md).


---

## Table of Contents

1. [Before You Start](#1-before-you-start)
2. [Enable Intel Quick Sync (QSV)](#2-enable-intel-quick-sync-qsv)
3. [Configure Jellyfin Transcoding Settings](#3-configure-jellyfin-transcoding-settings)
4. [Configure Trickplay Thumbnails](#4-configure-trickplay-thumbnails)
5. [Verify Hardware Transcoding Is Working](#5-verify-hardware-transcoding-is-working)
6. [Optional: Fix Client Connection URI](#6-optional-fix-client-connection-uri)
7. [Optional: Fire TV + Kodi Passthrough](#7-optional-fire-tv--kodi-passthrough)
8. [Common Problems](#8-common-problems)


---

## 1. Before You Start

This repo already mounts Intel GPU devices for Jellyfin in compose.
The key you may need is the render group ID.

You can find your current Jellyfin service config in:

- `compose/media.yml`

Important values in this stack:

- `JELLYFIN_RENDER_GROUP_ID` in `.env`
- Jellyfin config path: `${SSD_VOLUME_ROOT}${CONFIG_ROOT}/media/jellyfin/config`


---

## 2. Enable Intel Quick Sync (QSV)

### Step 1: Get your NAS render group ID

Run over SSH on NAS:

```bash
getent group render | cut -d: -f3
```

If command returns a number (example: `105`), keep it.

### Step 2: Set it in your `.env`

Edit `.env`:

```bash
cd /volume1/docker/docker-compose
nano .env
```

Set or add:

```env
JELLYFIN_RENDER_GROUP_ID=105
```

Use your real value, not `105` unless that is your output.

### Step 3: Recreate only Jellyfin

```bash
cd /volume1/docker/docker-compose
bash scripts/docker-compose-restart.sh jellyfin
```


---

## 3. Configure Jellyfin Transcoding Settings

In Jellyfin UI:

1. Dashboard -> Playback -> Transcoding
2. Set hardware acceleration to Intel Quick Sync (QSV)
3. Enable hardware decoding for common codecs:
   - H264
   - HEVC
   - MPEG2
   - VC1
   - VP8
   - VP9
   - HEVC 10-bit
   - VP9 10-bit
4. Enable hardware encoding
5. Enable Intel low-power encoders
6. Enable HEVC encoding (if your clients support it)
7. Enable tone mapping (if you use HDR content and need SDR output)

Tip for beginners:

- If playback fails after enabling all codec toggles, disable one option at a time to find the incompatible one for your hardware/client mix.


---

## 4. Configure Trickplay Thumbnails

In Jellyfin UI:

1. Dashboard -> Playback -> Trickplay
2. Enable hardware decoding
3. Enable hardware accelerated MJPEG encoding
4. Enable key-frame-only generation

Why this helps:

- Timeline previews generate much faster and use less CPU.


---

## 5. Verify Hardware Transcoding Is Working

### Fast verification in Jellyfin

1. Play a file that forces transcode (for example lower remote quality to 720p)
2. Open playback info panel while video is playing
3. Confirm transcode speed is comfortably above real-time

### Host-side verification

Run:

```bash
docker stats --no-stream jellyfin
```

Expected:

- CPU usage should be much lower than software transcoding for the same stream.

If transcoding speed is near real-time only (around 1x), QSV likely is not active.


---

## 6. Optional: Fix Client Connection URI

Some clients can fail if Jellyfin advertises an internal Docker address.

If needed, set a published URI to your NAS address.

Replace `NAS_IP` with your real LAN IP, then run:

```bash
docker exec jellyfin sed -i 's|<PublishedServerUriBySubnet />|<PublishedServerUriBySubnet><string>0.0.0.0/0=http://NAS_IP:8096</string></PublishedServerUriBySubnet>|' /config/config/network.xml
bash scripts/docker-compose-restart.sh jellyfin
```

If your `network.xml` format differs, edit it manually instead of using `sed`.


---

## 7. Optional: Fire TV + Kodi Passthrough

Use this only if Jellyfin app cannot pass advanced formats properly on your device.

Typical symptoms:

- Dolby Vision or high-bitrate 4K stutter
- TrueHD Atmos or DTS-HD not passing through correctly
- Unwanted transcoding despite capable hardware

High-level path:

1. Install Kodi on Fire TV
2. Install Jellyfin add-on in Kodi
3. Connect Kodi to your Jellyfin server
4. Enable audio passthrough options in Kodi


---

## 8. Common Problems

### Jellyfin container fails to start after enabling render group

Check:

```bash
grep '^JELLYFIN_RENDER_GROUP_ID=' /volume1/docker/docker-compose/.env
docker logs --tail 100 jellyfin
```

Fix:

- Set `JELLYFIN_RENDER_GROUP_ID` to the exact value from `getent group render | cut -d: -f3`.

### Playback still uses software transcoding

Check:

```bash
docker exec jellyfin ls -l /dev/dri
```

If `/dev/dri` is missing in container, verify compose did not drift and recreate jellyfin.

### Reverse proxy works, but some apps cannot connect

This usually means DNS/hostname mismatch or published URI mismatch.

Follow your normal DNS/NPM checks in [SETUP.md](SETUP.md) and [TROUBLESHOOTING.md](TROUBLESHOOTING.md).


---

## Credit

This guide structure and checklist were adapted from community advanced Jellyfin setup patterns, including Intel Quick Sync workflow references, but rewritten for this repository's compose layout and variable names.

Source reference:

- https://github.com/Pharkie/ultimate-arr-stack/blob/main/docs/APP-CONFIG-ADVANCED.md#hardware-transcoding-intel-quick-sync
