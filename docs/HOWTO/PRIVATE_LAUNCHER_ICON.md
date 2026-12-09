# Original Zero Hour launcher icon (private builds only)

Public builds keep Imperium branding. EA's source release does not grant
trademark rights; its additional license terms prohibit distributing modified
builds that use an EA trademark. Do not publish, upload, or share a
private EA-branded build or its generated resources.

To use the stock Zero Hour icon in a local build, save the unmodified
[GeneralsMD/Code/Main/Generals.ico from the official EA source](https://github.com/electronicarts/CnC_Generals_Zero_Hour/blob/main/GeneralsMD/Code/Main/Generals.ico)
outside the repository and set:

```sh
export IMPERIUM_PRIVATE_ZH_ICON="/absolute/path/to/Generals.ico"
```

The build verifies the original resource's SHA-256 before use. The original
stock resource is only 48 px at its largest; the adaptation preserves its
colors and silhouette rather than inventing additional detail.

- **macOS:** Run the usual macOS launcher/bundle build. It writes the stock
  art as a multi-resolution ICNS in the staging app. Re-sign the app as usual
  after bundling. This option requires Pillow in the build's Python 3.
- **Android:** Run the local APK packaging script normally. It puts the stock
  art in the adaptive safe area and builds a regular fallback icon, both
  inside the staged APK only. This option requires Pillow in Python 3.
- **Windows x64:** The Windows package script embeds the unchanged original
  ICO frames into `Play Imperium.exe`. Install the optional
  [rsrc tool](https://github.com/akavel/rsrc) (for example
  `go install github.com/akavel/rsrc@v0.10.2`) and put it on `PATH` or
  set `IMPERIUM_ICON_RSRC` to its absolute path. Leave
  `IMPERIUM_VERIFIED_WINDOWS_LAUNCHER` unset for this private build.

The packaged archive or APK gets a `-PRIVATE` suffix. Unset
`IMPERIUM_PRIVATE_ZH_ICON` before making a normal build.
