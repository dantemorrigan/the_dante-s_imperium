package io.github.dantemorrigan.imperium;

import java.util.List;

/** Launcher keyboard preference; touch gestures and Android Back do not use this profile. */
enum LauncherControlProfile {
    MODERN("modern"),
    CLASSIC("classic");

    private final String id;

    LauncherControlProfile(String id) { this.id = id; }

    String id() { return id; }

    static LauncherControlProfile fromId(String value) {
        return CLASSIC.id.equals(value) ? CLASSIC : MODERN;
    }

    void appendArguments(List<String> arguments) {
        if (this == CLASSIC) {
            arguments.add("-imperium-control-profile");
            arguments.add(id);
        }
    }
}
