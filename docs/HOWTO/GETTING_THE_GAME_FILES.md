# Getting the Game Files

> [!NOTE]
> Background and manual sources are on the project wiki:
> 👉 **[Getting the Game Files](https://github.com/fbraz3/GeneralsX/wiki/Getting-the-Game-Files)**

## Install from the launcher

1. Select **Download Game** in the Windows, macOS, or Android launcher. It downloads
   the 1.7 GB `cnc.zip` from [Yandex Disk](https://disk.yandex.ru/d/fCwgj7L-153EYQ),
   verifies its expected size and SHA-256, extracts the files, and selects the
   Generals and Zero Hour folders. Allow about 6 GB of free space during installation.
   The launcher removes the ZIP after extraction.
2. To play in Russian, select **Russian** as the game language or use the
   Russian pack download. The launcher fetches the overlay from GitHub Releases.
3. Select **Launch Zero Hour** on desktop or **Play Zero Hour** on Android.

If you cancel or lose your connection, select **Download Game** again. The launcher
keeps the partial ZIP and requests a fresh download link before resuming.
You can also select your own original game folders manually.

Windows stores the files under `%LOCALAPPDATA%\Imperium Zero Hour\Game`. macOS
uses `~/Library/Application Support/Imperium Zero Hour/Game`. Android keeps the
files in the app’s private storage. Desktop builds can override the share using
`IMPERIUM_GAME_SHARE_URL`. Use a legitimate copy of the original games.

## Manage existing game files

Once both editions are found, the launcher replaces **Download Game** with a
green **Game files ready** action. It shows the two currently selected paths.
An installed Russian pack has its own green status and does not change this
game-data selection.

**Remove downloaded files** is offered only for a copy the launcher can verify
it owns. This requires a completed installer record and an unmodified download.
Manually selected or imported data is not deleted. If an older download has no
ownership record, the launcher shows
its location without removing it. Desktop launchers refuse to remove a changed
copy; Android preserves added or changed files in its private retained folder.
Saves, user profiles, and the Russian language
pack are stored separately and are not affected.
