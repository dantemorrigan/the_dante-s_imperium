package io.github.dantemorrigan.imperium;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Comparator;
import java.util.stream.Stream;
import java.util.zip.CRC32;
import org.json.JSONObject;

/** Standalone host test; compile with LauncherGameFiles.java. */
public final class AndroidLauncherGameFilesTest {
    private static final String[] GENERALS = {"INI.big", "W3D.big", "Textures.big", "Maps.big"};
    private static final String[] ZERO_HOUR = {"INIZH.big", "W3DZH.big", "TexturesZH.big", "MapsZH.big"};

    public static void main(String[] args) throws Exception {
        Path area = Files.createTempDirectory("imperium-game-files-");
        try {
            Path app = Files.createDirectories(area.resolve("files"));
            Path original = Files.createDirectories(area.resolve("original"));
            Path imported = Files.createDirectories(app.resolve("Generals"));
            Path profile = Files.createDirectories(app.resolve("profile"));
            Path language = Files.createDirectories(app.resolve("language"));
            Path root = LauncherGameFiles.downloadFolder(app.toFile()).toPath();
            check(!LauncherGameFiles.hasDownloadedCopy(app.toFile()), "empty app has no removable copy");
            Path downloadBase = Files.createDirectories(root.resolve("Generals"));
            Path downloadExpansion = Files.createDirectories(root.resolve("GeneralsZH"));
            check(LauncherGameFiles.hasDownloadedCopy(app.toFile()), "partial download is separately removable");
            check("INI.big".equals(LauncherGameFiles.missingArchive(downloadBase.toFile(), GENERALS)),
                    "missing game archives must not mean ready");
            Files.createFile(downloadBase.resolve("INI.big"));
            check("INI.big".equals(LauncherGameFiles.missingArchive(downloadBase.toFile(), GENERALS)),
                    "zero-byte archive must not mean ready");
            populate(original, GENERALS);
            populate(imported, GENERALS);
            populate(downloadBase, GENERALS);
            populate(downloadExpansion, ZERO_HOUR);
            check(LauncherGameFiles.checkedDownloadEdition(app.toFile(), downloadBase.toString(), GENERALS)
                    .toPath().equals(downloadBase), "expected owned folder");
            check(LauncherGameFiles.checkedDownloadEdition(app.toFile(), downloadExpansion.toString(), ZERO_HOUR)
                    .toPath().equals(downloadExpansion), "expected owned expansion");
            expectIOException(() -> LauncherGameFiles.checkedDownloadEdition(app.toFile(), original.toString(), GENERALS));
            Path linkedOriginal = Files.createSymbolicLink(root.resolve("external"), original);
            expectIOException(() -> LauncherGameFiles.checkedDownloadEdition(app.toFile(), linkedOriginal.toString(), GENERALS));
            Files.write(profile.resolve("saved-game"), new byte[]{1});
            Files.write(language.resolve("zh-ru.big"), new byte[]{1});

            check(!LauncherGameFiles.hasOwnershipReceipt(app.toFile()), "legacy folder is not automatically removable");
            expectIOException(() -> LauncherGameFiles.removeDownloadedCopy(app.toFile()));
            check(Files.isRegularFile(downloadBase.resolve("INI.big")), "legacy deletion must not touch files");

            putReceipt(root, downloadBase, downloadExpansion);
            Path receipt = root.resolve(".imperium-managed-game.json");
            String valid = new String(Files.readAllBytes(receipt), StandardCharsets.UTF_8);
            JSONObject bad = new JSONObject(valid);
            bad.getJSONObject("Files").put("../Generals/INI.big",
                    new JSONObject().put("Size", 1).put("CRC32", 1));
            Files.write(receipt, bad.toString().getBytes(StandardCharsets.UTF_8));
            expectIOException(() -> LauncherGameFiles.removeDownloadedCopy(app.toFile()));
            check(Files.isRegularFile(imported.resolve("INI.big")), "traversal receipt cannot remove a sibling");
            Files.write(receipt, valid.getBytes(StandardCharsets.UTF_8));
            check(LauncherGameFiles.hasOwnershipReceipt(app.toFile()), "valid receipt exposes removal");

            // Same-size replacement exercises CRC, not merely size-based ownership.
            Files.write(downloadExpansion.resolve("INIZH.big"), new byte[]{2});
            Path movie = Files.createDirectories(downloadExpansion.resolve("Data/Movies")).resolve("manual.bik");
            Files.write(movie, new byte[]{9});
            Files.createDirectory(root.resolve("empty-custom-folder"));
            Path retained = LauncherGameFiles.removeDownloadedCopy(app.toFile()).toPath();
            check(Files.notExists(root), "active download directory should be gone");
            check(Files.notExists(retained.resolve("Generals/INI.big")), "archive-matching entry should be deleted");
            check(Files.readAllBytes(retained.resolve("GeneralsZH/INIZH.big"))[0] == 2,
                    "same-size modified file must survive");
            check(Files.readAllBytes(retained.resolve("GeneralsZH/Data/Movies/manual.bik"))[0] == 9,
                    "manual import inside downloaded copy must survive");
            check(Files.isDirectory(retained.resolve("empty-custom-folder")), "empty unknown folders must survive");
            check(Files.isSymbolicLink(retained.resolve("external")), "unknown symlink is preserved without following it");
            check(Files.isRegularFile(original.resolve("INI.big")), "external symlink target must survive");
            check(Files.isRegularFile(imported.resolve("INI.big")), "app-private manual import must survive");
            check(Files.isRegularFile(profile.resolve("saved-game")), "profile must survive");
            check(Files.isRegularFile(language.resolve("zh-ru.big")), "translation must survive");

            Path plainBase = Files.createDirectories(root.resolve("Generals"));
            Path plainExpansion = Files.createDirectories(root.resolve("GeneralsZH"));
            populate(plainBase, GENERALS);
            populate(plainExpansion, ZERO_HOUR);
            putReceipt(root, plainBase, plainExpansion);
            check(LauncherGameFiles.removeDownloadedCopy(app.toFile()) == null, "unmodified owned copy is fully removed");
            check(Files.notExists(root), "clean managed copy should not remain");

            Files.createSymbolicLink(root, imported);
            check(!LauncherGameFiles.hasDownloadedCopy(app.toFile()), "symlink root is not an owned download");
            expectIOException(() -> LauncherGameFiles.removeDownloadedCopy(app.toFile()));
            check(Files.isRegularFile(imported.resolve("INI.big")), "refused root must remain untouched");
        } finally {
            try (Stream<Path> paths = Files.walk(area)) {
                for (Path path : (Iterable<Path>) paths.sorted(Comparator.reverseOrder())::iterator) {
                    Files.deleteIfExists(path);
                }
            }
        }
        System.out.println("Android launcher game-file ownership smoke passed");
    }

    private static void putReceipt(Path root, Path base, Path expansion) throws Exception {
        JSONObject files = new JSONObject();
        for (Path edition : new Path[]{base, expansion}) {
            try (Stream<Path> entries = Files.list(edition)) {
                for (Path file : (Iterable<Path>) entries::iterator) {
                    if (!Files.isRegularFile(file)) continue;
                    byte[] content = Files.readAllBytes(file);
                    CRC32 crc = new CRC32();
                    crc.update(content);
                    files.put(root.relativize(file).toString(),
                            new JSONObject().put("Size", content.length).put("CRC32", crc.getValue()));
                }
            }
        }
        JSONObject receipt = new JSONObject().put("Generals", "Generals").put("ZeroHour", "GeneralsZH")
                .put("Files", files).put("Directories", new JSONObject().put(".", true));
        Files.write(root.resolve(".imperium-managed-game.json"), receipt.toString().getBytes(StandardCharsets.UTF_8));
    }

    private static void populate(Path directory, String[] names) throws IOException {
        for (String name : names) Files.write(directory.resolve(name), new byte[]{1});
    }

    private static void check(boolean condition, String reason) {
        if (!condition) throw new AssertionError(reason);
    }

    private interface CheckedAction { void run() throws IOException; }

    private static void expectIOException(CheckedAction action) throws IOException {
        try {
            action.run();
            throw new AssertionError("Expected IOException");
        } catch (IOException expected) { }
    }
}
