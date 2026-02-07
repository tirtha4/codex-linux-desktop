# codex-linux-desktop (Unofficial Linux Setup)

Run the Codex Desktop Electron app on Linux from a macOS `.dmg` by extracting the bundle, installing the matching Electron runtime, rebuilding native modules for **Linux + Electron ABI**, and forcing the renderer to load from local files instead of a dev server URL.

This repository contains a **single setup script** (`setup.sh`) plus a **launcher** (`run-codex-linux.sh`) that bakes in the working environment defaults we used.

> Not official. Prefer an official Linux build when available. Do not redistribute the DMG or proprietary app assets unless you’re allowed to.

> Understand the code before running on your local system.

---

## What It Does

`setup.sh` does the following end‑to‑end:

- Extracts the `.app` bundle out of the `.dmg` (via `7z`)
- Extracts `app.asar` into `./app/` (via `npx asar extract`)
- Copies `app.asar.unpacked` into `./app.asar.unpacked/`
- Installs the exact Electron version the app expects (reads `./app/package.json`)
- Downloads Electron **node headers** for that Electron version
- Rebuilds `better-sqlite3` and `node-pty` from source against Electron’s ABI for Linux
- Copies the rebuilt native modules into `./app/node_modules/`

`run-codex-linux.sh`:

- Launches Electron with `--no-sandbox` (needed in some environments)
- Forces the renderer to load from `file://.../app/webview/index.html` (avoids `localhost:5175`)
- Auto-detects a `codex` CLI binary and exports `CODEX_CLI_PATH` (or you can set it manually)

---

## Quickstart (Linux)

```bash
cd /path/to/codex-linux-desktop
./setup.sh ./dmg/Codex.dmg
./run-codex-linux.sh
```

If the app complains it can’t find the Codex CLI:

```bash
CODEX_CLI_PATH=/full/path/to/codex ./run-codex-linux.sh
```

---

## Prerequisites

### Required (all distros)

- `node` + `npm` (Node 20+ recommended)
- `curl`, `tar`
- `7z` (p7zip)
- Build tooling: `python3`, `make`, `g++` (C++ toolchain)
- A **modern C++ toolchain**: `g++ >= 11` (needed for `better-sqlite3` and `<source_location>`)

### Ubuntu / Pop!_OS (20.04/22.04+)

```bash
sudo apt-get update
sudo apt-get install -y curl tar p7zip-full python3 make build-essential
```

If `g++` is too old (<11), install a newer toolchain (one common approach on focal):

```bash
sudo apt-get install -y software-properties-common
sudo add-apt-repository ppa:ubuntu-toolchain-r/test
sudo apt-get update
sudo apt-get install -y gcc-11 g++-11

CC=gcc-11 CXX=g++-11 ./setup.sh ./dmg/Codex.dmg
```

### Debian (stable)

```bash
sudo apt-get update
sudo apt-get install -y curl tar p7zip-full python3 make g++
```

If `g++` is <11, you may need backports or a newer distro/toolchain.

### Fedora

```bash
sudo dnf install -y nodejs npm curl tar p7zip p7zip-plugins python3 make gcc-c++
```

### Arch / Manjaro

```bash
sudo pacman -S --needed nodejs npm curl tar p7zip python make gcc
```

---

## Common Edge Cases

### 1) Electron fails with sandbox errors

Some environments won’t allow Chromium’s sandbox helpers. The launcher uses `--no-sandbox` by default.

- Security note: `--no-sandbox` is less secure. If you can, prefer configuring a proper sandbox for your system instead of running without it.

### 2) Renderer tries to load `http://localhost:5175/`

That’s a dev server URL. If you see `ERR_CONNECTION_REFUSED`, ensure you’re launching via `run-codex-linux.sh` (it sets `ELECTRON_RENDERER_URL` to the local `webview/index.html`).

### 3) `better-sqlite3` fails with `source_location` missing

Install a newer compiler and rerun:

- Symptom: `fatal error: source_location: No such file or directory`
- Fix: `g++ >= 11` (or newer)

### 4) `npm` cache permission errors

If you see errors about root-owned files in `~/.npm`, set a local cache:

```bash
NPM_CACHE_DIR="$(pwd)/.npm-cache" ./setup.sh ./dmg/Codex.dmg
```

### 5) DMG extraction fails

If `7z` can’t extract your DMG, try an alternate DMG workflow:

- Convert DMG to raw image (`dmg2img`) then mount and copy the `.app` out.
- Then point the script at the extracted `app.asar` path (requires manual adjustments).

---

## Windows Notes (Process Only)

If an official Windows build exists, use it. If not, the same ideas apply:

- Install a matching Electron runtime (`electron@40.x`)
- Rebuild native modules (`better-sqlite3`, `node-pty`) for **Windows + Electron ABI**
- Point the renderer to local files (avoid `localhost:5175`)
- Provide `CODEX_CLI_PATH` pointing to a Windows `codex.exe`

Prereqs:

- Visual Studio Build Tools (C++ workload)
- Python 3
- Node 20+ recommended

---

## Files

- `setup.sh`: end-to-end Linux setup from `.dmg`
- `run-codex-linux.sh`: launcher with sane defaults
- `dmg/Codex.dmg`: the macOS installer you provide (not included — see Quickstart)
- `NOTICE`: licensing scope disclaimer
- `SECURITY.md`: security policy and known trade-offs

