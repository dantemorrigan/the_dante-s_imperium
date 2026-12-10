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
    private static final String OFS_ENABLED = "ofs-enabled";
    private static final String OFS_PATH = "ofs-path";
    static final String[] OFS_ARCHIVES = {
            "!OFS_ALPHA_ini.big",
            "!OFS_ALPHA_art.big",
            "!OFS_ALPHA_media.big",
            "!OFS_ALPHA_lang_EN.big",
            "!OFS_ALPHA_Maps.big",
            "!!OFS_ALPHA_Window_16_9.big",
            "ControlBarHDBaseZH.big",
            "ControlBarHDEnglishZH.big"
    };

    private final Context context;
    private final SharedPreferences preferences;
    private long checkedLanguageLength = -1;
    private long checkedLanguageTime = -1;
    private boolean checkedLanguageValid;

    LauncherPreferences(Context context) {
        this.context = context;
        preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    static final int SETUP_FINISHED = 6;
    int setupStep(boolean alreadyInstalled) {
        return preferences.getInt("setup-step-v1", alreadyInstalled ? SETUP_FINISHED : 0);
    }
    void setupStep(int step) { preferences.edit().putInt("setup-step-v1", step).apply(); }
    LauncherControlProfile controlProfile() {
        return LauncherControlProfile.fromId(preferences.getString("control-profile", null));
    }
    void controlProfile(LauncherControlProfile profile) {
        preferences.edit().putString("control-profile", profile.id()).apply();
    }
    String downloadSource() {
        String source = preferences.getString("archive-download-source", "auto");
        return "google".equals(source) || "yandex".equals(source) ? source : "auto";
    }
    void downloadSource(String source) { preferences.edit().putString("archive-download-source", source).apply(); }

    boolean autoUpdate() { return preferences.getBoolean("release-check-on-open", true); }
    void autoUpdate(boolean enabled) { preferences.edit().putBoolean("release-check-on-open", enabled).apply(); }
    boolean includePreviews(boolean defaultPreview) { return preferences.getBoolean("release-channel-include-previews", defaultPreview); }
    void setIncludePreviews(boolean enabled) { preferences.edit().putBoolean("release-channel-include-previews", enabled).apply(); }

    boolean lightTheme() { return preferences.getBoolean("launcher-light-theme", false); }
    void lightTheme(boolean enabled) { preferences.edit().putBoolean("launcher-light-theme", enabled).apply(); }
    boolean fullscreen() { return preferences.getBoolean("launcher-fullscreen", false); }
    void fullscreen(boolean enabled) { preferences.edit().putBoolean("launcher-fullscreen", enabled).apply(); }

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

    File defaultOFSFolder() { return new File(new File(context.getFilesDir(), "Mods"), "OperationFirestorm"); }
    File ofsFolder() {
        String path = preferences.getString(OFS_PATH, null);
        return path == null ? defaultOFSFolder() : new File(path);
    }
    boolean hasValidOFS() {
        File folder = ofsFolder();
        return folder.isDirectory() && LauncherGameFiles.missingArchive(folder, OFS_ARCHIVES) == null;
    }
    boolean ofsEnabled() { return preferences.getBoolean(OFS_ENABLED, false); }
    void ofsEnabled(boolean enabled) { preferences.edit().putBoolean(OFS_ENABLED, enabled).apply(); }
    void useDownloadedOFS(File folder) {
        preferences.edit().putString(OFS_PATH, folder.getAbsolutePath()).putBoolean(OFS_ENABLED, true).apply();
    }
    void clearDownloadedOFS() {
        preferences.edit().remove(OFS_PATH).putBoolean(OFS_ENABLED, false).apply();
    }
}
