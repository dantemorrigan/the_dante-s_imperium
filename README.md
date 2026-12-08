<p align="center">
  <img src="assets/generalsx-zh_icon.png" alt="The Dante's Imperium Logo" width="128" height="128">
</p>

<h1 align="center">The Dante's Imperium (Zero Hour)</h1>

<p align="center">
  <strong>Native cross-platform Command & Conquer: Generals Zero Hour engine port for macOS, Android, Linux, Windows, and WebGPU — based on GeneralsX.</strong>
</p>

<p align="center">
  <a href="docs/imperium/MIGRATION.md">Migration &amp; Architecture</a> ·
  <a href="docs/HOWTO/RUSSIAN_LOCALIZATION.md">Russian Localization Guide</a> ·
  <a href="docs/WORKLOG/2026-12-DIARY.md">Worklog</a> ·
  <a href="https://github.com/fbraz3/GeneralsX">Upstream GeneralsX</a> ·
  <a href="LICENSE.md">License</a>
</p>

---

**The Dante's Imperium** is a native C++ engine port of **Command & Conquer: Generals** and **Zero Hour** built on **GeneralsX** (SDL3 + DXVK/Vulkan + MiniAudio + FFmpeg + 64-bit). It replaces the earlier Godot prototype and runs original retail campaigns, Skirmish vs AI, mods, replays, and cross-platform multiplayer natively on modern hardware.

> *Note: No retail game data or copyrighted localization packs are included in this repository. You need original game data files from a legitimate copy of Command & Conquer: Generals / Zero Hour (EA App, Steam, The First Decade, or retail CDs).*

---

## ✨ What's Included Right Now

- 💻 **Desktop & Mobile Native Ports**
  - **macOS (Apple Silicon / arm64)**: Native `.app` bundle with SDL3, DXVK 2.6 + MoltenVK (Vulkan), MiniAudio, and FFmpeg video playback.
  - **Android (arm64)**: Native APK with Vulkan/DXVK rendering, FFmpeg cinematics, touch controls, language pack picker, and background/resume stability fixes.
  - **Linux (x86_64)**, **Windows (x64)**, and **WebAssembly + WebGPU** targets built from the same codebase.
- 🌐 **Cross-Platform Multiplayer (LAN, Direct Connect & NGMP)**
  - **Direct Connect**: Explicit IPv4 connections plus 8-character reversible Internet invite codes with on-demand UPnP IGD port mapping (UDP `8086` / `8088`).
  - **CGNAT & Packet-Loss Hardening**: Bounded join/accept retries, idempotent Direct Connect join refresh, heartbeat tracking across lobby messages, and pooled-CGNAT IP migration on authenticated match probes.
  - **LAN & GeneralsOnline (NGMP)**: Cross-platform play between macOS, Linux, Windows, and Android.
- 🇷🇺 **Full Optional Russian Localization Overlay (Text + Voices + Videos)**
  - Read-only `.big` overlay (`Imperium Zero Hour Russian.big`) supporting Russian UI/CSF strings, Russian unit/mission audio, and localized Bink `.bik` intro & campaign briefing movies via FFmpeg — switchable cleanly between Russian and English without modifying retail files.
  - See [docs/HOWTO/RUSSIAN_LOCALIZATION.md](docs/HOWTO/RUSSIAN_LOCALIZATION.md) and `scripts/tooling/pack_imperium_russian.py`.
- 🎮 **Desktop Singleplayer / Skirmish Cheat Menu (`F8`)**
  - Press **`F8`** during singleplayer or skirmish (`F8` / `Esc` to close; strictly disabled in multiplayer and replay playback).
  - **General & Stars Menu**: Unlock all General's Powers & Rank 5 in one click, add +50 General Points, and reset all Superweapon & General Power cooldowns.
  - **Economy & Building**: `+$50 000` / `+$500 000`, Instant Build, Free Build, and Ignore Tech Prerequisites toggles.
  - **Map & Selected Units**: Permanent map reveal (remove shroud), 100% HP heal, Heroic promotion, and destroy selected enemy objects.
  - **Unit & Building Spawner**: Spawn at camera center (`x1`, `x5`, `x1 Heroic`, or double-click) with **Top / USA / China / GLA / Buildings** tabs and localized unit names.
- ⚡ **Gameplay & Engine Improvements**
  - WASD camera movement support alongside classic controls.
  - Decoded battle sound effect caching (up to 96 sounds / 8 MiB PCM) and optimized movement footprint queries.
  - 30 Hz retail simulation by default (with optional experimental 60 Hz CMake build option).

---

## 📂 Asset Paths & Configuration

Game assets are resolved automatically from launcher preferences, local workspaces, or explicit overrides:

- **Command-line**: `-assetPath "<path>"` (Zero Hour) and `-generalsAssetPath "<path>"` (base Generals).
- **Environment variables**: `CNC_GENERALS_ZH_PATH`, `CNC_GENERALS_PATH`, and `IMPERIUM_LANGUAGE_PACK` (optional `.big` language overlay).
- **Options.ini override**: Add `[Paths]` with `AssetPath = .\` and `GeneralsAssetPath = .\ZH_Generals\`.

---

## 🛠️ Building from Source

```bash
# macOS (Apple Silicon)
cmake --preset macos-vulkan
cmake --build build/macos-vulkan --target z_generals

# Linux (x86_64)
cmake --preset linux64-deploy
cmake --build build/linux64-deploy --target z_generals

# Windows (x64)
cmake --preset win64
cmake --build build/win64 --target z_generals
```

To build the experimental 60 Hz simulation in a separate directory:

```bash
cmake --preset linux64-deploy -B build/linux64-60hz -DRTS_EXPERIMENTAL_60HZ_SIMULATION=ON
cmake --build build/linux64-60hz --target z_generals g_generals
```

> Multiplayer peers, saves, and replays require matching simulation rates (30 Hz vs 60 Hz).

---

## 📜 Project Lineage & Credits

- **[GeneralsX](https://github.com/fbraz3/GeneralsX)** for the cross-platform SDL3 + DXVK + MiniAudio + NGMP engine modernization.
- **[TheSuperHackers](https://github.com/TheSuperHackers/GeneralsGameCode)** for foundational codebase modernization, determinism, and stability fixes.
- **[Westwood Studios & EA](https://www.ea.com/)** for creating *Command & Conquer: Generals* and *Zero Hour*.

---

## 📄 License

See [LICENSE.md](LICENSE.md) for details.  
*EA has not endorsed and does not support this product. Command & Conquer is a trademark of Electronic Arts Inc.*
