package io.github.dantemorrigan.imperium;

import android.app.Activity;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.view.WindowInsets;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.Locale;

public final class SetupActivity extends Activity {
    private static final int GENERALS = 101;
    private static final int ZERO_HOUR = 102;
    private static final int ZERO_HOUR_MOVIES = 103;
    private static final String[] DOCUMENT_COLUMNS = {Document.COLUMN_DOCUMENT_ID,
            Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE};
    private static final String COMPLETE = ".import-complete";
    private TextView status;
    private Button selectGenerals, selectZeroHour, selectMovies, play;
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
        selectMovies = button(panel, "Import Zero Hour movies", () -> {
            refresh("Choose the Zero Hour folder containing Data/English/Movies or Data/Movies.");
            choose(ZERO_HOUR_MOVIES);
        });
        play = button(panel, "Play LAN test build", () -> {
            try {
                stageFonts();
                refreshEngineOverlay();
                startActivity(new Intent(this, GameActivity.class));
            } catch (IOException e) {
                refresh("Could not prepare bundled engine files: " + e.getMessage());
            }
        });
        ScrollView scroll = new ScrollView(this);
        scroll.addView(panel);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            scroll.setOnApplyWindowInsetsListener((view, insets) -> {
                Insets safe = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                view.setPadding(safe.left, safe.top, safe.right, safe.bottom);
                return insets;
            });
        }
        setContentView(scroll);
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
        selectMovies.setEnabled(!importing && ready(ZERO_HOUR));
        play.setEnabled(!importing && ready(GENERALS) && ready(ZERO_HOUR));
    }

    private void choose(int request) {
        startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), request);
    }

    @Override public void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if ((request != GENERALS && request != ZERO_HOUR && request != ZERO_HOUR_MOVIES) || result != RESULT_OK
                || data == null || data.getData() == null || importing) return;
        Uri tree = data.getData();
        importing = true;
        refresh(request == ZERO_HOUR_MOVIES ? "Copying Zero Hour movies into app storage…"
                : "Copying the game archives into app storage…");
        new Thread(() -> {
            String resultText;
            try {
                if (request == ZERO_HOUR_MOVIES) {
                    int count = importMovies(tree, dir(ZERO_HOUR));
                    if (count == 0) throw new IOException("No movie files found in Data/<language>/Movies or Data/Movies.");
                    resultText = "Imported " + count + " Zero Hour movie files.";
                } else {
                    importArchives(tree, request);
                    resultText = "Import complete.";
                }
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
        File target = dir(request);
        File tmp = new File(target.getParentFile(), target.getName() + ".staging");
        clearDirectory(tmp);
        if (!tmp.mkdir()) throw new IOException("Could not create the staging folder");
        try {
            String id = DocumentsContract.getTreeDocumentId(tree);
            String needed = request == GENERALS ? "ini.big" : "inizh.big";
            boolean found = false;
            java.util.Set<String> names = new java.util.HashSet<>();
            try (Cursor c = children(tree, id)) {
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
                importMovies(tree, tmp);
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

    private Cursor children(Uri tree, String id) throws IOException {
        Uri list = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id);
        Cursor cursor = getContentResolver().query(list, DOCUMENT_COLUMNS, null, null, null);
        if (cursor == null) throw new IOException("Folder couldn't be read");
        return cursor;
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
        if (in == null) throw new IOException("Could not read " + dest.getName());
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
