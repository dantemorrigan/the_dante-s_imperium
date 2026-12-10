package io.github.dantemorrigan.imperium;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import org.json.JSONObject;

import io.github.dantemorrigan.imperium.LauncherStrings.Key;

import static io.github.dantemorrigan.imperium.LauncherStrings.Key.*;

/**
 * Foreground service that keeps base-game and Operation Firestorm downloads
 * alive when the launcher is minimized and shows live progress in the
 * Android notification shade.
 */
public final class DownloadService extends Service {
    static final String KIND_GAME = "game";
    static final String KIND_OFS = "ofs";

    private static final String ACTION_START = "io.github.dantemorrigan.imperium.action.START_DOWNLOAD";
    private static final String ACTION_CANCEL = "io.github.dantemorrigan.imperium.action.CANCEL_DOWNLOAD";
    private static final String EXTRA_KIND = "kind";

    private static final String CHANNEL_ID = "imperium_downloads";
    private static final int NOTIF_PROGRESS_ID = 1001;
    private static final int NOTIF_RESULT_ID = 1002;

    private static final String[] GENERALS_ARCHIVES = {"INI.big", "W3D.big", "Textures.big", "Maps.big"};
    private static final String[] ZERO_HOUR_ARCHIVES = {"INIZH.big", "W3DZH.big", "TexturesZH.big", "MapsZH.big"};

    static final class State {
        final boolean running;
        final String kind;
        final Key stage;
        final int percent;
        final Key finishedMessage;
        final boolean finishedFailed;

        State(boolean running, String kind, Key stage, int percent, Key finishedMessage, boolean finishedFailed) {
            this.running = running;
            this.kind = kind;
            this.stage = stage;
            this.percent = percent;
            this.finishedMessage = finishedMessage;
            this.finishedFailed = finishedFailed;
        }
    }

    interface Listener {
        void onDownloadStateChanged(State state);
    }

    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static volatile State current = new State(false, null, null, -1, null, false);
    private static volatile Listener listener;

    private Process activeProcess;
    private volatile boolean cancelled;
    private String activeKind;
    private long lastNotificationMs;
    private int lastNotifiedPercent = -2;
    private Key lastNotifiedStage;

    static State currentState() {
        return current;
    }

    static boolean isRunning() {
        return current.running;
    }

    static void setListener(Listener next) {
        listener = next;
    }

    static void clearFinishedResult() {
        State s = current;
        if (!s.running && s.finishedMessage != null) {
            current = new State(false, null, null, -1, null, false);
        }
    }

    static void startGameDownload(Context context) {
        start(context, KIND_GAME);
    }

    static void startOFSDownload(Context context) {
        start(context, KIND_OFS);
    }

    static void cancel(Context context) {
        Intent intent = new Intent(context, DownloadService.class).setAction(ACTION_CANCEL);
        context.startService(intent);
    }

    private static void start(Context context, String kind) {
        Intent intent = new Intent(context, DownloadService.class)
                .setAction(ACTION_START)
                .putExtra(EXTRA_KIND, kind);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent);
        } else {
            context.startService(intent);
        }
    }

    @Override public IBinder onBind(Intent intent) {
        return null;
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent == null) {
            stopSelf();
            return START_NOT_STICKY;
        }
        String action = intent.getAction();
        if (ACTION_CANCEL.equals(action)) {
            cancelled = true;
            Process proc = activeProcess;
            if (proc != null && proc.isAlive()) {
                proc.destroy();
            }
            if (activeProcess == null) {
                stopForegroundCompat();
                stopSelf();
            }
            return START_NOT_STICKY;
        }
        if (ACTION_START.equals(action)) {
            String kind = intent.getStringExtra(EXTRA_KIND);
            if (!KIND_GAME.equals(kind) && !KIND_OFS.equals(kind)) {
                stopSelf();
                return START_NOT_STICKY;
            }
            if (activeProcess != null && activeProcess.isAlive()) {
                // Already downloading; just re-emit current state to listener.
                publishState(current);
                return START_NOT_STICKY;
            }
            beginDownload(kind);
        }
        return START_NOT_STICKY;
    }

    private void beginDownload(String kind) {
        ensureNotificationChannel();
        LauncherPreferences prefs = new LauncherPreferences(this);
        LauncherStrings strings = new LauncherStrings(prefs.launcherLocale());
        activeKind = kind;
        cancelled = false;
        lastNotificationMs = 0L;
        lastNotifiedPercent = -2;
        lastNotifiedStage = null;

        Notification initial = buildProgressNotification(strings, kind, GAME_CONNECTING, -1);
        startForegroundCompat(initial);

        File executable = new File(getApplicationInfo().nativeLibraryDir, "libimperium_game_download.so");
        boolean isOFS = KIND_OFS.equals(kind);
        File root = isOFS ? prefs.defaultOFSFolder() : LauncherGameFiles.downloadFolder(getFilesDir());
        File status = new File(getCacheDir(), isOFS ? "ofs-download-status.json" : "game-download-status.json");

        ProcessBuilder command = new ProcessBuilder(
                executable.getAbsolutePath(),
                isOFS ? "--download-ofs" : "--download-game");
        command.environment().put(isOFS ? "IMPERIUM_OFS_DATA_DIR" : "IMPERIUM_GAME_DATA_DIR", root.getAbsolutePath());
        command.environment().put("IMPERIUM_STATUS_FILE", status.getAbsolutePath());
        command.redirectOutput(new File("/dev/null"));
        command.redirectError(new File("/dev/null"));

        Process proc;
        try {
            if (Files.isSymbolicLink(root.toPath())) throw new IOException("Download folder is a symbolic link");
            Files.deleteIfExists(status.toPath());
            proc = command.start();
        } catch (IOException e) {
            android.util.Log.w("Imperium", "Could not start downloader for " + kind, e);
            finishDownload(kind, null, null, null, false, strings);
            return;
        }
        activeProcess = proc;
        publishState(new State(true, kind, GAME_CONNECTING, -1, null, false));

        new Thread(() -> monitorProcess(proc, kind, status, root, prefs, strings), "Imperium-" + kind + "-download").start();
    }

    private void monitorProcess(Process process, String kind, File status, File root,
                                LauncherPreferences prefs, LauncherStrings strings) {
        boolean isOFS = KIND_OFS.equals(kind);
        File generals = null;
        File zeroHour = null;
        File modDir = null;
        try {
            while (process.isAlive()) {
                if (status.isFile()) {
                    try {
                        JSONObject update = readDownloadStatus(status);
                        long total = update.optLong("total");
                        int percent = total > 0 && update.has("done")
                                ? (int) Math.min(100, 100 * update.getLong("done") / total) : -1;
                        Key stage;
                        switch (update.optString("stage")) {
                            case "download": stage = isOFS ? OFS_DOWNLOADING : GAME_DOWNLOADING; break;
                            case "verify": stage = GAME_VERIFYING; break;
                            case "extract": stage = isOFS ? OFS_EXTRACTING : GAME_EXTRACTING; break;
                            default: stage = GAME_CONNECTING;
                        }
                        if (!cancelled) {
                            updateProgress(strings, kind, stage, percent);
                        }
                    } catch (Exception ignored) {
                        // Status file may be mid-write; retry next tick.
                    }
                }
                Thread.sleep(250);
            }
            if (process.exitValue() == 0 && !cancelled) {
                JSONObject result = readDownloadStatus(status);
                if (!"done".equals(result.getString("type"))) {
                    throw new IOException("Missing download result");
                }
                if (isOFS) {
                    File candidate = new File(result.getString("mod")).getCanonicalFile();
                    if (candidate.getPath().startsWith(root.getCanonicalFile().getPath())
                            && LauncherGameFiles.missingArchive(candidate, LauncherPreferences.OFS_ARCHIVES) == null) {
                        modDir = candidate;
                    }
                } else {
                    generals = LauncherGameFiles.checkedDownloadEdition(root.getParentFile(),
                            result.getString("generals"), GENERALS_ARCHIVES);
                    zeroHour = LauncherGameFiles.checkedDownloadEdition(root.getParentFile(),
                            result.getString("zeroHour"), ZERO_HOUR_ARCHIVES);
                }
            }
        } catch (Exception e) {
            android.util.Log.w("Imperium", "Background download failed for " + kind, e);
            process.destroy();
        }

        if (!cancelled) {
            if (isOFS && modDir != null) {
                prefs.useDownloadedOFS(modDir);
            } else if (!isOFS && generals != null && zeroHour != null) {
                prefs.useDownloadedGame(generals, zeroHour);
            }
        }
        finishDownload(kind, generals, zeroHour, modDir, cancelled, strings);
    }

    private void updateProgress(LauncherStrings strings, String kind, Key stage, int percent) {
        publishState(new State(true, kind, stage, percent, null, false));
        long now = System.currentTimeMillis();
        if (stage != lastNotifiedStage || percent != lastNotifiedPercent) {
            if (stage != lastNotifiedStage || now - lastNotificationMs >= 500 || percent == 100) {
                lastNotifiedStage = stage;
                lastNotifiedPercent = percent;
                lastNotificationMs = now;
                NotificationManager nm = getSystemService(NotificationManager.class);
                if (nm != null) {
                    nm.notify(NOTIF_PROGRESS_ID, buildProgressNotification(strings, kind, stage, percent));
                }
            }
        }
    }

    private void finishDownload(String kind, File generals, File zeroHour, File modDir,
                                boolean wasCancelled, LauncherStrings strings) {
        boolean isOFS = KIND_OFS.equals(kind);
        boolean ok = isOFS ? (modDir != null) : (generals != null && zeroHour != null);
        Key message;
        boolean failed = false;
        if (wasCancelled) {
            message = isOFS ? OFS_DOWNLOAD_CANCELLED : GAME_DOWNLOAD_CANCELLED;
        } else if (ok) {
            message = isOFS ? OFS_DOWNLOADED : GAME_FILES_READY;
        } else {
            message = isOFS ? OFS_DOWNLOAD_FAILED : GAME_DOWNLOAD_FAILED;
            failed = true;
        }

        activeProcess = null;
        activeKind = null;
        stopForegroundCompat();

        NotificationManager nm = getSystemService(NotificationManager.class);
        if (nm != null) {
            nm.cancel(NOTIF_PROGRESS_ID);
            if (!wasCancelled) {
                nm.notify(NOTIF_RESULT_ID, buildResultNotification(strings, kind, message));
            }
        }

        publishState(new State(false, null, null, -1, message, failed));
        MAIN.post(this::stopSelf);
    }

    private void publishState(State state) {
        current = state;
        MAIN.post(() -> {
            Listener cb = listener;
            if (cb != null) {
                cb.onDownloadStateChanged(state);
            }
        });
    }

    private void ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return;
        NotificationManager nm = getSystemService(NotificationManager.class);
        if (nm == null) return;
        LauncherStrings strings = new LauncherStrings(new LauncherPreferences(this).launcherLocale());
        NotificationChannel channel = new NotificationChannel(
                CHANNEL_ID, strings.tr(NOTIF_CHANNEL_DOWNLOADS), NotificationManager.IMPORTANCE_LOW);
        channel.setShowBadge(false);
        nm.createNotificationChannel(channel);
    }

    private Notification buildProgressNotification(LauncherStrings strings, String kind, Key stage, int percent) {
        String title = KIND_OFS.equals(kind) ? strings.tr(OFS_TITLE) : "Imperium Zero Hour";
        String body = strings.tr(stage);
        if (percent >= 0) {
            body += " " + percent + "%";
        }
        Notification.Builder builder = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                ? new Notification.Builder(this, CHANNEL_ID)
                : new Notification.Builder(this);
        builder.setSmallIcon(android.R.drawable.stat_sys_download)
                .setContentTitle(title)
                .setContentText(body)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setProgress(100, Math.max(0, percent), percent < 0)
                .setContentIntent(openLauncherIntent())
                .addAction(new Notification.Action.Builder(
                        null, strings.tr(CANCEL), cancelDownloadIntent()).build());
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE);
        }
        return builder.build();
    }

    private Notification buildResultNotification(LauncherStrings strings, String kind, Key message) {
        String title = KIND_OFS.equals(kind) ? strings.tr(OFS_TITLE) : "Imperium Zero Hour";
        Notification.Builder builder = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                ? new Notification.Builder(this, CHANNEL_ID)
                : new Notification.Builder(this);
        return builder.setSmallIcon(android.R.drawable.stat_sys_download_done)
                .setContentTitle(title)
                .setContentText(strings.tr(message))
                .setAutoCancel(true)
                .setContentIntent(openLauncherIntent())
                .build();
    }

    private PendingIntent openLauncherIntent() {
        Intent open = new Intent(this, SetupActivity.class)
                .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        return PendingIntent.getActivity(this, 0, open,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    private PendingIntent cancelDownloadIntent() {
        Intent cancel = new Intent(this, DownloadService.class).setAction(ACTION_CANCEL);
        return PendingIntent.getService(this, 1, cancel,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    private void startForegroundCompat(Notification notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_PROGRESS_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC);
        } else {
            startForeground(NOTIF_PROGRESS_ID, notification);
        }
    }

    private void stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE);
        } else {
            stopForeground(true);
        }
    }

    private static JSONObject readDownloadStatus(File status) throws Exception {
        return new JSONObject(new String(Files.readAllBytes(status.toPath()), StandardCharsets.UTF_8));
    }

    @Override public void onDestroy() {
        Process proc = activeProcess;
        if (proc != null && proc.isAlive()) {
            proc.destroy();
        }
        super.onDestroy();
    }
}
