package io.github.dantemorrigan.imperium;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** Standalone host test; compile with LauncherControlProfile.java. */
public final class AndroidLauncherControlProfileTest {
    private static void check(String stored, String... extra) {
        // Base data paths and Firestorm arguments must survive the profile selection intact.
        List<String> options = Arrays.asList("-assetPath", "/test/Zero Hour", "-mod", "/test/Firestorm");
        List<String> actual = new ArrayList<>(options);
        List<String> expected = new ArrayList<>(options);
        expected.addAll(Arrays.asList(extra));
        LauncherControlProfile.fromId(stored).appendArguments(actual);
        if (!actual.equals(expected)) throw new AssertionError(stored + ": " + actual + " != " + expected);
    }

    public static void main(String[] args) {
        check(null);
        check("");
        check("unsupported");
        check(LauncherControlProfile.MODERN.id());
        check(LauncherControlProfile.CLASSIC.id(), "-imperium-control-profile", "classic");
        System.out.println("Android launcher control profile arguments passed");
    }
}
