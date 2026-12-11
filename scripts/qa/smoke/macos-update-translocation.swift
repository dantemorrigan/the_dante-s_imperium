// SPDX-License-Identifier: GPL-3.0-only
import Foundation

@main struct TranslocationPathTests {
    static func main() {
        let uuid = "8E74656A-60CC-47FA-AFDC-D74628B2AAE1"
        let root = "/private/var/folders/aa/bb/T/AppTranslocation/" + uuid + "/d/"
        let bundle = "Imperium Zero Hour.app"
        let launcher = "/Contents/MacOS/ImperiumLauncher"
        precondition(MacUpdateInstall.translocatedLauncherBundle(root + bundle + launcher)?.path == root + bundle)
        for path in [
            "/Applications/" + bundle + launcher,
            "/tmp" + root + bundle + launcher,
            root + "Other.app" + launcher,
            root + bundle + "/Contents/MacOS/Other",
            root + "extra/" + bundle + launcher,
            root.replacingOccurrences(of: uuid, with: "not-an-os-mount") + bundle + launcher
        ] {
            precondition(MacUpdateInstall.translocatedLauncherBundle(path) == nil)
        }
        print("Exact read-only App Translocation mount path shape checked.")
    }
}
