package io.github.dantemorrigan.imperium;

import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.DirectoryNotEmptyException;
import java.nio.file.FileVisitResult;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.SimpleFileVisitor;
import java.nio.file.StandardCopyOption;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.Map;
import java.util.Set;
import java.util.zip.CRC32;
import org.json.JSONException;
import org.json.JSONObject;

/** File ownership for the Android downloader; imported originals and profiles are siblings. */
final class LauncherGameFiles {
    private static final String DOWNLOAD_FOLDER = "DownloadedGame";
    private static final String RETAINED_FOLDER = "PreservedGameFiles";
    private static final String RECEIPT = ".imperium-managed-game.json";
    private static final long RECEIPT_LIMIT = 4L << 20;

    private LauncherGameFiles() {}

    static File downloadFolder(File privateFiles) {
        return new File(privateFiles, DOWNLOAD_FOLDER);
    }

    private static Path trustedDownloadPath(File privateFiles) throws IOException {
        Path path = privateFiles.getCanonicalFile().toPath().resolve(DOWNLOAD_FOLDER);
        // Never follow a replaced root, even if it points to another private directory.
        if (Files.isSymbolicLink(path)) throw new IOException("DownloadedGame is a symbolic link");
        return path;
    }

    static boolean hasDownloadedCopy(File privateFiles) {
        try {
            return Files.isDirectory(trustedDownloadPath(privateFiles), LinkOption.NOFOLLOW_LINKS);
        } catch (IOException failure) {
            return false;
        }
    }

    static File checkedDownloadEdition(File privateFiles, String value, String[] required) throws IOException {
        Path root = trustedDownloadPath(privateFiles);
        if (value.isEmpty()) throw new IOException("Empty game directory");
        Path directory = new File(value).getCanonicalFile().toPath();
        if (!directory.startsWith(root) || missingArchive(directory.toFile(), required) != null)
            throw new IOException("Downloaded game folder is outside its root or incomplete");
        return directory.toFile();
    }

    static String missingArchive(File directory, String[] required) {
        File[] files = directory.listFiles(File::isFile);
        for (String archive : required) {
            int matches = 0;
            if (files != null) {
                for (File file : files) {
                    if (!archive.equalsIgnoreCase(file.getName())) continue;
                    if (file.length() <= 0 || Files.isSymbolicLink(file.toPath())) return archive;
                    matches++;
                }
            }
            if (matches != 1) return archive;
        }
        return null;
    }

    static File preservedFolder(File privateFiles) {
        return new File(privateFiles, RETAINED_FOLDER);
    }

    static boolean hasPreservedFiles(File privateFiles) {
        Path directory = preservedFolder(privateFiles).toPath();
        if (!Files.isDirectory(directory, LinkOption.NOFOLLOW_LINKS)) return false;
        String[] copies = directory.toFile().list();
        return copies != null && copies.length > 0;
    }

    static boolean hasOwnershipReceipt(File privateFiles) {
        try {
            readReceipt(trustedDownloadPath(privateFiles));
            return true;
        } catch (IOException failure) {
            return false;
        }
    }

    private static final class DownloadedFile {
        final long size;
        final long crc32;
        DownloadedFile(long size, long crc32) {
            this.size = size;
            this.crc32 = crc32;
        }
    }

    private static boolean relativePath(String name) {
        if (name.isEmpty() || name.contains("\\") || name.contains(":") || name.indexOf('\0') >= 0)
            return false;
        for (String part : name.split("/", -1)) {
            if (part.isEmpty() || part.equals(".") || part.equals("..")) return false;
        }
        return true;
    }

    private static boolean listsMainArchive(Map<Path, DownloadedFile> files, String directory, String archive) {
        if (!directory.equals(".") && !relativePath(directory)) return false;
        Path root = directory.equals(".") ? Paths.get("") : Paths.get(directory);
        for (Path file : files.keySet()) {
            Path parent = file.getParent();
            if ((parent == null ? root.toString().isEmpty() : root.equals(parent))
                    && archive.equalsIgnoreCase(file.getFileName().toString())) return true;
        }
        return false;
    }

    private static final class DownloadReceipt {
        final Map<Path, DownloadedFile> files;
        final Set<Path> directories;
        DownloadReceipt(Map<Path, DownloadedFile> files, Set<Path> directories) {
            this.files = files;
            this.directories = directories;
        }
    }

    private static DownloadReceipt readReceipt(Path root) throws IOException {
        Path path = root.resolve(RECEIPT);
        if (!Files.isRegularFile(path, LinkOption.NOFOLLOW_LINKS) || Files.size(path) > RECEIPT_LIMIT)
            throw new IOException("Downloaded-game ownership receipt is missing");
        try {
            JSONObject receipt = new JSONObject(new String(Files.readAllBytes(path), StandardCharsets.UTF_8));
            JSONObject entries = receipt.getJSONObject("Files");
            Map<Path, DownloadedFile> files = new HashMap<>();
            Set<Path> directories = new HashSet<>();
            for (Iterator<String> names = entries.keys(); names.hasNext();) {
                String name = names.next();
                JSONObject entry = entries.getJSONObject(name);
                long size = entry.getLong("Size");
                long crc = entry.getLong("CRC32");
                if (!relativePath(name) || name.equals(RECEIPT) || size < 0 || crc < 0 || crc > 0xffffffffL)
                    throw new IOException("Invalid entry in game ownership receipt");
                Path file = Paths.get(name);
                files.put(file, new DownloadedFile(size, crc));
                for (Path parent = file.getParent(); parent != null; parent = parent.getParent())
                    directories.add(parent);
            }
            JSONObject dirEntries = receipt.getJSONObject("Directories");
            for (Iterator<String> names = dirEntries.keys(); names.hasNext();) {
                String name = names.next();
                if (name.equals(".")) continue;
                if (!relativePath(name) || !dirEntries.getBoolean(name))
                    throw new IOException("Invalid directory in game ownership receipt");
                directories.add(Paths.get(name));
            }
            if (!listsMainArchive(files, receipt.getString("Generals"), "INI.big")
                    || !listsMainArchive(files, receipt.getString("ZeroHour"), "INIZH.big"))
                throw new IOException("Game archives missing from ownership receipt");
            return new DownloadReceipt(files, directories);
        } catch (JSONException | IllegalArgumentException invalid) {
            throw new IOException("Invalid game ownership receipt", invalid);
        }
    }

    private static boolean matchesArchive(Path file, BasicFileAttributes attrs, DownloadedFile entry,
            byte[] buffer) throws IOException {
        if (entry == null || !attrs.isRegularFile() || entry.size != attrs.size()) return false;
        CRC32 crc = new CRC32();
        try (InputStream input = Files.newInputStream(file, LinkOption.NOFOLLOW_LINKS)) {
            for (int n; (n = input.read(buffer)) != -1;) crc.update(buffer, 0, n);
        }
        return crc.getValue() == entry.crc32;
    }

    /** Returns the retained copy's location if any entries could not be proven to be downloaded. */
    static File removeDownloadedCopy(File privateFiles) throws IOException {
        Path root = trustedDownloadPath(privateFiles);
        final DownloadReceipt receipt = readReceipt(root);
        Path retained = privateFiles.getCanonicalFile().toPath().resolve(RETAINED_FOLDER);
        if (Files.notExists(retained, LinkOption.NOFOLLOW_LINKS)) Files.createDirectory(retained);
        if (!Files.isDirectory(retained, LinkOption.NOFOLLOW_LINKS))
            throw new IOException("Preserved game-files directory is redirected");
        Path slot = Files.createTempDirectory(retained, "copy-");
        Path moving = slot.resolve(DOWNLOAD_FOLDER);
        try {
            // Reserve a new install root without deleting any unrecognised data.
            Files.move(root, moving, StandardCopyOption.ATOMIC_MOVE);
        } catch (IOException failure) {
            Files.deleteIfExists(slot);
            throw failure;
        }
        // Never follow symlinks. Verify original ZIP CRC before deleting any file;
        // new/modified files (including manually imported movies) remain in the
        // private preserved copy. Saving it elsewhere prevents a reinstall clobbering them.
        final byte[] buffer = new byte[128 * 1024];
        Files.walkFileTree(moving, new SimpleFileVisitor<Path>() {
            @Override public FileVisitResult visitFile(Path file, BasicFileAttributes attrs) throws IOException {
                if (matchesArchive(file, attrs, receipt.files.get(moving.relativize(file)), buffer))
                    Files.delete(file);
                return FileVisitResult.CONTINUE;
            }

            @Override public FileVisitResult postVisitDirectory(Path directory, IOException failure) throws IOException {
                if (failure != null) throw failure;
                // Keep the receipt on errors and remove it only once the whole walk succeeded.
                if (receipt.directories.contains(moving.relativize(directory))) deleteIfEmpty(directory);
                return FileVisitResult.CONTINUE;
            }
        });
        Files.delete(moving.resolve(RECEIPT));
        deleteIfEmpty(moving);
        deleteIfEmpty(slot);
        if (Files.exists(moving, LinkOption.NOFOLLOW_LINKS)) return moving.toFile();
        deleteIfEmpty(retained);
        return null;
    }

    private static void deleteIfEmpty(Path directory) throws IOException {
        try {
            Files.delete(directory);
        } catch (DirectoryNotEmptyException keep) { }
    }
}
