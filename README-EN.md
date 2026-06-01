# OHtrix

<p align="center">
  <a href="https://github.com/HanversionOvO/OHtrix">
    <img src="./static/512x512.png" width="140" alt="OHtrix App Icon" />
  </a>
</p>

<h2 align="center">A download manager refined for HarmonyOS desktop-class devices</h2>

<p align="center">
  <strong>Electron UX · HarmonyOS adaptation · aria2c port · PC / 2-in-1 / large tablet first</strong>
</p>

<p align="center">
  <a href="./README.md">简体中文</a>
  ·
  <a href="./README-EN.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/HanversionOvO/OHtrix">
    <img alt="OHtrix" src="https://img.shields.io/badge/OHtrix-HarmonyOS-111827?style=for-the-badge">
  </a>
  <a href="https://github.com/HanversionOvO/aria2-harmonyos">
    <img alt="aria2 HarmonyOS" src="https://img.shields.io/badge/aria2c-HarmonyOS%20Port-2563eb?style=for-the-badge">
  </a>
  <img alt="Device Target" src="https://img.shields.io/badge/Device-PC%20%7C%202in1%20%7C%20Tablet-0f766e?style=for-the-badge">
  <img alt="Stack" src="https://img.shields.io/badge/Stack-Electron%20%2B%20Vue%202%20%2B%20Aria2-7c3aed?style=for-the-badge">
</p>

<p align="center">
  <img src="./screenshots/ohtrix-main.jpg" alt="OHtrix screenshot" width="920" />
</p>

## What Is OHtrix

OHtrix is a download manager for HarmonyOS PCs, 2-in-1 devices, and selected large-screen tablets. It is adapted from the mature Motrix desktop experience, keeps Electron + Vue 2 as the application layer, and continues to use aria2 as the download engine.

This is not merely a renamed desktop app. The purpose of OHtrix is to make a desktop-style download manager work naturally inside the HarmonyOS runtime: windows need to behave like HarmonyOS desktop windows, downloaded files need to land in user-visible system folders, aria2c needs to run reliably on HarmonyOS, and the Electron runtime needs adapter bridges for native platform capabilities.

The project is pragmatic by design. It preserves Motrix's clean task list, batch operations, speed display, BT/Magnet support, and preferences panel, while adding targeted changes for HarmonyOS permissions, windows, HNP packaging, public directories, and process behavior.

## Why OHtrix Exists

Classic desktop download managers usually assume they can freely access the file system, spawn helper processes, and control windows. On HarmonyOS, these assumptions need to be revisited.

| Challenge | OHtrix Approach |
| --- | --- |
| How should the download engine run | Port aria2c to HarmonyOS arm64 and package it through HNP |
| Where should files be saved | Request public Download directory permission and default to the system Download folder |
| How should a frameless window move | Hide the custom title bar, keep native HarmonyOS window controls, and use the sidebar as a drag region |
| How to avoid Electron remote callback issues | Move file deletion and message boxes to main-process IPC |
| How to reuse Motrix business logic | Keep the aria2 JSON-RPC model and avoid rewriting the renderer task layer |

## Highlights

### Download Features

- HTTP, HTTPS, FTP, BitTorrent, and Magnet task support.
- Pause, resume, delete, batch delete, and record cleanup.
- BT task information, progress, real-time speed, and task detail panels.
- aria2 multi-connection downloading, RPC control, session persistence, and configuration support.

### HarmonyOS Desktop Adaptation

- Unified OHtrix branding across app name, icon, About panel, copyright, and repository links.
- Frameless window mode through `frame=false`.
- Native HarmonyOS window controls remain visible.
- The sidebar acts as a draggable region on PC / 2-in-1 form factors.
- Default download directory is `/storage/Users/currentUser/Download`.
- Download directory permission is requested on startup to reduce first-download failures.

### Engineering Experience

- The desktop application still uses the Electron / Vue / Webpack structure.
- The HarmonyOS port lives independently under `platform/` and is built with DevEco Studio / hvigor.
- HarmonyOS aria2 prebuilt artifacts and the HNP package are included.
- Scripts and harnesses are available for validating libaria2 and the N-API addon path.

## Architecture

OHtrix consists of two separate projects that are assembled into a single HarmonyOS application.

```mermaid
flowchart LR
  subgraph Desktop["Electron / Vue 2 Application"]
    Renderer["Vue Renderer\nTask list / Preferences / About"]
    Main["Electron Main\nWindow / Config / IPC / Engine"]
    Shared["Shared\naria2 JSON-RPC Client"]
  end

  subgraph Harmony["HarmonyOS Port under platform/"]
    Entry["electron HAP\nEntryAbility / HNP config"]
    WebEngine["web_engine\nElectron Runtime Adapter"]
    Permission["Permission Adapter\nPublic directory access"]
    HNP["aria2.hnp\naria2c + aria2.conf"]
  end

  Renderer --> Shared
  Main --> Shared
  Main --> HNP
  Entry --> WebEngine
  WebEngine --> Permission
  HNP --> RPC["127.0.0.1 JSON-RPC"]
  Shared --> RPC
```

### Runtime Flow

1. HarmonyOS launches the entry HAP.
2. `web_engine` hosts the Electron / Chromium runtime.
3. Electron main loads `dist/electron/main.js`.
4. The main process resolves aria2c, `aria2.conf`, the session file, and the download directory for HarmonyOS.
5. aria2c starts a local JSON-RPC service.
6. The renderer connects through `@shared/aria2` and continues to use the Motrix task management model.

## aria2c HarmonyOS Port

aria2c is the most important foundation of OHtrix. The original Motrix desktop app bundles platform-specific aria2c executables. HarmonyOS has different constraints around executable processes, app sandboxing, public directory permissions, and native library loading, so OHtrix includes a dedicated aria2c port and packaging path.

Standalone port repository:

> [HanversionOvO/aria2-harmonyos](https://github.com/HanversionOvO/aria2-harmonyos)

### Port Goals

| Goal | Description |
| --- | --- |
| Target architecture | HarmonyOS / OpenHarmony arm64 |
| Core engine | aria2c / libaria2 |
| Control protocol | JSON-RPC over HTTP/WebSocket |
| Packaging | HNP package plus prebuilt binaries |
| Download location | HarmonyOS public Download directory |
| Fallback path | N-API addon embedding libaria2 and exposing RPC |

### Integration Points in This Repository

| Path | Purpose |
| --- | --- |
| `platform/prebuilt/aria2-ohos-arm64/aria2c` | aria2c built for HarmonyOS arm64 |
| `platform/prebuilt/aria2.hnp` | aria2 HNP package for application distribution |
| `platform/electron/hnp/arm64-v8a/aria2.hnp` | HNP resource referenced by the entry HAP |
| `platform/prebuilt/aria2-ohos-arm64/aria2_engine.node` | Prebuilt N-API addon artifact |
| `platform/scripts/build-aria2-ohos.sh` | Build script for aria2, OpenSSL, probes, and addon artifacts |
| `platform/scripts/aria2_engine.cc` | libaria2-based in-process RPC engine |
| `platform/scripts/harness/` | Device-side addon loading and RPC probe example |
| `src/main/core/Engine.js` | aria2 lifecycle management in Electron main |
| `src/main/utils/index.js` | HarmonyOS path resolution for aria2c, `aria2.conf`, and Download |

### Key Adaptation Work

#### 1. Cross Compilation

`platform/scripts/build-aria2-ohos.sh` builds aria2 using the HarmonyOS / OpenHarmony arm64 toolchain. It covers OpenSSL, aria2, the RPC probe, and the N-API addon stages, making sure HTTPS downloads, WebSocket RPC, and baseline command-line behavior are available.

#### 2. OpenSSL Choice

The build script uses the OpenSSL 1.1.x series to avoid deployment complexity around the OpenSSL 3 legacy provider on-device. For a download manager, reliable TLS behavior matters more than using the newest dependency line.

#### 3. HNP Distribution

HarmonyOS does not use Motrix's traditional `extra/<platform>/engine/aria2c` path. OHtrix distributes aria2c through an HNP package, and the Electron main process resolves the installed HNP location at runtime.

#### 4. JSON-RPC Preservation

OHtrix does not rewrite the download business layer. aria2c still exposes a local JSON-RPC service, and the main / renderer processes still call methods such as `aria2.addUri`, `aria2.tellActive`, and `aria2.pause` through `@shared/aria2`.

#### 5. Public Directory Permission

HarmonyOS protects public directories with explicit permissions. OHtrix requests Download directory access on startup and defaults downloads to the system Download folder, so completed files are visible in the system file manager and aria2 does not fail due to sandbox-only paths.

#### 6. N-API Addon Fallback

For environments where launching an external executable is restricted, the repository keeps the `aria2_engine.node` route. It loads libaria2 through N-API and starts the aria2 RPC server inside the application process while preserving the same JSON-RPC client above it.

## Repository Tour

```text
OHtrix
├─ src/
│  ├─ main/                      Electron main process
│  │  ├─ core/Engine.js           aria2 startup, session, and option assembly
│  │  ├─ core/ConfigManager.js    default directory and config migration
│  │  └─ ui/WindowManager.js      HarmonyOS frameless window behavior
│  ├─ renderer/                  Vue 2 renderer process
│  │  ├─ components/Task/         task list, deletion, batch operations
│  │  ├─ components/About/        OHtrix About panel
│  │  └─ api/Api.js               aria2 RPC business wrapper
│  └─ shared/aria2/              RPC client shared by main and renderer
├─ platform/
│  ├─ electron/                  HarmonyOS entry HAP
│  ├─ web_engine/                Electron Runtime adapter layer
│  ├─ prebuilt/                  aria2c, aria2.hnp, and addon prebuilts
│  └─ scripts/                   aria2 HarmonyOS build and validation scripts
├─ screenshots/                  README screenshots
├─ static/                       app icon and static assets
└─ .electron-vue/                Webpack build system
```

## Build Guide

### 1. Build Electron Assets

The repository root is the Electron / Vue project. Install dependencies first:

```bash
yarn
```

Build the main and renderer bundles:

```bash
yarn run pack
```

Output:

```text
dist/electron
```

### 2. Sync Assets into the HarmonyOS Project

Copy `dist/electron` into the HarmonyOS app resource directory:

```text
platform/web_engine/src/main/resources/resfile/resources/app/dist/electron
```

This is where the HarmonyOS runtime loads the Electron application code.

### 3. Build the HarmonyOS HAP

Open the following directory in DevEco Studio:

```text
platform/
```

Then sync ohpm dependencies and build the entry module. The HarmonyOS project uses hvigor / ohpm, while the repository root uses yarn / Webpack. They are separate build systems.

### 4. Recommended Test Devices

- HarmonyOS PC
- HarmonyOS 2-in-1 devices
- Large-screen HarmonyOS tablets with keyboard / mouse workflows

## Current Status

| Module | Status |
| --- | --- |
| OHtrix branding | Done |
| Frameless window with native controls | Done |
| Sidebar window dragging | Done |
| Default Download directory | Done |
| Startup Download permission request | Done |
| HarmonyOS arm64 aria2c prebuilt | Done |
| aria2 HNP integration | Done |
| File deletion remote callback issue | Moved to main-process IPC |
| Phone-first UI adaptation | Not a current target |

## Cleanup Policy

The repository does not keep local dependencies, IDE metadata, or generated build caches. These should be regenerated by the local development environment:

- `node_modules/`
- `platform/**/oh_modules/`
- `platform/.hvigor/`
- `platform/*/build/`
- `dist/`
- `.idea/`

## Credits

OHtrix builds on top of the following excellent projects and work:

- [Motrix](https://github.com/agalwood/Motrix): a clean, mature, and elegant download manager experience.
- [aria2](https://github.com/aria2/aria2): a powerful multi-protocol download engine.
- [HanversionOvO/aria2-harmonyos](https://github.com/HanversionOvO/aria2-harmonyos): the HarmonyOS / OpenHarmony aria2c port foundation.

## License

This project follows the upstream open-source license. See [LICENSE](./LICENSE).
