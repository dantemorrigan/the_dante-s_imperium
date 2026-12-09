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
    private long checkedLanguageLength = -1;
    private long checkedLanguageTime = -1;
    private boolean checkedLanguageValid;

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

    void clearDownloadedGame() {
        preferences.edit().remove("downloaded-Generals").remove("downloaded-GeneralsZH").apply();
    }

    void useImportedGame(String edition) { preferences.edit().remove("downloaded-" + edition).apply(); }

    File languageArchive() { return new File(new File(context.getFilesDir(), "language"), "zh-ru.big"); }
    boolean hasLanguageArchive() {
        File archive = languageArchive();
        if (!archive.isFile()) {
            invalidateLanguageArchive();
            return false;
        }
        long length = archive.length(), time = archive.lastModified();
        if (checkedLanguageLength != length || checkedLanguageTime != time) {
            checkedLanguageLength = length;
            checkedLanguageTime = time;
            try {
                LanguageArchive.validate(archive);
                checkedLanguageValid = true;
            } catch (java.io.IOException invalid) {
                checkedLanguageValid = false;
            }
        }
        return checkedLanguageValid;
    }

    void invalidateLanguageArchive() {
        checkedLanguageLength = checkedLanguageTime = -1;
        checkedLanguageValid = false;
    }
    boolean russianGame() { return RU.equals(preferences.getString(GAME_LANGUAGE, EN)) && hasLanguageArchive(); }
    void russianGame(boolean enabled) {
        preferences.edit().putString(GAME_LANGUAGE, enabled ? RU : EN).apply();
    }
}
