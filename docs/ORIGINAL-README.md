> **DOCXA note — do not follow the GLIBC instruction in this file.**
>
> This is the original `opencode-termux.zip` README, preserved **verbatim** below for audit, so the
> defect this release fixes stays on the record. Its requirement line `pkg install glibc` is
> **wrong**: that package is not in `termux-main` and the command fails on a clean Termux. The
> corrected procedure is in [`../README.md`](../README.md) and [`GLIBC.md`](GLIBC.md).
>
> Everything below this banner is unmodified original text — including the incorrect command.

---

# OpenCode Termux Backup

This folder contains a complete backup of OpenCode v2.1.4 installed on Termux (Android).

## Contents

- `opencode-termux-backup-YYYYMMDD-HHMMSS.tar.gz` - Complete backup tarball (~236 MB)
- `install-opencode-termux.sh` - One-click installation script

## What's Included

The backup contains:
1. **OpenCode binary** (`/usr/lib/opencode-214/opencode`) - The actual OpenCode executable (glibc/Bun build)
2. **Launcher script** (`/usr/bin/opencode`) - Termux-compatible wrapper that uses glibc loader
3. **glibc runtime** (`/usr/glibc/`) - Termux's glibc package required to run the glibc-built binary on Android's bionic libc

## Quick Install (One Command)

```bash
# Copy this entire folder to your Termux device, then run:
bash ~/opencode-termux/install-opencode-termux.sh
```

## Manual Install

If you prefer manual installation:

```bash
# Extract the tarball
tar -xzf opencode-termux-backup-*.tar.gz -C /

# The files will be placed in:
# /data/data/com.termux/files/usr/bin/opencode
# /data/data/com.termux/files/usr/lib/opencode-214/opencode
# /data/data/com.termux/files/usr/glibc/
```

## Requirements

- Termux (from F-Droid or GitHub, **not** Play Store)
- Termux:API (optional, for some features)
- `glibc` package: `pkg install glibc`

## Notes

- This is **OpenCode v2.1.4** - the version at backup time
- OpenCode v2 uses a client-server architecture; the launcher auto-starts the background service
- Config lives in `~/.config/opencode/` (created on first run)
- To update: create a new backup from a device with the newer version

## Why This Exists

The official OpenCode build is a glibc/Bun executable. Android uses bionic libc, so the binary cannot run directly. Termux provides a glibc compatibility layer. This backup packages everything needed to run OpenCode on Termux without needing to compile from source or use complex workarounds.

## Creating a New Backup

On a Termux device with a working OpenCode installation:

```bash
mkdir -p ~/opencode-termux
cd /data/data/com.termux/files
tar -czf ~/opencode-termux/opencode-termux-backup-$(date +%Y%m%d-%H%M%S).tar.gz \
  usr/bin/opencode \
  usr/lib/opencode-214/opencode \
  usr/glibc/
```