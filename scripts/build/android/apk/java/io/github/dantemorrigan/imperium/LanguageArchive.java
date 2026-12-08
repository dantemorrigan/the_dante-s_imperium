package io.github.dantemorrigan.imperium;

import java.io.EOFException;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.RandomAccessFile;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;
import java.util.regex.Pattern;

import static io.github.dantemorrigan.imperium.LauncherStrings.Key.*;

final class LanguageArchive {
    static final String DEFAULT_PACK_URL =
            "https://github.com/dantemorrigan/the_dante-s_imperium/releases/download/lang-ru-v1/Imperium-Zero-Hour-Russian.big";
    static final long DEFAULT_PACK_SIZE = 430_087_084L;
    static final String DEFAULT_PACK_SHA256 =
            "db758b0be7017ba03c4d96c7fc8028aee163ec5d9525d72e0ca7a27f49b96684";

    private static final long MAX_BYTES = 1024L * 1024 * 1024;
    private static final int MAX_INDEX = 8 * 1024 * 1024;
    private static final int MAX_ENTRIES = 20_000;
    private static final int MAX_CSF = 16 * 1024 * 1024;
    private static final int MAX_CSF_FIELD = 10 * 1024 - 1;
    private static final Pattern ALLOWED_AUDIO = Pattern.compile(
            "data/audio/(sounds|speech)/(english|russian)/[a-z0-9_ -]+\\.wav");
    private static final Pattern ALLOWED_MOVIE = Pattern.compile(
            "data/(english|russian)/movies/[a-z0-9_ -]+\\.bik");

    interface ProgressListener {
        void onPercent(int percent);
    }

    private LanguageArchive() { }

    static final class Problem extends IOException {
        final LauncherStrings.Key key;
        final Object[] args;
        Problem(LauncherStrings.Key key, Object... args) {
            super(key.name());
            this.key = key;
            this.args = args;
        }
    }

    static boolean allowedDownloadHost(URL url) {
        if (url == null || !"https".equalsIgnoreCase(url.getProtocol()) || url.getUserInfo() != null) return false;
        String host = url.getHost().toLowerCase(Locale.ROOT);
        return host.equals("github.com") || host.endsWith(".github.com")
                || host.equals("githubusercontent.com") || host.endsWith(".githubusercontent.com");
    }

    static void downloadDefault(File destination, ProgressListener progress) throws IOException {
        URL current = new URL(DEFAULT_PACK_URL);
        for (int hops = 0; hops <= 5; ++hops) {
            if (!allowedDownloadHost(current)) throw new Problem(PACK_DOWNLOAD_FAILED);
            HttpURLConnection conn = (HttpURLConnection) current.openConnection();
            conn.setInstanceFollowRedirects(false);
            conn.setConnectTimeout(20_000);
            conn.setReadTimeout(60_000);
            try {
                int status = conn.getResponseCode();
                if (status == HttpURLConnection.HTTP_MOVED_PERM || status == HttpURLConnection.HTTP_MOVED_TEMP
                        || status == HttpURLConnection.HTTP_SEE_OTHER || status == 307 || status == 308) {
                    String location = conn.getHeaderField("Location");
                    if (location == null || location.isEmpty()) throw new Problem(PACK_DOWNLOAD_FAILED);
                    current = new URL(current, location);
                    continue;
                }
                if (status != HttpURLConnection.HTTP_OK) throw new Problem(PACK_DOWNLOAD_FAILED);
                try (InputStream in = conn.getInputStream()) {
                    installVerified(in, DEFAULT_PACK_SIZE, DEFAULT_PACK_SHA256, destination, progress);
                }
                return;
            } finally {
                conn.disconnect();
            }
        }
        throw new Problem(PACK_DOWNLOAD_FAILED);
    }

    static void installVerified(InputStream from, long expectedSize, String expectedSha256,
                                File destination, ProgressListener progress) throws IOException {
        if (from == null) throw new Problem(PACK_DOWNLOAD_FAILED);
        MessageDigest digest;
        try {
            digest = MessageDigest.getInstance("SHA-256");
        } catch (NoSuchAlgorithmException e) {
            throw new IOException("SHA-256 unavailable", e);
        }
        Files.createDirectories(destination.getParentFile().toPath());
        File staged = File.createTempFile("language-dl-", ".tmp", destination.getParentFile());
        try {
            long total = 0;
            int lastPercent = -1;
            try (OutputStream out = Files.newOutputStream(staged.toPath())) {
                byte[] buffer = new byte[128 * 1024];
                for (int count; (count = from.read(buffer)) != -1;) {
                    total += count;
                    if (total > expectedSize) throw new Problem(PACK_DOWNLOAD_FAILED);
                    digest.update(buffer, 0, count);
                    out.write(buffer, 0, count);
                    if (progress != null && expectedSize > 0) {
                        int percent = (int) Math.min(100L, (total * 100L) / expectedSize);
                        if (percent != lastPercent) {
                            lastPercent = percent;
                            progress.onPercent(percent);
                        }
                    }
                }
            }
            if (total != expectedSize) throw new Problem(PACK_DOWNLOAD_FAILED);
            StringBuilder hex = new StringBuilder(64);
            for (byte b : digest.digest()) hex.append(String.format(Locale.ROOT, "%02x", b & 0xff));
            if (!hex.toString().equalsIgnoreCase(expectedSha256)) throw new Problem(PACK_DOWNLOAD_FAILED);
            validate(staged);
            Files.move(staged.toPath(), destination.toPath(), StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING);
        } finally {
            Files.deleteIfExists(staged.toPath());
        }
    }

    static void install(InputStream from, File destination) throws IOException {
        if (from == null) throw new Problem(IMPORT_FILE, ".big");
        Files.createDirectories(destination.getParentFile().toPath());
        File staged = File.createTempFile("language-", ".tmp", destination.getParentFile());
        try {
            try (OutputStream out = Files.newOutputStream(staged.toPath())) {
                byte[] buffer = new byte[128 * 1024];
                long total = 0;
                for (int count; (count = from.read(buffer)) != -1;) {
                    total += count;
                    if (total > MAX_BYTES) throw new Problem(PACK_TOO_LARGE);
                    out.write(buffer, 0, count);
                }
            }
            validate(staged);
            Files.move(staged.toPath(), destination.toPath(), StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING);
        } finally {
            Files.deleteIfExists(staged.toPath());
        }
    }

    /** Preflight for feedback; the native loader validates again before mounting. */
    static void validate(File archive) throws IOException {
        try (RandomAccessFile in = new RandomAccessFile(archive, "r")) {
            long length = in.length();
            if (length > MAX_BYTES) throw new Problem(PACK_TOO_LARGE);
            if (length < 16 || in.readInt() != 0x42494746) throw new Problem(PACK_INVALID); // BIGF
            long declared = Integer.toUnsignedLong(Integer.reverseBytes(in.readInt()));
            long count = Integer.toUnsignedLong(in.readInt());
            long indexEnd = Integer.toUnsignedLong(in.readInt());
            if (declared != length || count == 0 || count > MAX_ENTRIES || indexEnd < 16 + count * 9
                    || indexEnd >= length || indexEnd > MAX_INDEX)
                throw new Problem(PACK_INVALID);

            byte[] directory = new byte[(int) indexEnd - 16];
            in.readFully(directory);
            ByteBuffer index = ByteBuffer.wrap(directory);
            Set<String> names = new HashSet<>();
            boolean validText = false;
            for (int i = 0; i < count; ++i) {
                if (index.remaining() < 9) throw new Problem(PACK_INVALID);
                long offset = Integer.toUnsignedLong(index.getInt());
                long size = Integer.toUnsignedLong(index.getInt());
                int nameStart = index.position();
                int nameLength = 0;
                boolean terminated = false;
                while (index.hasRemaining() && nameLength <= 255) {
                    int ch = Byte.toUnsignedInt(index.get());
                    if (ch == 0) { terminated = true; break; }
                    ++nameLength;
                }
                if (!terminated || nameLength == 0) throw new Problem(PACK_INVALID);
                String name = new String(directory, nameStart, nameLength, StandardCharsets.US_ASCII)
                        .replace('\\', '/').toLowerCase(Locale.ROOT);
                final boolean text = name.equals("data/english/generals.csf") || name.equals("data/russian/generals.csf");
                final boolean audio = ALLOWED_AUDIO.matcher(name).matches();
                final boolean movie = ALLOWED_MOVIE.matcher(name).matches();
                if (!(text || audio || movie)) continue; // same restricted presentation overlay as the native loader
                if (offset < indexEnd || size == 0 || offset > length || size > length - offset)
                    throw new Problem(PACK_INVALID);
                String alias = name.replace("/russian/", "/english/");
                if (!names.add(alias)) throw new Problem(PACK_DUPLICATE);
                if (text) {
                    if (size < 24 || size > MAX_CSF) throw new Problem(PACK_NO_TEXT);
                    byte[] content = new byte[(int) size];
                    in.seek(offset);
                    in.readFully(content);
                    if (!validCsf(content)) throw new Problem(PACK_NO_TEXT);
                    validText = true;
                } // Malformed optional WAVs are ignored by the native validator.

            }
            if (!validText) throw new Problem(PACK_NO_TEXT);
        } catch (EOFException e) {
            throw new Problem(PACK_INVALID);
        }
    }

    private static boolean validCsf(byte[] data) {
        ByteBuffer csf = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN);
        if (csf.getInt() != 0x43534620) return false; // bytes: " FSC"
        int version = csf.getInt(), labels = csf.getInt(), expected = csf.getInt(), skip = csf.getInt();
        csf.getInt(); // language ID; community packs can retain the original English identifier
        if (version < 1 || version > 3 || labels <= 0 || labels > 50_000 || expected < 0
                || expected > 100_000 || !advance(csf, skip)) return false;
        int strings = 0;
        for (int label = 0; label < labels; ++label) {
            if (csf.remaining() < 12 || csf.getInt() != 0x4c424c20) return false; // " LBL"
            final int count = csf.getInt(), nameLength = csf.getInt();
            if (count < 0 || count > expected - strings || nameLength < 1
                    || nameLength > MAX_CSF_FIELD || !advance(csf, nameLength)) return false;
            strings += count;
            for (int string = 0; string < count; ++string) {
                if (csf.remaining() < 8) return false;
                final int type = csf.getInt(), characters = csf.getInt();
                if ((type != 0x53545220 && type != 0x53545257) || characters < 0
                        || characters > MAX_CSF_FIELD * 2 + 1 || !advance(csf, characters * 2)) return false;
                if (type == 0x53545257) { // "WRTS" includes a voice resource name
                    if (csf.remaining() < 4) return false;
                    final int waveLength = csf.getInt();
                    if (waveLength < 0 || waveLength > MAX_CSF_FIELD || !advance(csf, waveLength)) return false;
                }
            }
        }
        return strings == expected && !csf.hasRemaining();
    }

    private static boolean advance(ByteBuffer buffer, int bytes) {
        if (bytes < 0 || bytes > buffer.remaining()) return false;
        buffer.position(buffer.position() + bytes);
        return true;
    }
}
