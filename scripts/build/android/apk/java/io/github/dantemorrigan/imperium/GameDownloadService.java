package io.github.dantemorrigan.imperium;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.graphics.drawable.Icon;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;
import android.util.Log;
import org.json.JSONObject;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;

import io.github.dantemorrigan.imperium.LauncherStrings.Key;
import static io.github.dantemorrigan.imperium.LauncherStrings.Key.*;

/** Owns the system-visible download independently of the launcher Activity. */
public final class GameDownloadService extends Service {
    private static final String START = "io.github.dantemorrigan.imperium.DOWNLOAD_GAME";
    private static final String STOP = "io.github.dantemorrigan.imperium.CANCEL_GAME_DOWNLOAD";
    private static final String EXTRA_FIRESTORM = "firestorm";
    private static final String CHANNEL = "game-download";
    private static final int NOTICE = 1938;

    static final class State {
        static final State IDLE = new State(false, null, false, -1);
        final boolean active;
        final Key detail;
        final boolean failed;
        final int percent;
        State(boolean active, Key detail, boolean failed, int percent) {
            this.active = active;
            this.detail = detail;
            this.failed = failed;
            this.percent = percent;
        }
    }

    interface Observer { void changed(State state); }
    // Activity and service share one process and only access these fields on the main thread.
    private static final ArrayList<Observer> observers = new ArrayList<>();
    private static State state = State.IDLE;

    static void observe(Observer observer) {
        observers.add(observer);
        observer.changed(state);
    }

    static void removeObserver(Observer observer) {
        observers.remove(observer);
    }

    private static void publish(State next) {
        if (state.active == next.active && state.detail == next.detail &&
                state.percent == next.percent && state.failed == next.failed) return;
        state = next;
        for (Observer observer : new ArrayList<>(observers)) observer.changed(next);
    }

    static void begin(Context context, boolean firestorm) {
        if (state.active) return;
        try {
            context.startForegroundService(new Intent(context, GameDownloadService.class).setAction(START)
                    .putExtra(EXTRA_FIRESTORM, firestorm));
            publish(new State(true, GAME_CONNECTING, false, -1));
        } catch (RuntimeException e) {
            Log.w("Imperium", "Could not start background download", e);
            publish(new State(false, firestorm ? OFS_DOWNLOAD_FAILED : GAME_DOWNLOAD_FAILED, true, -1));
        }
    }

    static void cancel(Context context) {
        if (!state.active || state.detail == GAME_DOWNLOAD_STOPPING) return;
        try {
            context.startService(new Intent(context, GameDownloadService.class).setAction(STOP));
        } catch (RuntimeException e) {
            Log.w("Imperium", "Could not request download cancellation", e);
        }
    }

    private final Handler main = new Handler(Looper.getMainLooper());
    private Thread worker;
    private PowerManager.WakeLock wakeLock;
    private volatile Process process;
    private volatile boolean cancelled;
    private boolean timedOut;
    private boolean firestorm;
    private boolean stopped;
    private int latestStartId;
    private long lastNotificationAt;
    private Key lastNotificationStage;

    @Override public IBinder onBind(Intent intent) {
        return null;
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        latestStartId = startId;
        String action = intent == null ? null : intent.getAction();
        if (STOP.equals(action)) {
            if (worker == null) stopSelfResult(latestStartId);
            else stopDownload();
            return START_NOT_STICKY;
        }
        if (!START.equals(action)) {
            if (worker == null) stopSelfResult(latestStartId);
            return START_NOT_STICKY;
        }
        if (worker != null) return START_NOT_STICKY;

        firestorm = intent.getBooleanExtra(EXTRA_FIRESTORM, false);
        stopped = false;
        cancelled = false;
        timedOut = false;
        lastNotificationAt = 0;
        lastNotificationStage = null;
        NotificationManager notifications = getSystemService(NotificationManager.class);
        LauncherStrings strings = new LauncherStrings(new LauncherPreferences(this).launcherLocale());
        try {
            notifications.createNotificationChannel(new NotificationChannel(CHANNEL,
                    strings.tr(GAME_DOWNLOAD_CHANNEL), NotificationManager.IMPORTANCE_LOW));
            startForeground(NOTICE, notification(GAME_CONNECTING, -1),
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC);
            PowerManager power = getSystemService(PowerManager.class);
            wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Imperium:GameDownload");
            wakeLock.acquire(6 * 60 * 60 * 1000L);
        } catch (RuntimeException e) {
            Log.w("Imperium", "Could not promote background download", e);
            finish(null, null, null);
            return START_NOT_STICKY;
        }
        publish(new State(true, GAME_CONNECTING, false, -1));
        worker = new Thread(() -> runDownload(firestorm), "Imperium background download");
        worker.start();
        // Force-stop, Android's active-app Stop, or a process kill requires a new
        // user start. The bundled downloader resumes the retained partial file.
        return START_NOT_STICKY;
    }

    private Notification notification(Key detail, int percent) {
        LauncherStrings strings = new LauncherStrings(new LauncherPreferences(this).launcherLocale());
        int pendingFlags = PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT;
        Intent launch = new Intent(this, SetupActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent open = PendingIntent.getActivity(this, 0, launch, pendingFlags);
        PendingIntent cancel = PendingIntent.getService(this, 1,
                new Intent(this, GameDownloadService.class).setAction(STOP), pendingFlags);
        Notification.Builder builder = new Notification.Builder(this, CHANNEL)
                .setSmallIcon(android.R.drawable.stat_sys_download)
                .setContentTitle("Imperium Zero Hour")
                .setContentText(strings.tr(detail))
                .setContentIntent(open)
                .setOnlyAlertOnce(true)
                .setOngoing(true)
                .setProgress(100, Math.max(0, percent), percent < 0);
        if (detail != GAME_DOWNLOAD_STOPPING) {
            builder.addAction(new Notification.Action.Builder(
                    Icon.createWithResource(this, android.R.drawable.ic_menu_close_clear_cancel),
                    strings.tr(CANCEL), cancel).build());
        }
        return builder.build();
    }

    private void runDownload(boolean isOFS) {
        LauncherPreferences preferences = new LauncherPreferences(this);
        File root = isOFS ? preferences.defaultOFSFolder() : LauncherGameFiles.downloadFolder(getFilesDir());
        File status = new File(getCacheDir(), isOFS ? "ofs-download-status.json" : "game-download-status.json");
        File exe = new File(getApplicationInfo().nativeLibraryDir, "libimperium_game_download.so");
        File generals = null;
        File zeroHour = null;
        File mod = null;
        Process child = null;
        try {
            if (Files.isSymbolicLink(root.toPath())) throw new IOException("Download folder is a symbolic link");
            Files.deleteIfExists(status.toPath());
            ProcessBuilder command = new ProcessBuilder(exe.getAbsolutePath(), isOFS ? "--download-ofs" : "--download-game");
            command.environment().put(isOFS ? "IMPERIUM_OFS_DATA_DIR" : "IMPERIUM_GAME_DATA_DIR", root.getAbsolutePath());
            command.environment().put("IMPERIUM_DOWNLOAD_SOURCE", preferences.downloadSource());
            command.environment().put("IMPERIUM_STATUS_FILE", status.getAbsolutePath());
            command.redirectOutput(new File("/dev/null"));
            command.redirectError(new File("/dev/null"));
            if (!cancelled) {
                child = command.start();
                process = child;
                if (cancelled) child.destroyForcibly();
                while (child.isAlive() && !cancelled) {
                    if (status.isFile()) {
                        JSONObject update = read(status);
                        long total = update.optLong("total");
                        int percent = total > 0 && update.has("done")
                                ? (int) Math.max(0, Math.min(100, 100 * update.getLong("done") / total)) : -1;
                        Key stage;
                        switch (update.optString("stage")) {
                            case "download": stage = isOFS ? OFS_DOWNLOADING : GAME_DOWNLOADING; break;
                            case "verify": stage = GAME_VERIFYING; break;
                            case "mirror": stage = DOWNLOAD_MIRROR; break;
                            case "extract": stage = isOFS ? OFS_EXTRACTING : GAME_EXTRACTING; break;
                            default: stage = GAME_CONNECTING;
                        }
                        main.post(() -> update(stage, percent));
                    }
                    Thread.sleep(250);
                }
                if (!cancelled && child.waitFor() == 0) {
                    JSONObject result = read(status);
                    if (!"done".equals(result.getString("type"))) throw new IOException("Missing download result");
                    if (isOFS) {
                        File candidate = new File(result.getString("mod")).getCanonicalFile();
                        if (!candidate.toPath().startsWith(root.getCanonicalFile().toPath())
                                || LauncherGameFiles.missingArchive(candidate, LauncherPreferences.OFS_ARCHIVES) != null) {
                            throw new IOException("Invalid Firestorm data folder");
                        }
                        mod = candidate;
                    } else {
                        generals = LauncherGameFiles.checkedDownloadEdition(root.getParentFile(),
                                result.getString("generals"), SetupActivity.GENERALS_ARCHIVES);
                        zeroHour = LauncherGameFiles.checkedDownloadEdition(root.getParentFile(),
                                result.getString("zeroHour"), SetupActivity.ZERO_HOUR_ARCHIVES);
                    }
                }
            }
        } catch (Exception e) {
            if (!cancelled) Log.w("Imperium", "Background game download failed", e);
        } finally {
            if (child != null && child.isAlive()) {
                child.destroyForcibly();
                try {
                    child.waitFor();
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                }
            }
            process = null;
        }
        final File base = generals, expansion = zeroHour, installedMod = mod;
        main.post(() -> finish(base, expansion, installedMod));
    }

    private static JSONObject read(File file) throws Exception {
        return new JSONObject(new String(Files.readAllBytes(file.toPath()), StandardCharsets.UTF_8));
    }

    private void update(Key stage, int percent) {
        if (cancelled || stopped) return;
        publish(new State(true, stage, false, percent));
        long now = SystemClock.elapsedRealtime();
        if (stage != lastNotificationStage || now - lastNotificationAt >= 1000) {
            lastNotificationStage = stage;
            lastNotificationAt = now;
            getSystemService(NotificationManager.class).notify(NOTICE, notification(stage, percent));
        }
    }

    private void stopDownload() {
        cancelled = true;
        Process child = process;
        if (child != null) child.destroy();
        if (!timedOut && !stopped) {
            publish(new State(true, GAME_DOWNLOAD_STOPPING, false, -1));
            getSystemService(NotificationManager.class).notify(NOTICE, notification(GAME_DOWNLOAD_STOPPING, -1));
        }
    }

    private void finish(File generals, File zeroHour, File mod) {
        if (stopped) return;
        stopped = true;
        if (!cancelled && firestorm && mod != null) {
            new LauncherPreferences(this).useDownloadedOFS(mod);
            publish(new State(false, OFS_DOWNLOADED, false, -1));
        } else if (!cancelled && !firestorm && generals != null && zeroHour != null) {
            new LauncherPreferences(this).useDownloadedGame(generals, zeroHour);
            publish(State.IDLE);
        } else {
            boolean failed = !cancelled || timedOut;
            Key detail = firestorm ? (failed ? OFS_DOWNLOAD_FAILED : OFS_DOWNLOAD_CANCELLED)
                    : (failed ? GAME_DOWNLOAD_FAILED : GAME_DOWNLOAD_CANCELLED);
            publish(new State(false, detail, failed, -1));
        }
        worker = null;
        releaseWakeLock();
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelfResult(latestStartId);
    }

    @Override public void onTimeout(int startId, int fgsType) {
        timedOut = true;
        stopDownload();
        finish(null, null, null);
    }

    @Override public void onDestroy() {
        if (!stopped) {
            stopped = true;
            stopDownload();
            publish(new State(false, firestorm ? OFS_DOWNLOAD_FAILED : GAME_DOWNLOAD_FAILED, true, -1));
        }
        releaseWakeLock();
        super.onDestroy();
    }

    private void releaseWakeLock() {
        if (wakeLock != null && wakeLock.isHeld()) wakeLock.release();
        wakeLock = null;
    }
}
