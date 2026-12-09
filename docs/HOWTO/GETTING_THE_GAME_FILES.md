# Getting the Game Files

> [!NOTE]
> Background and manual sources are on the project wiki:
> 👉 **[Getting the Game Files](https://github.com/fbraz3/GeneralsX/wiki/Getting-the-Game-Files)**

## In-launcher download (Windows release launcher)

The Windows launcher (`Play Imperium.exe`) can fetch everything without leaving the window:

1. **Скачать игру / Download game (~1.7 GB)** downloads `cnc.zip` from the pinned public
   Yandex Disk share into `%LOCALAPPDATA%\Imperium Zero Hour\Game`, verifies its SHA-256,
   extracts it, and auto-detects the Generals (`INI.big`) and Zero Hour (`INIZH.big`) folders.
   Need ~6 GB free during install; the archive is removed after a successful install.
2. **Скачать русский пакет / Download Russian pack (410 MB)** fetches the Russian overlay
   from GitHub Releases and switches the game language to Russian.
3. Press **Запустить Zero Hour / Launch**.

Notes:

- Cancel anytime: the partial download (`cnc.zip.part`) is kept and resumed via HTTP Range
  on the next attempt; a fresh CDN link is requested each time.
- The share is pinned by exact size + SHA-256; if the source changes, the launcher refuses
  to install it. `IMPERIUM_GAME_SHARE_URL` overrides the source without a rebuild.
- You are responsible for using a legitimate copy of the original games; EA game data is
  not bundled with the launcher or this repository.
