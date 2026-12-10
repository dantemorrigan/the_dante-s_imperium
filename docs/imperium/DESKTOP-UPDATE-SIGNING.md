# Signing desktop updates

Mac and Windows only install an archive from the Imperium GitHub releases
after checking its published size, SHA-256 and the separate Ed25519 publisher
signature. This project signature is not Apple notarization or Microsoft
Authenticode. The installer never disables OS launch checks or asks for
administrative privileges. A player confirms each installation.

Keep the private publisher key in a private, access-controlled location with
a protected backup. Do not put it in a worktree, an Actions artifact, installer
or game data directory. The two launchers contain the public key. Do not
generate a replacement publisher key for ordinary releases; existing launchers
would reject its signatures.

## Build and publish

1. Use a new semantic tag such as `v1.2.0` for each real upgrade. Package both
   desktops with `IMPERIUM_RELEASE_TAG` set to that exact tag. The release
   must expose its ZIPs under the expected platform filenames.
2. Finish packaging before signing. From the repository root, with the
   existing local signing key path in `IMPERIUM_DESKTOP_SIGNING_KEY`, run:

   ```sh
   go run scripts/build/release/desktop-update-sign/main.go sign \
       -key "$IMPERIUM_DESKTOP_SIGNING_KEY" -tag v1.2.0 \
       path/to/Imperium-Zero-Hour-macOS-arm64.zip \
       path/to/Imperium-Zero-Hour-Windows-x64.zip
   ```

3. Upload the two ZIPs and their adjacent `.ed25519` sidecars together.
   Include both sidecars in the release's SHA256SUMS. Verify the GitHub
   asset digests and downloaded bytes before announcing the release.
4. Test a successful update/restart against a newer signed fixture, malformed
   ZIP or changed signature refusal, unavailable installation/locked-file
   recovery and preservation of game files/configuration. Use local fixtures
   or authorized existing releases. Do not publish an extra release to test
   a desktop installer unless explicitly requested.

The signature text is standard base64 with an optional trailing newline.
It signs the following exact UTF-8 payload (including the last newline):

```
Imperium Desktop Update v1
<tag>
<asset filename>
<size in decimal>
<lowercase SHA-256 in hex>
```

A repaired archive under the same tag is not an upgrade for an already
installed copy. Players with the original download-only 1.1 need a one-time
manual installation of the updated v1.1.0 desktop package before they can
use the new install-and-restart button. Android installation is unchanged.
