package io.github.dantemorrigan.imperium;

import android.content.Context;
import android.content.SharedPreferences;

import java.io.File;
import java.util.Locale;

final class LauncherPreferences {
    static final String SYSTEM = "system", EN = "en", RU = "ru";
    private static final String PREFS = "imperium-launcher";
    private static final String LAUNCHER_LANGUAGE = "launcher-language";
    private static final String GAME_LANGUAGE = "game-language";

    private final Context context;
    private final SharedPreferences preferences;

    LauncherPreferences(Context context) {
        this.context = context;
        preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    String launcherLanguage() { return preferences.getString(LAUNCHER_LANGUAGE, SYSTEM); }
    void launcherLanguage(String value) { preferences.edit().putString(LAUNCHER_LANGUAGE, value).apply(); }
    Locale launcherLocale() {
        String chosen = launcherLanguage();
        if (RU.equals(chosen)) return Locale.forLanguageTag(RU);
        if (EN.equals(chosen)) return Locale.ENGLISH;
        return context.getResources().getConfiguration().getLocales().get(0);
    }

    File gameFolder(String edition) {
        String path = preferences.getString("downloaded-" + edition, null);
        return path == null ? importedGameFolder(edition) : new File(path);
    }

    File importedGameFolder(String edition) { return new File(context.getFilesDir(), edition); }

    void useDownloadedGame(File generals, File zeroHour) {
        preferences.edit().putString("downloaded-Generals", generals.getAbsolutePath())
                .putString("downloaded-GeneralsZH", zeroHour.getAbsolutePath()).apply();
    }

    void useImportedGame(String edition) { preferences.edit().remove("downloaded-" + edition).apply(); }

    File languageArchive() { return new File(new File(context.getFilesDir(), "language"), "zh-ru.big"); }
    boolean hasLanguageArchive() { return languageArchive().isFile(); }
    boolean russianGame() { return RU.equals(preferences.getString(GAME_LANGUAGE, EN)) && hasLanguageArchive(); }
    void russianGame(boolean enabled) {
        preferences.edit().putString(GAME_LANGUAGE, enabled ? RU : EN).apply();
    }
}
