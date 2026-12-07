package io.github.dantemorrigan.imperium;

import android.app.Activity;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.os.Bundle;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.Locale;

public final class SetupActivity extends Activity {
    private static final int GENERALS = 101;
    private static final int ZERO_HOUR = 102;
    private static final String COMPLETE = ".import-complete";
    private TextView status;
    private Button selectGenerals, selectZeroHour, play;
    private boolean importing;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        logRendererDiagnostics();
        LinearLayout panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        int px = (int) (24 * getResources().getDisplayMetrics().density);
        panel.setPadding(px, px, px, px);
        status = new TextView(this);
        panel.addView(status);
        selectGenerals = button(panel, "Import Generals folder", () -> choose(GENERALS));
        selectZeroHour = button(panel, "Import Zero Hour 1.04 folder", () -> choose(ZERO_HOUR));
        play = button(panel, "Play LAN test build", () -> {
            try {
                stageFonts();
                refreshEngineOverlay();
                startActivity(new Intent(this, GameActivity.class));
            } catch (IOException e) {
                refresh("Could not prepare bundled engine files: " + e.getMessage());
            }
        });
        setContentView(panel);
        refresh("Choose your own original game folders. No EA game data are included.");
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

    private Button button(LinearLayout panel, String label, Runnable click) {
        Button b = new Button(this);
        b.setText(label);
        b.setOnClickListener(v -> click.run());
        panel.addView(b);
        return b;
    }

    private File dir(int request) { return new File(getFilesDir(), request == GENERALS ? "Generals" : "GeneralsZH"); }
    private boolean ready(int request) { return new File(dir(request), COMPLETE).isFile(); }

    private void refresh(String detail) {
        if (isDestroyed()) return;
        status.setText(detail + "\n\nGenerals: " + (ready(GENERALS) ? "ready" : "not imported")
                + "\nZero Hour: " + (ready(ZERO_HOUR) ? "ready" : "not imported"));
        selectGenerals.setEnabled(!importing);
        selectZeroHour.setEnabled(!importing);
        play.setEnabled(!importing && ready(GENERALS) && ready(ZERO_HOUR));
    }

    private void choose(int request) {
        startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), request);
    }

    @Override public void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if ((request != GENERALS && request != ZERO_HOUR) || result != RESULT_OK
                || data == null || data.getData() == null || importing) return;
        Uri tree = data.getData();
        importing = true;
        refresh("Copying the game archives into app storage…");
        new Thread(() -> {
            String resultText;
            try {
                importArchives(tree, request);
                resultText = "Import complete.";
            } catch (Exception e) {
                resultText = "Import failed: " + e.getMessage();
            }
            final String resultMessage = resultText;
            runOnUiThread(() -> { importing = false; refresh(resultMessage); });
        }, "Imperium asset import").start();
    }

    private void refreshEngineOverlay() throws IOException {
        // Original game archives survive updates. Only refresh the source-built
        // engine overlay supplied by the currently installed APK.
        File overlay = new File(dir(ZERO_HOUR), "generalsx.big");
        File temp = new File(dir(ZERO_HOUR), "generalsx.update.tmp");
        try (InputStream in = getAssets().open("generalsx.big")) {
            copy(in, temp);
            java.nio.file.Files.move(temp.toPath(), overlay.toPath(),
                    java.nio.file.StandardCopyOption.REPLACE_EXISTING,
                    java.nio.file.StandardCopyOption.ATOMIC_MOVE);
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
        File target = dir(request);
        File tmp = new File(target.getParentFile(), target.getName() + ".staging");
        clearDirectory(tmp);
        if (!tmp.mkdir()) throw new IOException("Could not create the staging folder");
        try {
            String id = DocumentsContract.getTreeDocumentId(tree);
            Uri list = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id);
            String needed = request == GENERALS ? "ini.big" : "inizh.big";
            boolean found = false;
            java.util.Set<String> names = new java.util.HashSet<>();
            try (Cursor c = getContentResolver().query(list, new String[]{Document.COLUMN_DOCUMENT_ID,
                     Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE}, null, null, null)) {
                if (c == null) throw new IOException("Folder couldn't be read");
                while (c.moveToNext()) {
                    String name = c.getString(1);
                    if (name == null || !name.matches("[A-Za-z0-9_ .()!-]+")
                            || Document.MIME_TYPE_DIR.equals(c.getString(2))) continue;
                    String lower = name.toLowerCase(Locale.ROOT);
                    if (!lower.endsWith(".big") || lower.startsWith("generalsx")) continue;
                    if (!names.add(lower)) throw new IOException("Duplicate archive: " + name);
                    Uri file = DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0));
                    try (InputStream in = getContentResolver().openInputStream(file)) {
                        copy(in, new File(tmp, name));
                    }
                    found |= lower.equals(needed);
                }
            }
            if (!found) throw new IOException("Missing " + needed + "; pick the original installation folder");
            if (request == ZERO_HOUR) {
                try (InputStream in = getAssets().open("generalsx.big")) {
                    copy(in, new File(tmp, "generalsx.big"));
                }
            }
            if (!new File(tmp, COMPLETE).createNewFile()) throw new IOException("Could not mark data ready");
            File old = new File(target.getParentFile(), target.getName() + ".previous");
            clearDirectory(old);
            if (target.exists() && !target.renameTo(old)) throw new IOException("Could not move previous import");
            if (!tmp.renameTo(target)) {
                if (old.exists()) old.renameTo(target);
                throw new IOException("Could not finish import");
            }
            clearDirectory(old);
        } finally {
            clearDirectory(tmp);
        }
    }

    private static void copy(InputStream in, File dest) throws IOException {
        if (in == null) throw new IOException("Could not read " + dest.getName());
        try (FileOutputStream out = new FileOutputStream(dest)) {
            byte[] buf = new byte[128 * 1024];
            int n;
            while ((n = in.read(buf)) != -1) out.write(buf, 0, n);
        }
    }

    private static void clearDirectory(File directory) throws IOException {
        if (!directory.exists()) return;
        File[] children = directory.listFiles();
        if (children == null) throw new IOException("Could not list staging files");
        for (File child : children)
            if (!child.isFile() || !child.delete()) throw new IOException("Could not clear staging files");
        if (!directory.delete()) throw new IOException("Could not remove staging folder");
    }
}
