package io.github.dantemorrigan.imperium;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;

import java.io.File;
import java.io.FileNotFoundException;

// Non-exported. A read grant is issued to the Android installer only after
// update version, digest and signer checks succeed. Never expose game data.
public final class UpdateApkProvider extends ContentProvider {
    static Uri uri(Context context, File apk) {
        return new Uri.Builder().scheme("content")
                .authority(context.getPackageName() + ".update-apk")
                .appendPath(apk.getName()).build();
    }

    private File resolve(Uri uri) {
        if (uri == null || !"content".equals(uri.getScheme()) || uri.getPathSegments().size() != 1
                || !((getContext().getPackageName() + ".update-apk").equals(uri.getAuthority()))) return null;
        String name = uri.getLastPathSegment();
        if (name == null || !name.matches("verified-[0-9a-f]{64}\\.apk")) return null;
        File apk = new File(new File(getContext().getCacheDir(), "launcher-updates"), name);
        return apk.isFile() ? apk : null;
    }

    @Override public boolean onCreate() { return true; }
    @Override public String getType(Uri uri) { return resolve(uri) != null ? LauncherUpdates.APK_MIME : null; }

    @Override public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        File apk = resolve(uri);
        if (!"r".equals(mode) || apk == null) throw new FileNotFoundException();
        return ParcelFileDescriptor.open(apk, ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override public Cursor query(Uri uri, String[] projection, String selection, String[] values, String sort) {
        File apk = resolve(uri);
        if (apk == null) return null;
        String[] columns = projection != null ? projection : new String[]{OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE};
        MatrixCursor results = new MatrixCursor(columns);
        Object[] row = new Object[columns.length];
        for (int i = 0; i < columns.length; ++i) {
            if (OpenableColumns.DISPLAY_NAME.equals(columns[i])) row[i] = "Imperium-Zero-Hour-Update.apk";
            if (OpenableColumns.SIZE.equals(columns[i])) row[i] = apk.length();
        }
        results.addRow(row);
        return results;
    }

    @Override public Uri insert(Uri uri, ContentValues values) { throw new UnsupportedOperationException(); }
    @Override public int delete(Uri uri, String selection, String[] values) { throw new UnsupportedOperationException(); }
    @Override public int update(Uri uri, ContentValues content, String selection, String[] values) { throw new UnsupportedOperationException(); }
}
