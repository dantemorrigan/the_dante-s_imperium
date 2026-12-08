package io.github.dantemorrigan.imperium;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.Locale;

import static io.github.dantemorrigan.imperium.LauncherStrings.Key.*;

/** Standalone host test; compile with LauncherStrings.java and LanguageArchive.java. */
public final class AndroidLauncherLanguageTest {
    private static void integerLe(DataOutputStream out, int value) throws Exception {
        out.writeInt(Integer.reverseBytes(value));
    }

    private static byte[] csf(int labelLength) throws Exception {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        try (DataOutputStream out = new DataOutputStream(bytes)) {
            integerLe(out, 0x43534620);
            integerLe(out, 3);
            integerLe(out, 1);
            integerLe(out, 1);
            integerLe(out, 0);
            integerLe(out, 0);
            integerLe(out, 0x4c424c20);
            integerLe(out, 1);
            integerLe(out, labelLength);
            out.write("Hello".getBytes(StandardCharsets.US_ASCII));
            integerLe(out, 0x53545220);
            integerLe(out, 2);
            out.writeShort(0xffff ^ 'О');
            out.writeShort(0xffff ^ 'К');
        }
        return bytes.toByteArray();
    }

    private static byte[] big(String[] path, byte[][] data) throws Exception {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        int directory = 16, payload = 0;
        for (String p : path) directory += 9 + p.length();
        for (byte[] part : data) payload += part.length;
        try (DataOutputStream out = new DataOutputStream(bytes)) {
            out.writeInt(0x42494746);
            integerLe(out, directory + payload);
            out.writeInt(path.length);
            out.writeInt(directory);
            int next = directory;
            for (int i = 0; i < path.length; ++i) {
                out.writeInt(next);
                out.writeInt(data[i].length);
                out.write(path[i].getBytes(StandardCharsets.US_ASCII));
                out.writeByte(0);
                next += data[i].length;
            }
            for (byte[] part : data) out.write(part);
        }
        return bytes.toByteArray();
    }

    private static void expectReject(Path archive, byte[] input, LauncherStrings.Key expected) throws Exception {
        Files.write(archive, input);
        try {
            LanguageArchive.validate(archive.toFile());
            throw new AssertionError("Unexpected validation success");
        } catch (LanguageArchive.Problem e) {
            assert e.key == expected : e.key + " not " + expected;
        }
    }

    public static void main(String[] args) throws Exception {
        LauncherStrings en = new LauncherStrings(Locale.ENGLISH);
        LauncherStrings ru = new LauncherStrings(Locale.forLanguageTag("ru-RU"));
        assert en.tr(PLAY).startsWith("Play");
        assert ru.tr(PLAY).startsWith("Играть");
        assert ru.tr(IMPORT_MISSING, "INI.big").contains("INI.big");
        for (LauncherStrings.Key key : LauncherStrings.Key.values()) {
            assert !key.en.isEmpty() && !key.ru.isEmpty() : key;
        }

        final byte[] goodCsf = csf(5);
        final String text = "Data\\Russian\\Generals.CSF";
        final byte[] good = big(new String[]{text}, new byte[][]{goodCsf});
        final Path temp = Files.createTempDirectory("imperium-language-test");
        final Path invalid = temp.resolve("rejected.big");
        final File installed = temp.resolve("installed.big").toFile();
        try {
            LanguageArchive.install(new ByteArrayInputStream(good), installed);
            assert Arrays.equals(Files.readAllBytes(installed.toPath()), good);
            expectReject(invalid, Arrays.copyOf(good, good.length - 1), PACK_INVALID);
            expectReject(invalid, big(new String[]{text}, new byte[][]{csf(10_240)}), PACK_NO_TEXT);
            Files.write(invalid, big(new String[]{text, "Data\\INI\\GameData.ini"},
                    new byte[][]{goodCsf, {1, 2}}));
            LanguageArchive.validate(invalid.toFile()); // legacy extras do not count as language assets
            expectReject(invalid, big(new String[]{"Data\\INI\\GameData.ini"},
                    new byte[][]{{1, 2}}), PACK_NO_TEXT);
            expectReject(invalid, big(new String[]{text, "data/english/generals.csf"},
                    new byte[][]{goodCsf, goodCsf}), PACK_DUPLICATE);
            try {
                LanguageArchive.install(new ByteArrayInputStream(new byte[24]), installed);
                throw new AssertionError("Invalid replacement unexpectedly succeeded");
            } catch (LanguageArchive.Problem e) {
                assert e.key == PACK_INVALID;
            }
            assert Arrays.equals(Files.readAllBytes(installed.toPath()), good) : "invalid replacement altered installed pack";

            StringBuilder goodSha = new StringBuilder(64);
            for (byte b : MessageDigest.getInstance("SHA-256").digest(good)) {
                goodSha.append(String.format(Locale.ROOT, "%02x", b & 0xff));
            }
            final int[] lastProgress = {-1};
            LanguageArchive.installVerified(new ByteArrayInputStream(good), good.length, goodSha.toString(),
                    installed, pct -> lastProgress[0] = pct);
            assert lastProgress[0] == 100 : "progress did not reach 100: " + lastProgress[0];
            assert Arrays.equals(Files.readAllBytes(installed.toPath()), good);
            try {
                LanguageArchive.installVerified(new ByteArrayInputStream(good), good.length, "0000", installed, null);
                throw new AssertionError("Mismatched SHA-256 unexpectedly succeeded");
            } catch (LanguageArchive.Problem e) {
                assert e.key == PACK_DOWNLOAD_FAILED;
            }
            assert Arrays.equals(Files.readAllBytes(installed.toPath()), good) : "failed verified download altered installed pack";
        } finally {
            Files.deleteIfExists(invalid);
            Files.deleteIfExists(installed.toPath());
            Files.deleteIfExists(temp);
        }
        System.out.println("Android launcher localization and archive smoke passed.");
    }
}
