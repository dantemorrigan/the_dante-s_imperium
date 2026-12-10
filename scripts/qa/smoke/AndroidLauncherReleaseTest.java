package io.github.dantemorrigan.imperium;

public final class AndroidLauncherReleaseTest {
    private static void isNewer(String oldTag, String newTag) {
        LauncherRelease before = LauncherRelease.parse(oldTag), after = LauncherRelease.parse(newTag);
        if (before == null || after == null || before.compareTo(after) >= 0 || after.compareTo(before) <= 0)
            throw new AssertionError(oldTag + " must precede " + newTag);
    }

    public static void main(String[] args) {
        isNewer("v1.0.2", "1.1.0-firestorm-pre.2");
        isNewer("1.1.0-firestorm-pre.2", "v1.1.0-firestorm-pre.10");
        isNewer("1.1.0-firestorm-pre.10", "v1.1.0");
        isNewer("v1.1.0", "v1.2.0-pre.1");
        isNewer("v1.2.0-rc", "v1.2.0-rc.1");
        isNewer("v1.2.0-rc.1", "v1.2.0-rc.alpha");
        isNewer("v1.2.0-rc.999999999999999999999", "v1.2.0-rc.1000000000000000000000");
        for (String invalid : new String[]{null, "", "latest", "v01.1.0", "v1.2.0-01", "v1.2.0-/../r", "v1.2.0-rc..2", "v1234567890.0.0"}) {
            if (LauncherRelease.parse(invalid) != null) throw new AssertionError("Invalid version: " + invalid);
        }
        if (LauncherRelease.parse("1.1.0-firestorm-pre.2").compareTo(LauncherRelease.parse("v1.1.0-firestorm-pre.2")) != 0)
            throw new AssertionError("Manifest omits the optional GitHub tag prefix");
        if (!LauncherRelease.parse("v1.1.0-firestorm-pre.2").prerelease()
                || LauncherRelease.parse("v1.0.2").prerelease())
            throw new AssertionError("Channel mismatch");
        System.out.println("PASS: ordering, release identity, channel and downgrade protection");
    }
}
