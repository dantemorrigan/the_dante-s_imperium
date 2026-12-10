package io.github.dantemorrigan.imperium;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.DocumentsContract;
import android.provider.Settings;
import android.provider.DocumentsContract.Document;
import android.view.View;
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
    static final String[] GENERALS_ARCHIVES = {"INI.big", "W3D.big", "Textures.big", "Maps.big"};
    static final String[] ZERO_HOUR_ARCHIVES = {"INIZH.big", "W3DZH.big", "TexturesZH.big", "MapsZH.big"};
    private LauncherScreen screen;
    private LauncherPreferences preferences;
    private LauncherStrings strings;
    private LauncherUpdates updater;
    private LauncherUpdates.Update releaseUpdate;
    private File stagedUpdate;
    private Key updateMessage;
    private Object[] updateMessageArgs = {};
    private boolean checkingUpdate, downloadingUpdate;
    private Key detail;
    private Object[] detailArgs = {};
    private boolean detailFailed;
    private boolean importing;
    private boolean launching;
    private boolean engineStarted;
    private GameDownloadService.State gameDownload = GameDownloadService.State.IDLE;
    private final GameDownloadService.Observer gameDownloadObserver = this::onGameDownload;

    private int page, faqReturn = LauncherScreen.HOME;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        logRendererDiagnostics();
        preferences = new LauncherPreferences(this);
        updater = new LauncherUpdates(this);
        boolean installed = ready(GENERALS) && ready(ZERO_HOUR);
        page = preferences.setupStep(installed);
        if (page < LauncherScreen.LANGUAGE || page > LauncherScreen.HOME) page = LauncherScreen.LANGUAGE;
        if (page > LauncherScreen.FILES && page < LauncherScreen.HOME && !installed) page = LauncherScreen.FILES;
        if (installed && page == LauncherScreen.HOME) preferences.setupStep(page);
        showLauncher(0);
    }

    private void showLauncher(int scrollPosition) {
        strings = new LauncherStrings(preferences.launcherLocale());
        screen = new LauncherScreen(this, strings, this::launchGame, () -> choose(GENERALS),
                () -> choose(ZERO_HOUR), () -> choose(ZERO_HOUR_MOVIES),
                this::chooseLauncherLanguage, this::chooseGameLanguage,
                () -> downloadLanguageArchive(true), () -> choose(LANGUAGE_ARCHIVE),
                this::downloadGame, this::cancelGameDownload, this::showGameFiles,
                this::toggleOFS, this::downloadOFS, this::confirmRemoveOFS,
                this::confirmRemoveLanguage, this::toggleFullscreen, preferences.lightTheme(), this::toggleTheme,
                this::chooseControlProfile, this::toggleAutoUpdate, this::chooseUpdateChannel,
                () -> checkReleaseUpdates(true), this::downloadOrInstallUpdate, this::navigate);
        ScrollView scroll = screen.view();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            scroll.setOnApplyWindowInsetsListener((view, insets) -> {
                Insets safe = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                view.setPadding(safe.left, safe.top, safe.right, safe.bottom);
                return insets;
            });
        }
        setContentView(scroll);
        applyFullscreen();
        screen.show(page, false);
        scroll.requestApplyInsets();
        if (scrollPosition > 0) scroll.post(() -> scroll.scrollTo(0, scrollPosition));
        updateScreen();
    }

    private void navigate(int destination) {
        if (destination == -1) destination = faqReturn;
        if (destination == LauncherScreen.FAQ_PAGE) faqReturn = page;
        if (page <= LauncherScreen.FINISH && destination <= LauncherScreen.HOME) {
            if (isBusy()) return;
            if ((page == LauncherScreen.FILES && destination > page || destination == LauncherScreen.HOME)
                    && !(ready(GENERALS) && ready(ZERO_HOUR))) return;
        }
        boolean animate = page == LauncherScreen.FINISH && destination == LauncherScreen.HOME;
        if (page != destination && destination <= LauncherScreen.HOME && !isBusy()) {
            detail = null;
            detailArgs = new Object[0];
            detailFailed = false;
        }
        page = destination;
        if (page <= LauncherScreen.HOME) preferences.setupStep(page);
        screen.show(page, animate);
        updateScreen();
    }

    @Override public void onBackPressed() {
        if (page == LauncherScreen.FAQ_PAGE) navigate(-1);
        else if (page == LauncherScreen.SETTINGS) navigate(LauncherScreen.HOME);
        else if (page > LauncherScreen.LANGUAGE && page < LauncherScreen.HOME && !isBusy()) navigate(page - 1);
        else super.onBackPressed();
    }

    private void toggleTheme() {
        preferences.lightTheme(!preferences.lightTheme());
        showLauncher(screen.view().getScrollY());
    }

    private android.content.Context dialogContext() {
        return new android.view.ContextThemeWrapper(this, preferences.lightTheme()
                ? android.R.style.Theme_Material_Light_NoActionBar : android.R.style.Theme_Material_NoActionBar);
    }

    private void toggleFullscreen() {
        preferences.fullscreen(!preferences.fullscreen());
        applyFullscreen();
    }

    private void applyFullscreen() {
        boolean enabled = preferences.fullscreen();
        boolean light = preferences.lightTheme();
        if (Build.VERSION.SDK_INT < 35) {
            getWindow().setStatusBarColor(screen.backgroundColor());
            getWindow().setNavigationBarColor(screen.backgroundColor());
            getWindow().setNavigationBarDividerColor(screen.backgroundColor());
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && getWindow().getInsetsController() != null) {
            android.view.WindowInsetsController controller = getWindow().getInsetsController();
            int barAppearance = android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                    | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            controller.setSystemBarsAppearance(light ? barAppearance : 0, barAppearance);
            controller.setSystemBarsBehavior(android.view.WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            if (enabled) controller.hide(WindowInsets.Type.systemBars());
            else controller.show(WindowInsets.Type.systemBars());
        } else {
            int flags = light ? View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR : 0;
            if (enabled) flags |= View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                    | View.SYSTEM_UI_FLAG_FULLSCREEN;
            getWindow().getDecorView().setSystemUiVisibility(flags);
        }
        screen.setFullscreen(enabled);
    }

    private void confirmRemoveLanguage() {
        if (isBusy() || !preferences.hasLanguageArchive()) return;
        new AlertDialog.Builder(dialogContext()).setTitle(strings.tr(REMOVE_PACK))
                .setMessage(strings.tr(REMOVE_PACK_CONFIRM))
                .setNegativeButton(strings.tr(CANCEL), null)
                .setPositiveButton(strings.tr(REMOVE_PACK), (dialog, button) -> {
                    if (isBusy()) return;
                    File archive = preferences.languageArchive();
                    if (archive.exists() && !archive.delete()) {
                        refresh(REMOVE_PACK_FAILED, true);
                        return;
                    }
                    preferences.russianGame(false);
                    preferences.invalidateLanguageArchive();
                    refresh(PACK_REMOVED, false);
                }).show();
    }

    private void chooseLauncherLanguage() {
        String[] language = {LauncherPreferences.SYSTEM, LauncherPreferences.EN, LauncherPreferences.RU};
        int selected = LauncherPreferences.EN.equals(preferences.launcherLanguage()) ? 1
                : LauncherPreferences.RU.equals(preferences.launcherLanguage()) ? 2 : 0;
        new AlertDialog.Builder(dialogContext()).setTitle(strings.tr(LAUNCHER_LANGUAGE))
                .setSingleChoiceItems(new String[]{strings.tr(SYSTEM), "English", "Русский"}, selected,
                        (dialog, index) -> {
                            dialog.dismiss();
                            preferences.launcherLanguage(language[index]);
                            showLauncher(screen.view().getScrollY());
                        })
                .setNegativeButton(strings.tr(CANCEL), null).show();
    }

    private void chooseControlProfile() {
        if (isBusy()) return;
        int selected = preferences.controlProfile() == LauncherControlProfile.CLASSIC ? 1 : 0;
        new AlertDialog.Builder(dialogContext()).setTitle(strings.tr(CONTROL_SETTINGS))
                .setSingleChoiceItems(new String[]{strings.tr(CONTROL_MODERN), strings.tr(CONTROL_CLASSIC)}, selected,
                        (dialog, index) -> {
                            dialog.dismiss();
                            if (isBusy()) return;
                            preferences.controlProfile(index == 1 ? LauncherControlProfile.CLASSIC
                                    : LauncherControlProfile.MODERN);
                            updateScreen();
                        })
                .setNegativeButton(strings.tr(CANCEL), null).show();
    }

    private void chooseGameLanguage() {
        new AlertDialog.Builder(dialogContext()).setTitle(strings.tr(GAME_LANGUAGE))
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
        if (isBusy()) return;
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

    private boolean isBusy() {
        return importing || launching || gameDownload.active;
    }

    private void downloadGame() {
        if (isBusy() || (ready(GENERALS) && ready(ZERO_HOUR))) return;
        beginBackgroundDownload(false);
    }

    private void beginBackgroundDownload(boolean firestorm) {
        GameDownloadService.begin(this, firestorm);
        screen.revealStatus();
        if (gameDownload.active && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
                && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                && !getPreferences(MODE_PRIVATE).getBoolean("game-download-notification-asked", false)) {
            getPreferences(MODE_PRIVATE).edit().putBoolean("game-download-notification-asked", true).apply();
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 105);
        }
    }

    private void onGameDownload(GameDownloadService.State state) {
        if (gameDownload == state) return;
        gameDownload = state;
        refresh(state.detail, state.failed);
    }

    @Override protected void onStart() {
        super.onStart();
        GameDownloadService.observe(gameDownloadObserver);
    }

    @Override protected void onStop() {
        GameDownloadService.removeObserver(gameDownloadObserver);
        super.onStop();
    }

    private void showGameFiles() {
        if (isBusy()) return;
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
        TextView message = new TextView(dialogContext());
        message.setText(strings.tr(GAME_FILES_ANDROID_PRIVATE) + "\n\n" + paths);
        message.setTextIsSelectable(true);
        int padding = Math.round(24 * getResources().getDisplayMetrics().density);
        message.setPadding(padding, padding / 2, padding, padding / 2);
        ScrollView scroll = new ScrollView(this);
        scroll.addView(message);
        AlertDialog.Builder details = new AlertDialog.Builder(dialogContext())
                .setTitle(strings.tr(GAME_FILES)).setView(scroll).setNegativeButton(strings.tr(CLOSE), null);
        if (removable) details.setNeutralButton(strings.tr(REMOVE_GAME_FILES), (dialog, button) -> confirmRemoveGame());
        details.show();
    }

    private void confirmRemoveGame() {
        if (isBusy() || !LauncherGameFiles.hasOwnershipReceipt(getFilesDir())) return;
        String path = LauncherGameFiles.downloadFolder(getFilesDir()).getAbsolutePath();
        new AlertDialog.Builder(dialogContext())
                .setTitle(strings.tr(REMOVE_GAME_FILES)).setMessage(strings.tr(REMOVE_GAME_CONFIRM, path))
                .setNegativeButton(strings.tr(CANCEL), null)
                .setPositiveButton(strings.tr(REMOVE_GAME_FILES), (dialog, button) -> removeDownloadedGame())
                .show();
    }

    private void removeDownloadedGame() {
        if (isBusy() || !LauncherGameFiles.hasDownloadedCopy(getFilesDir())) return;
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
        GameDownloadService.cancel(this);
    }

    private void toggleOFS() {
        if (isBusy()) return;
        boolean next = !preferences.ofsEnabled();
        preferences.ofsEnabled(next);
        if (next && !preferences.hasValidOFS()) {
            refresh(OFS_NEED_DOWNLOAD, false);
        } else {
            refresh(null, false);
        }
    }

    private void downloadOFS() {
        if (isBusy() || preferences.hasValidOFS()) return;
        beginBackgroundDownload(true);
    }

    private void confirmRemoveOFS() {
        if (isBusy() || !preferences.hasValidOFS()) return;
        new AlertDialog.Builder(dialogContext())
                .setTitle(strings.tr(OFS_REMOVE))
                .setMessage(strings.tr(OFS_REMOVE_CONFIRM))
                .setNegativeButton(strings.tr(CANCEL), null)
                .setPositiveButton(strings.tr(OFS_REMOVE), (dialog, button) -> removeOFS())
                .show();
    }

    private void removeOFS() {
        if (isBusy()) return;
        importing = true;
        refresh(OFS_REMOVE, false);
        File root = preferences.defaultOFSFolder();
        new Thread(() -> {
            deleteRecursively(root);
            preferences.clearDownloadedOFS();
            runOnUiThread(() -> {
                if (isDestroyed()) return;
                importing = false;
                refresh(OFS_REMOVED, false);
            });
        }, "Imperium remove OFS").start();
    }

    private static void deleteRecursively(File target) {
        if (target == null || !target.exists()) return;
        if (target.isDirectory() && !Files.isSymbolicLink(target.toPath())) {
            File[] children = target.listFiles();
            if (children != null) {
                for (File child : children) deleteRecursively(child);
            }
        }
        target.delete();
    }

    private void launchGame() {
        if (isBusy() || !ready(GENERALS) || !ready(ZERO_HOUR)) return;
        if (preferences.ofsEnabled() && !preferences.hasValidOFS()) {
            refresh(OFS_NEED_DOWNLOAD, true);
            screen.revealStatus();
            return;
        }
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
        logRendererDiagnostics();
        if (engineStarted) {
            engineStarted = false;
            launching = false;
            refresh(null, false);
        } else {
            updateScreen();
        }
        if (preferences.autoUpdate() && stagedUpdate == null) checkReleaseUpdates(false);
    }

    private boolean previewsEnabled() {
        return preferences.includePreviews(updater.isPreviewBuild());
    }

    private void toggleAutoUpdate(boolean enabled) {
        preferences.autoUpdate(enabled);
        if (enabled) checkReleaseUpdates(false);
    }

    private void chooseUpdateChannel() {
        if (checkingUpdate || downloadingUpdate) return;
        new AlertDialog.Builder(dialogContext()).setTitle(strings.tr(UPDATE_TITLE))
                .setSingleChoiceItems(new String[]{strings.tr(UPDATE_STABLE), strings.tr(UPDATE_PREVIEW)},
                        previewsEnabled() ? 1 : 0, (dialog, selected) -> {
                            dialog.dismiss();
                            if (previewsEnabled() == (selected == 1)) return;
                            preferences.setIncludePreviews(selected == 1);
                            releaseUpdate = null;
                            stagedUpdate = null;
                            updateMessage = null;
                            if (preferences.autoUpdate()) checkReleaseUpdates(false);
                            else renderUpdate();
                        }).setNegativeButton(strings.tr(CANCEL), null).show();
    }

    private void renderUpdate() {
        if (screen == null || isDestroyed()) return;
        String current = strings.tr(UPDATE_INSTALLED, updater.installedVersion());
        String available = releaseUpdate == null ? null : strings.tr(UPDATE_AVAILABLE, releaseUpdate.tag);
        String action = releaseUpdate == null ? null : strings.tr(stagedUpdate == null ? UPDATE_DOWNLOAD : UPDATE_INSTALL);
        String detailText = updateMessage == null ? available : strings.tr(updateMessage, updateMessageArgs);
        screen.setReleaseUpdate(preferences.autoUpdate(), previewsEnabled(), !checkingUpdate && !downloadingUpdate,
                !checkingUpdate && !downloadingUpdate, detailText == null ? current : current + "\n" + detailText,
                action, !checkingUpdate && !downloadingUpdate && !isBusy(), available);
    }

    private void setUpdateMessage(Key message, Object... args) {
        updateMessage = message;
        updateMessageArgs = args;
        renderUpdate();
    }

    private void checkReleaseUpdates(boolean manual) {
        if (checkingUpdate || downloadingUpdate) return;
        checkingUpdate = true;
        boolean previews = previewsEnabled();
        if (manual) setUpdateMessage(UPDATE_CHECKING);
        else renderUpdate();
        LauncherUpdates.WORKER.execute(() -> {
            try {
                LauncherUpdates.Update found = updater.check(previews);
                runOnUiThread(() -> {
                    checkingUpdate = false;
                    if (!manual && !preferences.autoUpdate()) { renderUpdate(); return; }
                    if (found == null || releaseUpdate == null || !releaseUpdate.hash.equals(found.hash)) stagedUpdate = null;
                    releaseUpdate = found;
                    if (found == null) setUpdateMessage(manual ? UPDATE_LATEST : null);
                    else if (stagedUpdate != null) setUpdateMessage(UPDATE_INSTALL_READY);
                    else setUpdateMessage(UPDATE_AVAILABLE, found.tag);
                });
            } catch (Exception e) {
                // Do not log request/redirect URLs, which can carry CDN credentials.
                runOnUiThread(() -> {
                    checkingUpdate = false;
                    if (manual) setUpdateMessage(UPDATE_CHECK_FAILED);
                    else renderUpdate();
                });
            }
        });
    }

    private void downloadOrInstallUpdate() {
        if (releaseUpdate == null || checkingUpdate || downloadingUpdate || isBusy()) return;
        if (stagedUpdate != null && stagedUpdate.isFile()) {
            showAndroidInstaller();
            return;
        }
        stagedUpdate = null;
        downloadingUpdate = true;
        LauncherUpdates.Update target = releaseUpdate;
        setUpdateMessage(UPDATE_DOWNLOADING, 0);
        LauncherUpdates.WORKER.execute(() -> {
            try {
                File verified = updater.stage(target, percent ->
                        runOnUiThread(() -> setUpdateMessage(UPDATE_DOWNLOADING, percent)));
                runOnUiThread(() -> {
                    downloadingUpdate = false;
                    stagedUpdate = verified;
                    setUpdateMessage(UPDATE_INSTALL_READY);
                });
            } catch (Exception failure) {
                runOnUiThread(() -> {
                    downloadingUpdate = false;
                    setUpdateMessage(UPDATE_DOWNLOAD_FAILED);
                });
            }
        });
    }

    private void showAndroidInstaller() {
        if (!getPackageManager().canRequestPackageInstalls()) {
            new AlertDialog.Builder(dialogContext()).setTitle(strings.tr(UPDATE_INSTALL))
                    .setMessage(strings.tr(UPDATE_ALLOW_INSTALL))
                    .setNegativeButton(strings.tr(CANCEL), null)
                    .setPositiveButton(strings.tr(UPDATE_OPEN_SETTINGS), (d, index) -> {
                        try {
                            startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:" + getPackageName())));
                        } catch (ActivityNotFoundException | SecurityException e) {
                            setUpdateMessage(UPDATE_INSTALL_FAILED);
                        }
                    }).show();
            return;
        }
        Intent installer = new Intent(Intent.ACTION_VIEW)
                .setDataAndType(UpdateApkProvider.uri(this, stagedUpdate), LauncherUpdates.APK_MIME)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        try {
            startActivity(installer);
        } catch (ActivityNotFoundException | SecurityException e) {
            setUpdateMessage(UPDATE_INSTALL_FAILED);
        }
    }

    // Print only recent renderer warnings, for a failed LAN QA launch.
    private void logRendererDiagnostics() {
        File[] logs = getCacheDir().listFiles((dir, name) -> name.endsWith(".log"));
        if (logs == null) return;
        for (File file : logs) {
            if (!file.isFile() || file.length() > 131072L) continue;
            android.util.Log.w("ImperiumRenderer", "=== " + file.getName() + " (" + file.length() + " B) ===");
            try (java.io.BufferedReader reader = new java.io.BufferedReader(new java.io.FileReader(file))) {
                int emitted = 0;
                for (String line; emitted < 48 && (line = reader.readLine()) != null;) {
                    android.util.Log.w("ImperiumRenderer", line);
                    emitted++;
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
        screen.setControlProfile(preferences.controlProfile(), isBusy());
        renderUpdate();
        screen.update(ready(GENERALS), zhReady, zhReady && moviesReady(),
                isBusy(), launching, detailFailed,
                detail == null ? null : strings.tr(detail, detailArgs),
                preferences.launcherLanguage(), preferences.russianGame(), preferences.hasLanguageArchive(),
                gameDownload.active, gameDownload.percent,
                LauncherGameFiles.hasDownloadedCopy(getFilesDir())
                        || LauncherGameFiles.hasPreservedFiles(getFilesDir()),
                preferences.hasValidOFS(), preferences.ofsEnabled());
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
                || data == null || data.getData() == null || isBusy()) return;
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
                if (request == LANGUAGE_ARCHIVE) {
                    preferences.invalidateLanguageArchive();
                    if (!importFailed && page == LauncherScreen.RUSSIAN) preferences.russianGame(true);
                }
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
