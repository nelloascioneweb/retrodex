package io.github.nelloascioneweb.retrodex.engine;

import java.io.File;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.List;
import java.util.TreeMap;
import java.util.TreeSet;
import java.util.regex.Pattern;

/**
 * What the files of a game say about its version: the lines, not their
 * meaning, which src/versions.ts decides for every device.
 *
 * The same rules exist in three places and must give the same lines: here, in
 * ios/RetrodexVersionFacts.swift and in desktop/src/version-facts.ts
 * (test/cloud/versions-expected.txt is the shared example).
 *
 * 1. code: the lines of the scripts (the scripts file, then the .rb files of
 *    "Scripts" and "Data/Scripts") that give a text with a digit to something
 *    called "…version…": 60 at most, up to 160 letters each;
 * 2. texts: of the readme and changelog files beside the game (6 at most, up
 *    to 256 KB), the lines with a number such as "1.2" among the first 60:
 *    12 at most for each file, as "file name, tab, line";
 * 3. in a GBA ROM, the numbers that end a text after "v" or "Version ".
 */
public final class VersionFacts {
    private static final Pattern CODE = Pattern.compile(
        "^[A-Za-z0-9_:.@$]*version[A-Za-z0-9_]*[ \\t]*=(?![=~>])[^\"']*[\"'][^\"']*[0-9]", Pattern.CASE_INSENSITIVE);
    private static final Pattern PAPER = Pattern.compile(
        "^version(\\.txt)?$|(read[ _-]?me|leggimi|leeme|change[ _-]?log|patch[ _-]?notes|novit).*\\.(txt|md)$", Pattern.CASE_INSENSITIVE);
    private static final Pattern NUMBER = Pattern.compile("[0-9]\\.[0-9]");
    private static final Pattern LINES = Pattern.compile("\r\n|\r|\n");
    static final int MAX_PAPER = 256 * 1024;
    static final int MAX_PAPERS = 6;
    private static final int MB = 1024 * 1024;

    private VersionFacts() {}

    static boolean isPaper(String name) {
        return PAPER.matcher(name).find();
    }

    public static List<String> code(File game) throws IOException {
        List<String> out = new ArrayList<>();
        File scripts = GameFingerprint.scriptsFile(game);
        List<byte[]> codes = scripts == null ? null : GameFingerprint.codes(Files.readAllBytes(scripts.toPath()));
        if (codes != null) for (byte[] c : codes) codeLines(c, out);
        for (String name : new String[] { "Scripts", "Data/Scripts" }) {
            File folder = GameFingerprint.child(game, name);
            if (folder == null || !folder.isDirectory()) continue;
            TreeMap<String, File> files = new TreeMap<>();
            GameFingerprint.rubyFiles(folder, "", files, 0);
            for (File f : files.values()) {
                if (f.length() <= 4 * MB) codeLines(Files.readAllBytes(f.toPath()), out);
            }
        }
        return out;
    }

    private static void codeLines(byte[] code, List<String> out) {
        for (String line : LINES.split(new String(code, StandardCharsets.UTF_8))) {
            if (out.size() >= 60) return;
            String text = line.trim();
            if (text.length() <= 160 && CODE.matcher(text).find()) out.add(text);
        }
    }

    public static List<String> texts(File game) throws IOException {
        List<String> out = new ArrayList<>();
        TreeMap<String, File> papers = new TreeMap<>();
        File[] files = game.listFiles();
        if (files != null) for (File f : files) {
            if (f.isFile() && isPaper(f.getName()) && f.length() <= MAX_PAPER) papers.put(f.getName(), f);
        }
        int n = 0;
        for (File f : papers.values()) {
            if (n++ >= MAX_PAPERS) break;
            out.addAll(paperLines(f.getName(), Files.readAllBytes(f.toPath())));
        }
        return out;
    }

    /** The lines with a version among the first 60 of a readme or a changelog. */
    static List<String> paperLines(String name, byte[] data) {
        List<String> out = new ArrayList<>();
        String text = new String(data, StandardCharsets.UTF_8);
        if (text.startsWith("\uFEFF")) text = text.substring(1);
        String[] lines = LINES.split(text);
        for (int i = 0; i < Math.min(60, lines.length) && out.size() < 12; i++) {
            String line = lines[i].replace('\t', ' ').trim();
            if (line.length() <= 160 && NUMBER.matcher(line).find()) out.add(name + "\t" + line);
        }
        return out;
    }

    /**
     * Numbers such as "4.1.1" that end a text of a GBA game of this series,
     * after "v" or "Version": "Continue v4.1.1". Its letters are not ASCII:
     * 0xA1 is "0", 0xAD the dot, 0xFF ends a text.
     */
    public static List<String> rom(File rom) throws IOException {
        TreeSet<String> out = new TreeSet<>();
        final int keep = 32;
        byte[] b = new byte[MB + keep];
        try (RandomAccessFile in = new RandomAccessFile(rom, "r")) {
            int have = 0;
            while (true) {
                int n = in.read(b, have, b.length - have);
                if (n <= 0) break;
                have += n;
                for (int i = keep; i < have; i++) if (b[i] == (byte) 0xFF && digit(b[i - 1])) endingAt(b, i, out);
                if (have < b.length) continue;
                System.arraycopy(b, have - keep, b, 0, keep);
                have = keep;
            }
        }
        List<String> list = new ArrayList<>(out);
        return list.subList(0, Math.min(20, list.size()));
    }

    private static boolean digit(byte b) {
        int c = b & 255;
        return c >= 0xA1 && c <= 0xAA;
    }

    private static final int[] ERSION = { 0xD9, 0xE6, 0xE7, 0xDD, 0xE3, 0xE2, 0x00 };

    private static void endingAt(byte[] b, int end, TreeSet<String> out) {
        int at = end, dots = 0, digits = 0;
        StringBuilder text = new StringBuilder();
        while (at > end - 16 && (digit(b[at - 1]) || (b[at - 1] == (byte) 0xAD && digits > 0))) {
            int c = b[--at] & 255;
            if (c == 0xAD) {
                dots++;
                digits = 0;
                text.append('.');
            } else {
                digits++;
                text.append((char) ('0' + c - 0xA1));
            }
            if (digits > 2) return;
        }
        if (digits == 0 || dots < 1 || dots > 3) return;
        // "v" or "V" with a space or a new text before it, or "Version ".
        int before = b[at - 2] & 255;
        boolean v = letterV(b[at - 1]) && (before == 0x00 || before == 0xFF || before == 0xFE);
        boolean word = letterV(b[at - 8]);
        for (int i = 0; word && i < ERSION.length; i++) word = (b[at - 7 + i] & 255) == ERSION[i];
        if (v || word) out.add(text.reverse().toString());
    }

    private static boolean letterV(byte b) {
        return b == (byte) 0xEA || b == (byte) 0xD0;
    }
}
