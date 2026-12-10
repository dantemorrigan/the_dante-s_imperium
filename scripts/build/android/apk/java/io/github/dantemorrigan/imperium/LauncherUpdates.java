package io.github.dantemorrigan.imperium;

import android.content.Context;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.function.IntConsumer;
import javax.net.ssl.HttpsURLConnection;

final class LauncherUpdates {
    static final ExecutorService WORKER = Executors.newSingleThreadExecutor();
    static final String APK_MIME = "application/vnd.android.package-archive";
    private static final String REPO = "dantemorrigan/the_dante-s_imperium";
    private static final String API = "https://api.github.com/repos/" + REPO + "/releases?per_page=50";
    private static final String STABLE = "Imperium-Zero-Hour-Android-arm64.apk";
    private static final String PREVIEW = "Imperium-Zero-Hour-Android-arm64-Firestorm.apk";
    private static final int MAX_METADATA = 2 * 1024 * 1024;
    private static final long MAX_APK = 512L * 1024 * 1024;
    private static final long MIN_APK = 1024L * 1024;

    private final Context app;
    private final PackageInfo installed;
    private final LauncherRelease current;

    static final class Update {
        final String tag, asset, hash;
        final LauncherRelease version;
        final long size;
        Update(String tag, String asset, String hash, LauncherRelease version, long size) {
            this.tag = tag; this.asset = asset; this.hash = hash; this.version = version; this.size = size;
        }
        String versionName() { return tag.substring(1); } // only explicit v-prefixed tags selected
        URL downloadURL() throws IOException {
            return new URL("https://github.com/" + REPO + "/releases/download/" + tag + "/" + asset);
        }
    }

    LauncherUpdates(Context context) {
        app = context.getApplicationContext();
        try {
            installed = app.getPackageManager().getPackageInfo(app.getPackageName(), PackageManager.GET_SIGNING_CERTIFICATES);
        } catch (PackageManager.NameNotFoundException impossible) {
            throw new IllegalStateException(impossible);
        }
        current = LauncherRelease.parse(installed.versionName);
    }

    String installedVersion() { return installed.versionName; }
    boolean isPreviewBuild() { return current != null && current.prerelease(); }

    Update check(boolean previews) throws Exception {
        if (current == null) throw new IOException("Unknown installed release version");
        HttpsURLConnection http = connect(new URL(API), true);
        try (InputStream input = http.getInputStream()) {
            ByteArrayOutputStream data = new ByteArrayOutputStream();
            byte[] buffer = new byte[16384];
            int n;
            while ((n = input.read(buffer)) != -1) {
                if (data.size() + n > MAX_METADATA) throw new IOException("Release metadata too large");
                data.write(buffer, 0, n);
            }
            return select(new JSONArray(new String(data.toByteArray(), StandardCharsets.UTF_8)), current, previews);
        } finally {
            http.disconnect();
        }
    }

    static Update select(JSONArray releases, LauncherRelease current, boolean previews) {
        Update best = null;
        for (int i = 0; i < releases.length(); ++i) {
            JSONObject release = releases.optJSONObject(i);
            if (release == null || !release.has("draft") || release.optBoolean("draft", true)
                    || !release.has("prerelease")) continue;
            boolean pre = release.optBoolean("prerelease");
            String tag = release.optString("tag_name", "");
            LauncherRelease version = LauncherRelease.parse(tag);
            if (!tag.startsWith("v") || version == null || version.prerelease() != pre || (pre && !previews)
                    || version.compareTo(current) <= 0 || (best != null && version.compareTo(best.version) <= 0)) continue;
            JSONArray assets = release.optJSONArray("assets");
            if (assets == null) continue;
            Update selected = null;
            boolean ambiguous = false;
            for (int j = 0; j < assets.length(); ++j) {
                JSONObject asset = assets.optJSONObject(j);
                if (asset == null || !"uploaded".equals(asset.optString("state"))) continue;
                String name = asset.optString("name", "");
                if (!STABLE.equals(name) && !(pre && PREVIEW.equals(name))) continue;
                long size = asset.optLong("size", -1);
                String digest = asset.optString("digest", "").toLowerCase(Locale.ROOT);
                if (size < MIN_APK || size > MAX_APK || !digest.matches("sha256:[0-9a-f]{64}")) continue;
                if (selected != null) { ambiguous = true; break; }
                selected = new Update(tag, name, digest.substring(7), version, size);
            }
            if (!ambiguous && selected != null) best = selected;
        }
        return best;
    }

    File stage(Update update, IntConsumer progress) throws Exception {
        File dir = new File(app.getCacheDir(), "launcher-updates");
        if (!dir.mkdirs() && !dir.isDirectory()) throw new IOException("No update cache");
        File ready = new File(dir, "verified-" + update.hash + ".apk");
        if (ready.isFile() && ready.length() == update.size && update.hash.equals(sha256(ready))) {
            verifyPackage(ready, update);
            return ready;
        }
        File partial = File.createTempFile("download-", ".partial.apk", dir);
        try {
            HttpsURLConnection http = connect(update.downloadURL(), false);
            try {
                long expected = http.getContentLengthLong();
                if (expected >= 0 && expected != update.size) throw new IOException("Unexpected APK length");
                try (InputStream input = http.getInputStream(); FileOutputStream output = new FileOutputStream(partial)) {
                    byte[] bytes = new byte[65536];
                    MessageDigest digest = digest();
                    long received = 0;
                    int lastProgress = -1;
                    for (int n; (n = input.read(bytes)) != -1;) {
                        received += n;
                        if (received > update.size) throw new IOException("APK larger than release asset");
                        digest.update(bytes, 0, n);
                        output.write(bytes, 0, n);
                        int percent = (int) (received * 100 / update.size);
                        if (percent != lastProgress) { progress.accept(percent); lastProgress = percent; }
                    }
                    if (received != update.size || !update.hash.equals(hex(digest.digest())))
                        throw new IOException("APK SHA-256 or length mismatch");
                    output.getFD().sync();
                }
            } finally {
                http.disconnect();
            }
            verifyPackage(partial, update);
            Files.move(partial.toPath(), ready.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
            File[] old = dir.listFiles((folder, name) -> name.startsWith("verified-") && name.endsWith(".apk"));
            if (old != null) for (File file : old) if (!ready.equals(file)) file.delete();
            return ready;
        } finally {
            if (partial.exists()) partial.delete();
        }
    }

    private void verifyPackage(File apk, Update update) throws IOException {
        PackageInfo candidate = app.getPackageManager().getPackageArchiveInfo(apk.getAbsolutePath(),
                PackageManager.GET_SIGNING_CERTIFICATES);
        if (candidate == null || !app.getPackageName().equals(candidate.packageName)
                || !update.versionName().equals(candidate.versionName)
                || candidate.getLongVersionCode() <= installed.getLongVersionCode()
                || candidate.signingInfo == null || installed.signingInfo == null)
            throw new IOException("APK package or version does not match the release");
        Set<Signature> expected = signerSet(installed.signingInfo.getApkContentsSigners());
        if (expected.isEmpty() || !expected.equals(signerSet(candidate.signingInfo.getApkContentsSigners())))
            throw new IOException("APK signing certificate differs from installed app");
    }

    private static Set<Signature> signerSet(Signature[] signers) {
        Set<Signature> result = new HashSet<>();
        if (signers != null) for (Signature signer : signers) result.add(signer);
        return result;
    }

    private static MessageDigest digest() {
        try {
            return MessageDigest.getInstance("SHA-256");
        } catch (NoSuchAlgorithmException impossible) {
            throw new IllegalStateException(impossible);
        }
    }

    private static String sha256(File apk) throws IOException {
        MessageDigest digest = digest();
        try (InputStream input = Files.newInputStream(apk.toPath())) {
            byte[] bytes = new byte[65536];
            for (int n; (n = input.read(bytes)) != -1;) digest.update(bytes, 0, n);
        }
        return hex(digest.digest());
    }

    private static String hex(byte[] hash) {
        StringBuilder text = new StringBuilder(hash.length * 2);
        for (byte b : hash) {
            text.append(Character.forDigit((b & 0xff) >>> 4, 16));
            text.append(Character.forDigit(b & 0xf, 16));
        }
        return text.toString();
    }

    // Only the intended repo's HTTPS entry points and GitHub's dedicated asset
    // CDNs are allowed. Never follow a redirect across a scheme or arbitrary host.
    private static HttpsURLConnection connect(URL url, boolean api) throws IOException {
        for (int hops = 0; hops < 5; ++hops) {
            String host = url.getHost().toLowerCase(Locale.ROOT);
            boolean valid = api ? "api.github.com".equals(host)
                    : "github.com".equals(host) || "release-assets.githubusercontent.com".equals(host)
                    || "objects.githubusercontent.com".equals(host);
            if (!valid || !"https".equals(url.getProtocol()) || url.getUserInfo() != null
                    || (url.getPort() != -1 && url.getPort() != 443))
                throw new IOException("Untrusted update endpoint");
            if ("github.com".equals(host) && !url.getPath().startsWith("/" + REPO + "/releases/download/"))
                throw new IOException("Unexpected release asset location");
            HttpsURLConnection connection = (HttpsURLConnection) url.openConnection();
            connection.setInstanceFollowRedirects(false);
            connection.setConnectTimeout(12000);
            connection.setReadTimeout(18000);
            connection.setRequestProperty("User-Agent", "Imperium-Android-Launcher");
            connection.setRequestProperty("Accept-Encoding", "identity");
            if (api) {
                connection.setRequestProperty("Accept", "application/vnd.github+json");
                connection.setRequestProperty("X-GitHub-Api-Version", "2022-11-28");
            }
            int code;
            try {
                code = connection.getResponseCode();
            } catch (IOException e) {
                connection.disconnect();
                throw e;
            }
            if (code == HttpURLConnection.HTTP_OK) return connection;
            String location = connection.getHeaderField("Location");
            connection.disconnect();
            if ((code != 301 && code != 302 && code != 303 && code != 307 && code != 308) || location == null)
                throw new IOException("GitHub update HTTP " + code);
            url = new URL(url, location);
        }
        throw new IOException("Too many release redirects");
    }
}
