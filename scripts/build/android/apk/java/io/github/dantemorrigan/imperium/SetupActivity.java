package io.github.dantemorrigan.imperium;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.view.WindowInsets;
import android.widget.ScrollView;
import android.widget.TextView;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.Locale;
import org.json.JSONObject;

import io.github.dantemorrigan.imperium.LauncherStrings.Key;

import static io.github.dantemorrigan.imperium.LauncherStrings.Key.*;

public final class SetupActivity extends Activity {
    private static final int GENERALS = 101;
    private static final int ZERO_HOUR = 102;
    private static final int ZERO_HOUR_MOVIES = 103;
    private static final int LANGUAGE_ARCHIVE = 104;
    private static final String[] DOCUMENT_COLUMNS = {Document.COLUMN_DOCUMENT_ID,
            Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE};
    private static final String COMPLETE = ".import-complete";
    private static final String[] GENERALS_ARCHIVES = {"INI.big", "W3D.big", "Textures.big", "Maps.big"};
    private static final String[] ZERO_HOUR_ARCHIVES = {"INIZH.big", "W3DZH.big", "TexturesZH.big", "MapsZH.big"};
    private LauncherScreen screen;
    private LauncherPreferences preferences;
    private LauncherStrings strings;
    private Key detail;
    private Object[] detailArgs = {};
    private boolean detailFailed;
    private boolean importing;
    private boolean launching;
    private boolean engineStarted;
    private Process gameDownload;
    private boolean gameDownloadCancelled;
    private int gameDownloadPercent = -1;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        logRendererDiagnostics();
        preferences = new LauncherPreferences(this);
        showLauncher(0);
    }

    private void showLauncher(int scrollPosition) {
        final boolean importsExpanded = screen != null && screen.importsExpanded();
        final boolean languageExpanded = screen != null && screen.languageExpanded();
        strings = new LauncherStrings(preferences.launcherLocale());
        screen = new LauncherScreen(this, strings, this::launchGame, () -> choose(GENERALS),
                () -> choose(ZERO_HOUR), () -> choose(ZERO_HOUR_MOVIES),
                this::chooseLauncherLanguage, this::chooseGameLanguage,
                () -> downloadLanguageArchive(true), () -> choose(LANGUAGE_ARCHIVE),
                this::downloadGame, this::cancelGameDownload, this::showGameFiles,
                importsExpanded, languageExpanded);
        ScrollView scroll = screen.view();
        getWindow().getDecorView().setSystemUiVisibility(0); // light icons on the dark launcher
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            scroll.setOnApplyWindowInsetsListener((view, insets) -> {
                Insets safe = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                view.setPadding(safe.left, safe.top, safe.right, safe.bottom);
                return insets;
            });
        }
        setContentView(scroll);
        scroll.requestApplyInsets();
        if (scrollPosition > 0) scroll.post(() -> scroll.scrollTo(0, scrollPosition));
        updateScreen();
    }

    private void chooseLauncherLanguage() {
        String[] language = {LauncherPreferences.SYSTEM, LauncherPreferences.EN, LauncherPreferences.RU};
        int selected = LauncherPreferences.EN.equals(preferences.launcherLanguage()) ? 1
                : LauncherPreferences.RU.equals(preferences.launcherLanguage()) ? 2 : 0;
        new AlertDialog.Builder(this).setTitle(strings.tr(LAUNCHER_LANGUAGE))
                .setSingleChoiceItems(new String[]{strings.tr(SYSTEM), "English", "Русский"}, selected,
                        (dialog, index) -> {
                            dialog.dismiss();
                            preferences.launcherLanguage(language[index]);
                            showLauncher(screen.view().getScrollY());
                        })
                .setNegativeButton(strings.tr(CANCEL), null).show();
    }

    private void chooseGameLanguage() {
        new AlertDialog.Builder(this).setTitle(strings.tr(GAME_LANGUAGE))
                .setSingleChoiceItems(new String[]{"English", "Русский"}, preferences.russianGame() ? 1 : 0,
                        (dialog, index) -> {
                            dialog.dismiss();
                            if (index == 1 && !preferences.hasLanguageArchive()) {
                                downloadLanguageArchive(true);
                                return;
                            }
                            preferences.russianGame(index == 1);
                            refresh(index == 1 ? GAME_RUSSIAN_SELECTED : GAME_ENGLISH_SELECTED, false);
                            screen.revealStatus();
                        })
                .setNegativeButton(strings.tr(CANCEL), null).show();
    }

    private void downloadLanguageArchive(boolean enableRussian) {
        if (importing || launching) return;
        importing = true;
        refresh(DOWNLOADING_PACK, false, 0);
        screen.revealStatus();
        File destination = preferences.languageArchive();
        new Thread(() -> {
            Key resultKey;
            Object[] resultArgs = {};
            boolean failed = false;
            try {
                LanguageArchive.downloadDefault(destination, percent ->
                        runOnUiThread(() -> {
                            if (!isFinishing() && !isDestroyed() && importing) {
                                refresh(DOWNLOADING_PACK, false, percent);
                            }
                        }));
                if (enableRussian) preferences.russianGame(true);
                resultKey = PACK_DOWNLOADED;
            } catch (LanguageArchive.Problem e) {
                resultKey = e.key;
                resultArgs = e.args;
                failed = true;
            } catch (Exception e) {
                android.util.Log.w("Imperium", "Language archive download failed", e);
                resultKey = PACK_DOWNLOAD_FAILED;
                failed = true;
            }
            final Key messageKey = resultKey;
            final Object[] messageArgs = resultArgs;
            final boolean hasError = failed;
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                importing = false;
                preferences.invalidateLanguageArchive();
                refresh(messageKey, hasError, messageArgs);
                screen.revealStatus();
            });
        }, "Imperium language download").start();
    }

    private void downloadGame() {
        if (importing || launching || (ready(GENERALS) && ready(ZERO_HOUR))) return;
        File root = LauncherGameFiles.downloadFolder(getFilesDir());
        File status = new File(getCacheDir(), "game-download-status.json");
        File executable = new File(getApplicationInfo().nativeLibraryDir, "libimperium_game_download.so");
        ProcessBuilder command = new ProcessBuilder(executable.getAbsolutePath(), "--download-game");
        command.environment().put("IMPERIUM_GAME_DATA_DIR", root.getAbsolutePath());
        command.environment().put("IMPERIUM_STATUS_FILE", status.getAbsolutePath());
        command.redirectOutput(new File("/dev/null"));
        command.redirectError(new File("/dev/null"));
        try {
            if (Files.isSymbolicLink(root.toPath())) throw new IOException("Download folder is a symbolic link");
            Files.deleteIfExists(status.toPath());
            gameDownload = command.start();
        } catch (IOException e) {
            android.util.Log.w("Imperium", "Could not start game downloader", e);
            refresh(GAME_DOWNLOAD_FAILED, true);
            screen.revealStatus();
            return;
        }
        importing = true;
        gameDownloadCancelled = false;
        gameDownloadPercent = -1;
        refresh(GAME_CONNECTING, false);
        screen.revealStatus();
        Process process = gameDownload;
        new Thread(() -> monitorGameDownload(process, status, root), "Imperium game download").start();
    }

    private void monitorGameDownload(Process process, File status, File root) {
        File generals = null;
        File zeroHour = null;
        try {
            while (process.isAlive()) {
                if (status.isFile()) {
                    JSONObject update = readDownloadStatus(status);
                    long total = update.optLong("total");
                    int percent = total > 0 && update.has("done")
                            ? (int) Math.min(100, 100 * update.getLong("done") / total) : -1;
                    Key stage;
                    switch (update.optString("stage")) {
                        case "download": stage = GAME_DOWNLOADING; break;
                        case "verify": stage = GAME_VERIFYING; break;
                        case "extract": stage = GAME_EXTRACTING; break;
                        default: stage = GAME_CONNECTING;
                    }
                    runOnUiThread(() -> {
                        if (isDestroyed() || gameDownload != process || gameDownloadCancelled) return;
                        if (detail == stage && gameDownloadPercent == percent) return;
                        gameDownloadPercent = percent;
                        refresh(stage, false);
                    });
                }
                Thread.sleep(200);
            }
            if (process.exitValue() == 0) {
                JSONObject result = readDownloadStatus(status);
                if (!"done".equals(result.getString("type"))) throw new IOException("Missing download result");
                generals = LauncherGameFiles.checkedDownloadEdition(root.getParentFile(),
                        result.getString("generals"), GENERALS_ARCHIVES);
                zeroHour = LauncherGameFiles.checkedDownloadEdition(root.getParentFile(),
                        result.getString("zeroHour"), ZERO_HOUR_ARCHIVES);
            }
        } catch (Exception e) {
            android.util.Log.w("Imperium", "Game archive download failed", e);
            process.destroy();
        }
        File baseGame = generals;
        File expansion = zeroHour;
        runOnUiThread(() -> {
            if (isDestroyed() || gameDownload != process) return;
            gameDownload = null;
            gameDownloadPercent = -1;
            importing = false;
            if (gameDownloadCancelled) {
                refresh(GAME_DOWNLOAD_CANCELLED, false);
            } else if (baseGame == null || expansion == null) {
                refresh(GAME_DOWNLOAD_FAILED, true);
            } else {
                preferences.useDownloadedGame(baseGame, expansion);
                refresh(null, false);
            }
        });
    }

    private static JSONObject readDownloadStatus(File status) throws Exception {
        return new JSONObject(new String(Files.readAllBytes(status.toPath()),
                java.nio.charset.StandardCharsets.UTF_8));
    }

    private void showGameFiles() {
        if (importing || launching) return;
        File privateFiles = getFilesDir();
        boolean managed = LauncherGameFiles.hasDownloadedCopy(privateFiles);
        boolean removable = managed && LauncherGameFiles.hasOwnershipReceipt(privateFiles);
        String paths = strings.tr(GAME_FILES_PATHS,
                ready(GENERALS) ? dir(GENERALS).getAbsolutePath() : strings.tr(GAME_FILES_MISSING),
                ready(ZERO_HOUR) ? dir(ZERO_HOUR).getAbsolutePath() : strings.tr(GAME_FILES_MISSING));
        if (managed) {
            paths += "\n\n" + strings.tr(GAME_FILES_MANAGED_PATH,
                    LauncherGameFiles.downloadFolder(privateFiles).getAbsolutePath());
            if (!removable) paths += "\n" + strings.tr(GAME_FILES_LEGACY);
        }
        if (LauncherGameFiles.hasPreservedFiles(privateFiles)) {
            paths += "\n\n" + strings.tr(GAME_FILES_PRESERVED_PATH,
                    LauncherGameFiles.preservedFolder(privateFiles).getAbsolutePath());
        }
        TextView message = new TextView(this);
        message.setText(strings.tr(GAME_FILES_ANDROID_PRIVATE) + "\n\n" + paths);
        message.setTextIsSelectable(true);
        int padding = Math.round(24 * getResources().getDisplayMetrics().density);
        message.setPadding(padding, padding / 2, padding, padding / 2);
        ScrollView scroll = new ScrollView(this);
        scroll.addView(message);
        AlertDialog.Builder details = new AlertDialog.Builder(this)
                .setTitle(strings.tr(GAME_FILES)).setView(scroll).setNegativeButton(strings.tr(CLOSE), null);
        if (removable) details.setNeutralButton(strings.tr(REMOVE_GAME_FILES), (dialog, button) -> confirmRemoveGame());
        details.show();
    }

    private void confirmRemoveGame() {
        if (importing || launching || !LauncherGameFiles.hasOwnershipReceipt(getFilesDir())) return;
        String path = LauncherGameFiles.downloadFolder(getFilesDir()).getAbsolutePath();
        new AlertDialog.Builder(this)
                .setTitle(strings.tr(REMOVE_GAME_FILES)).setMessage(strings.tr(REMOVE_GAME_CONFIRM, path))
                .setNegativeButton(strings.tr(CANCEL), null)
                .setPositiveButton(strings.tr(REMOVE_GAME_FILES), (dialog, button) -> removeDownloadedGame())
                .show();
    }

    private void removeDownloadedGame() {
        if (importing || launching || !LauncherGameFiles.hasDownloadedCopy(getFilesDir())) return;
        importing = true;
        refresh(REMOVING_GAME_FILES, false);
        screen.revealStatus();
        new Thread(() -> {
            Key result;
            File retained = null;
            try {
                retained = LauncherGameFiles.removeDownloadedCopy(getFilesDir());
                result = retained == null ? GAME_FILES_REMOVED : GAME_FILES_REMOVED_KEEP;
            } catch (IOException failure) {
                android.util.Log.w("Imperium", "Could not remove downloaded game copy", failure);
                result = GAME_FILES_REMOVE_FAILED;
            }
            if (!LauncherGameFiles.hasDownloadedCopy(getFilesDir())) preferences.clearDownloadedGame();
            final Key message = result;
            final String retainedPath = retained == null ? null : retained.getAbsolutePath();
            runOnUiThread(() -> {
                importing = false;
                if (retainedPath == null) refresh(message, message == GAME_FILES_REMOVE_FAILED);
                else refresh(message, false, retainedPath);
            });
        }, "Imperium remove downloaded game").start();
    }

    private void cancelGameDownload() {
        if (gameDownload == null || !gameDownload.isAlive()) return;
        gameDownloadCancelled = true;
        gameDownload.destroy();
    }

    @Override protected void onDestroy() {
        cancelGameDownload();
        super.onDestroy();
    }

    private void launchGame() {
        if (importing || launching || !ready(GENERALS) || !ready(ZERO_HOUR)) return;
        launching = true;
        refresh(PREPARE_FILES, false);
        new Thread(() -> {
            boolean failure = false;
            try {
                // Keep the existing profile and archives; refresh only bundled assets.
                stageFonts();
                refreshEngineOverlay();
            } catch (IOException e) {
                android.util.Log.w("Imperium", "Launch preparation failed", e);
                failure = true;
            }
            final boolean result = failure;
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                if (result) {
                    launching = false;
                    refresh(PREPARE_FAILED, true);
                } else {
                    engineStarted = true;
                    startActivity(new Intent(this, GameActivity.class));
                }
            });
        }, "Imperium launch preparation").start();
    }

    @Override protected void onResume() {
        super.onResume();
        if (engineStarted) {
            engineStarted = false;
            launching = false;
            refresh(null, false);
        } else {
            updateScreen();
        }
    }

    // Print only recent renderer warnings, for a failed LAN QA launch.
    private void logRendererDiagnostics() {
        File[] logs = getCacheDir().listFiles((dir, name) ->
                name.endsWith("_d3d8.log") || name.endsWith("_d3d9.log"));
        if (logs == null) return;
        for (File file : logs) {
            if (!file.isFile() || file.length() > 131072L) continue;
            try (java.io.BufferedReader reader = new java.io.BufferedReader(new java.io.FileReader(file))) {
                int emitted = 0;
                for (String line; emitted < 32 && (line = reader.readLine()) != null;) {
                    if (line.startsWith("err:") || line.startsWith("warn:")) {
                        android.util.Log.w("ImperiumRenderer", line);
                        emitted++;
                    }
                }
            } catch (IOException ignored) { }
        }
    }

    private String edition(int request) { return request == GENERALS ? "Generals" : "GeneralsZH"; }
    private File dir(int request) { return preferences.gameFolder(edition(request)); }
    private boolean ready(int request) {
        File folder = dir(request);
        String[] required = request == GENERALS ? GENERALS_ARCHIVES : ZERO_HOUR_ARCHIVES;
        if (folder.equals(preferences.importedGameFolder(edition(request)))) {
            return new File(folder, COMPLETE).isFile() && LauncherGameFiles.missingArchive(folder, required) == null;
        }
        try {
            LauncherGameFiles.checkedDownloadEdition(getFilesDir(), folder.getAbsolutePath(), required);
            return true;
        } catch (IOException failure) {
            return false;
        }
    }

    private static boolean containsMovies(File folder) {
        String[] clips = folder.list((dir, name) -> {
            String lower = name.toLowerCase(Locale.ROOT);
            return lower.endsWith(".bik") || lower.endsWith(".bik.bak");
        });
        return clips != null && clips.length > 0;
    }

    private boolean moviesReady() {
        File data = new File(dir(ZERO_HOUR), "Data");
        if (containsMovies(new File(data, "Movies"))) return true;
        File[] languageFolders = data.listFiles(File::isDirectory);
        if (languageFolders != null)
            for (File language : languageFolders)
                if (containsMovies(new File(language, "Movies"))) return true;
        return false;
    }

    private void refresh(Key detail, boolean failed, Object... args) {
        this.detail = detail;
        detailFailed = failed;
        detailArgs = args;
        updateScreen();
    }

    private void updateScreen() {
        if (isDestroyed() || screen == null) return;
        boolean zhReady = ready(ZERO_HOUR);
        screen.update(ready(GENERALS), zhReady, zhReady && moviesReady(),
                importing || launching, launching, detailFailed,
                detail == null ? null : strings.tr(detail, detailArgs),
                preferences.launcherLanguage(), preferences.russianGame(), preferences.hasLanguageArchive(),
                gameDownload != null, gameDownloadPercent,
                LauncherGameFiles.hasDownloadedCopy(getFilesDir())
                        || LauncherGameFiles.hasPreservedFiles(getFilesDir()));
    }

    private void choose(int request) {
        final Intent picker = new Intent(request == LANGUAGE_ARCHIVE
                ? Intent.ACTION_OPEN_DOCUMENT : Intent.ACTION_OPEN_DOCUMENT_TREE)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        if (request == LANGUAGE_ARCHIVE)
            picker.addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"); // SAF providers label .big inconsistently
        try {
            startActivityForResult(picker, request);
        } catch (ActivityNotFoundException e) {
            refresh(PICKER_FAILED, true);
            screen.revealStatus();
        }
    }

    @Override public void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if ((request != GENERALS && request != ZERO_HOUR && request != ZERO_HOUR_MOVIES
                && request != LANGUAGE_ARCHIVE) || result != RESULT_OK
                || data == null || data.getData() == null || importing || launching) return;
        Uri source = data.getData();
        importing = true;
        refresh(request == LANGUAGE_ARCHIVE ? COPY_PACK : request == ZERO_HOUR_MOVIES ? COPY_MOVIES
                : request == GENERALS ? COPY_GENERALS : COPY_ZH, false);
        screen.revealStatus();
        File languageDestination = preferences.languageArchive();
        new Thread(() -> {
            Key resultKey;
            Object[] resultArgs = {};
            boolean foundError = false;
            try {
                if (request == LANGUAGE_ARCHIVE) {
                    try (InputStream input = getContentResolver().openInputStream(source)) {
                        LanguageArchive.install(input, languageDestination);
                    }
                    resultKey = PACK_IMPORTED;
                } else if (request == ZERO_HOUR_MOVIES) {
                    int count = importMovies(source, dir(ZERO_HOUR));
                    if (count == 0) throw new LanguageArchive.Problem(NO_MOVIES);
                    resultKey = MOVIES_IMPORTED;
                    resultArgs = new Object[]{count};
                } else {
                    importArchives(source, request);
                    preferences.useImportedGame(edition(request));
                    resultKey = request == GENERALS ? GENERALS_IMPORTED : ZH_IMPORTED;
                }
            } catch (LanguageArchive.Problem e) {
                resultKey = e.key;
                resultArgs = e.args;
                foundError = true;
            } catch (Exception e) {
                android.util.Log.w("Imperium", "Asset import failed", e);
                resultKey = IMPORT_FAILED;
                foundError = true;
            }
            final Key resultMessage = resultKey;
            final boolean importFailed = foundError;
            final Object[] shownArgs = resultArgs;
            runOnUiThread(() -> {
                importing = false;
                if (request == LANGUAGE_ARCHIVE) preferences.invalidateLanguageArchive();
                refresh(resultMessage, importFailed, shownArgs);
            });
        }, "Imperium asset import").start();
    }

    private void refreshEngineOverlay() throws IOException {
        // Original game archives survive updates. Only refresh the source-built
        // engine overlay supplied by the currently installed APK.
        File overlay = new File(dir(ZERO_HOUR), "generalsx.big");
        File temp = new File(dir(ZERO_HOUR), "generalsx.update.tmp");
        try (InputStream in = getAssets().open("generalsx.big")) {
            copy(in, temp);
            Files.move(temp.toPath(), overlay.toPath(),
                    StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
        } finally {
            if (temp.isFile()) temp.delete();
        }
    }

    private void stageFonts() throws IOException {
        File fonts = new File(getFilesDir(), "fonts");
        if (!fonts.isDirectory() && !fonts.mkdir()) throw new IOException("Cannot create fonts directory");
        for (String name : getAssets().list("fonts")) {
            if (!name.endsWith(".ttf")) continue;
            try (InputStream in = getAssets().open("fonts/" + name)) {
                copy(in, new File(fonts, name));
            }
        }
        if (!new File(fonts, "arial.ttf").isFile()) throw new IOException("Missing default font");
    }

    private void importArchives(Uri tree, int request) throws IOException {
        File target = preferences.importedGameFolder(edition(request));
        File tmp = new File(target.getParentFile(), target.getName() + ".staging");
        clearDirectory(tmp);
        if (!tmp.mkdir()) throw new LanguageArchive.Problem(IMPORT_STAGING);
        try {
            String id = DocumentsContract.getTreeDocumentId(tree);
            java.util.Set<String> names = new java.util.HashSet<>();
            try (Cursor c = children(tree, id)) {
                while (c.moveToNext()) {
                    String name = c.getString(1);
                    if (name == null || !name.matches("[A-Za-z0-9_ .()!-]+")
                            || Document.MIME_TYPE_DIR.equals(c.getString(2))) continue;
                    String lower = name.toLowerCase(Locale.ROOT);
                    if (!lower.endsWith(".big") || lower.startsWith("generalsx")) continue;
                    if (!names.add(lower)) throw new LanguageArchive.Problem(IMPORT_DUPLICATE, name);
                    Uri file = DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0));
                    try (InputStream in = getContentResolver().openInputStream(file)) {
                        copy(in, new File(tmp, name));
                    }
                }
            }
            String missing = LauncherGameFiles.missingArchive(tmp,
                    request == GENERALS ? GENERALS_ARCHIVES : ZERO_HOUR_ARCHIVES);
            if (missing != null) throw new LanguageArchive.Problem(IMPORT_MISSING, missing);
            if (request == ZERO_HOUR) {
                importMovies(tree, tmp);
                importScripts(tree, tmp);
                try (InputStream in = getAssets().open("generalsx.big")) {
                    copy(in, new File(tmp, "generalsx.big"));
                }
            }
            if (!new File(tmp, COMPLETE).createNewFile()) throw new LanguageArchive.Problem(IMPORT_MARKER);
            File old = new File(target.getParentFile(), target.getName() + ".previous");
            clearDirectory(old);
            if (target.exists() && !target.renameTo(old)) throw new LanguageArchive.Problem(IMPORT_PREVIOUS);
            if (!tmp.renameTo(target)) {
                if (old.exists()) old.renameTo(target);
                throw new LanguageArchive.Problem(IMPORT_RENAME);
            }
            clearDirectory(old);
        } finally {
            clearDirectory(tmp);
        }
    }

    private Cursor children(Uri tree, String id) throws IOException {
        Uri list = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id);
        Cursor cursor = getContentResolver().query(list, DOCUMENT_COLUMNS, null, null, null);
        if (cursor == null) throw new LanguageArchive.Problem(IMPORT_FOLDER);
        return cursor;
    }

    private int importScripts(Uri tree, File target) throws IOException {
        String dataId = childDirectory(tree, DocumentsContract.getTreeDocumentId(tree), "Data");
        if (dataId == null) return 0;
        String scriptsId = childDirectory(tree, dataId, "Scripts");
        if (scriptsId == null) return 0;

        File destination = new File(new File(target, "Data"), "Scripts");
        int count = 0;
        try (Cursor c = children(tree, scriptsId)) {
            while (c.moveToNext()) {
                String name = c.getString(1);
                if (Document.MIME_TYPE_DIR.equals(c.getString(2)) || name == null
                        || !name.matches("[A-Za-z0-9_ .()!-]+")) continue;
                String lower = name.toLowerCase(Locale.ROOT);
                if (!lower.endsWith(".scb") && !lower.endsWith(".ini")) continue;

                Files.createDirectories(destination.toPath());
                File temp = File.createTempFile("script-", ".tmp", destination);
                Uri file = DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0));
                try {
                    try (InputStream in = getContentResolver().openInputStream(file)) {
                        copy(in, temp);
                    }
                    Files.move(temp.toPath(), new File(destination, name).toPath(),
                            StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
                } finally {
                    Files.deleteIfExists(temp.toPath());
                }
                count++;
            }
        }
        return count;
    }

    private int importMovies(Uri tree, File target) throws IOException {
        String dataId = childDirectory(tree, DocumentsContract.getTreeDocumentId(tree), "Data");
        if (dataId == null) return 0;

        File data = new File(target, "Data");
        int count = copyMovieDirectory(tree, childDirectory(tree, dataId, "Movies"), new File(data, "Movies"));
        try (Cursor c = children(tree, dataId)) {
            while (c.moveToNext()) {
                String name = c.getString(1);
                if (!Document.MIME_TYPE_DIR.equals(c.getString(2)) || name == null
                        || !name.matches("[A-Za-z][A-Za-z _-]*") || name.equalsIgnoreCase("Movies")) continue;
                String moviesId = childDirectory(tree, c.getString(0), "Movies");
                File destination = new File(new File(data, name.toLowerCase(Locale.ROOT)), "Movies");
                count += copyMovieDirectory(tree, moviesId, destination);
            }
        }
        return count;
    }

    private String childDirectory(Uri tree, String parent, String name) throws IOException {
        try (Cursor c = children(tree, parent)) {
            while (c.moveToNext()) {
                if (Document.MIME_TYPE_DIR.equals(c.getString(2)) && name.equalsIgnoreCase(c.getString(1)))
                    return c.getString(0);
            }
        }
        return null;
    }

    private int copyMovieDirectory(Uri tree, String moviesId, File target) throws IOException {
        if (moviesId == null) return 0;

        int count = 0;
        try (Cursor c = children(tree, moviesId)) {
            while (c.moveToNext()) {
                String name = c.getString(1);
                if (Document.MIME_TYPE_DIR.equals(c.getString(2)) || name == null
                        || !name.matches("[A-Za-z0-9_ .()!-]+")) continue;
                name = name.toLowerCase(Locale.ROOT);
                if (!name.endsWith(".bik") && !name.endsWith(".bik.bak")) continue;

                Files.createDirectories(target.toPath());
                File temp = File.createTempFile("movie-", ".tmp", target);
                Uri file = DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0));
                try {
                    try (InputStream in = getContentResolver().openInputStream(file)) {
                        copy(in, temp);
                    }
                    Files.move(temp.toPath(), new File(target, name).toPath(),
                            StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
                } finally {
                    Files.deleteIfExists(temp.toPath());
                }
                count++;
            }
        }
        return count;
    }

    private static void copy(InputStream in, File dest) throws IOException {
        if (in == null) throw new LanguageArchive.Problem(IMPORT_FILE, dest.getName());
        try (FileOutputStream out = new FileOutputStream(dest)) {
            byte[] buf = new byte[128 * 1024];
            int n;
            while ((n = in.read(buf)) != -1) out.write(buf, 0, n);
        }
    }

    private static void clearDirectory(File directory) throws IOException {
        if (directory.isDirectory() && !Files.isSymbolicLink(directory.toPath())) {
            File[] children = directory.listFiles();
            if (children == null) throw new IOException("Could not list staging files");
            for (File child : children) clearDirectory(child);
        }
        Files.deleteIfExists(directory.toPath());
    }
}
