# Launcher updates: packaging and QA

Imperium checks the project's GitHub Releases. It does not update the game data,
mods, localization, save files, or replays. Turning off automatic checks
does not remove the manual check in Settings. Preview users may opt into
pre-releases; the stable channel does not initiate a downgrade from preview.

## Packaging

- Give every update a unique, increasing SemVer tag. Do not expect launchers
  to pick up changed assets under the same tag. Keep the existing public
  Preview 2 and stable release in place while private QA is in progress.
- Embed the exact version in every build. Pass `IMPERIUM_RELEASE_TAG` to
  the desktop packagers and set Android `versionName` to the tag without
  the `v` prefix. Increase Android `versionCode` for every distributable
  update, and sign with the same project release key.
- Publish completed platform assets, not source ZIPs, and check that GitHub
  exposes the SHA-256 asset digest. For private testing, use a local staging
  package. Do not create a public release or tag as a test fixture.
- A download hash detects corruption and identifies the published asset.
  It is not a substitute for publisher signing. Do not bypass Gatekeeper,
  SmartScreen, or Android's normal confirmation. On Android verify the update
  has the same package and signing certificate as the installed app.

## Test each platform

1. Open a version older than a known compatible release. Confirm opening
   the launcher and pressing Play are not blocked by network access.
2. With automatic checks enabled, confirm an eligible update appears.
   Disable automatic checks, restart, and confirm only the manual Settings
   action initiates the check. Confirm the settings persist.
3. Switch between stable and previews; skip drafts, wrong assets, older
   versions, and downloads with a missing or mismatching digest.
4. Stage a verified update without opening GitHub in a browser. Do not
   silently execute an unsigned desktop replacement. On Android verify a
   standard, cancelable update prompt and no uninstall/re-import needed.
5. Check offline errors, cancelled or incomplete downloads, and preserved
   files/settings after an update. A test of notification/detection alone
   is not a verification of installation.
