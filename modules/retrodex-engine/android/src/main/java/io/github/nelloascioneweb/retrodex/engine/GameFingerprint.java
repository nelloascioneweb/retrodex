package io.github.nelloascioneweb.retrodex.engine;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.TreeMap;
import java.util.zip.Inflater;

/**
 * Tells two versions of an RPG Maker game apart from the game's own code, so
 * that a save made with one version is never opened by mistake with another.
 *
 * The same rules exist in three places and must give the same text everywhere:
 * here, in ios/RetrodexCloudSaves.swift and in desktop/src/fingerprint.ts
 * (test/fingerprint holds the shared example).
 *
 * SHA-256 (first 32 hex digits) of:
 * 1. the scripts file named in Game.ini: for each script, the length of its
 *    code (4 bytes, big endian) and the code itself, uncompressed. Patches
 *    applied on a phone and on a PC compress differently but unpack the same.
 *    A file that is not a normal scripts file counts as it is;
 * 2. without a scripts file, the encrypted archive: size (8 bytes, big
 *    endian), first and last MB;
 * 3. every .rb file in the folder "Scripts", sorted by lower-case path: path, then content.
 */
public final class GameFingerprint {
    private static final int MB = 1024 * 1024;
    private static final long MAX_CODE = 128L * MB;

    private GameFingerprint() {}

    public static String of(File game) throws IOException {
        MessageDigest sha = sha256();
        File scripts = scriptsFile(game);
        if (scripts != null) {
            byte[] raw = Files.readAllBytes(scripts.toPath());
            List<byte[]> codes = codes(raw);
            if (codes == null) {
                sha.update(raw);
            } else {
                for (byte[] code : codes) {
                    int n = code.length;
                    sha.update(new byte[] { (byte) (n >>> 24), (byte) (n >>> 16), (byte) (n >>> 8), (byte) n });
                    sha.update(code);
                }
            }
        } else {
            for (String name : new String[] { "Game.rgssad", "Game.rgss2a", "Game.rgss3a" }) {
                File archive = child(game, name);
                if (archive != null && archive.isFile()) {
                    ends(archive, sha);
                    break;
                }
            }
        }
        File folder = child(game, "Scripts");
        if (folder != null && folder.isDirectory()) {
            TreeMap<String, File> files = new TreeMap<>();
            rubyFiles(folder, "", files, 0);
            for (java.util.Map.Entry<String, File> e : files.entrySet()) {
                sha.update(e.getKey().getBytes(StandardCharsets.UTF_8));
                sha.update(Files.readAllBytes(e.getValue().toPath()));
            }
        }
        return hex(sha.digest()).substring(0, 32);
    }

    /** Whatever changes when the code changes: lets the caller keep the result. */
    public static String stamp(File game) {
        File f = scriptsFile(game);
        File folder = child(game, "Scripts");
        return (f == null ? "-" : f.length() + ":" + f.lastModified())
            + "|" + (folder == null ? "-" : folder.lastModified())
            + "|" + new File(game, "retrodex.json").lastModified();
    }

    static MessageDigest sha256() {
        try {
            return MessageDigest.getInstance("SHA-256");
        } catch (java.security.NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }

    static String hex(byte[] bytes) {
        StringBuilder s = new StringBuilder(bytes.length * 2);
        for (byte b : bytes) s.append(Character.forDigit((b >> 4) & 15, 16)).append(Character.forDigit(b & 15, 16));
        return s.toString();
    }

    /** A file or folder of [dir] whatever its letter case; [path] may have subfolders. */
    static File child(File dir, String path) {
        File exact = new File(dir, path);
        if (exact.exists()) return exact;
        File at = dir;
        for (String part : path.split("/")) {
            if (part.isEmpty()) continue;
            String[] names = at.list();
            if (names == null) return null;
            String hit = null;
            for (String n : names) if (n.equalsIgnoreCase(part)) hit = n;
            if (hit == null) return null;
            at = new File(at, hit);
        }
        return at;
    }

    private static File scriptsFile(File game) {
        List<String> tries = new ArrayList<>();
        File ini = child(game, "Game.ini");
        if (ini != null) {
            try {
                String text = new String(Files.readAllBytes(ini.toPath()), StandardCharsets.ISO_8859_1);
                for (String line : text.split("[\r\n]+")) {
                    int eq = line.indexOf('=');
                    if (eq > 0 && line.substring(0, eq).trim().equalsIgnoreCase("scripts"))
                        tries.add(line.substring(eq + 1).trim().replace('\\', '/'));
                }
            } catch (IOException e) {
                // The usual names below.
            }
        }
        tries.add("Data/Scripts.rxdata");
        tries.add("Data/Scripts.rvdata");
        tries.add("Data/Scripts.rvdata2");
        for (String t : tries) {
            if (t.isEmpty() || t.contains("..") || t.startsWith("/") || t.contains(":")) continue;
            File f = child(game, t);
            if (f != null && f.isFile()) return f;
        }
        return null;
    }

    private static void rubyFiles(File dir, String prefix, TreeMap<String, File> out, int depth) {
        File[] files = dir.listFiles();
        if (files == null || depth > 6) return;
        for (File f : files) {
            String name = prefix + f.getName().toLowerCase(Locale.ROOT);
            if (f.isDirectory()) rubyFiles(f, name + "/", out, depth + 1);
            else if (name.endsWith(".rb")) out.put(name, f);
        }
    }

    private static void ends(File file, MessageDigest sha) throws IOException {
        try (RandomAccessFile in = new RandomAccessFile(file, "r")) {
            long size = in.length();
            byte[] head = new byte[8];
            for (int i = 0; i < 8; i++) head[i] = (byte) (size >>> (56 - 8 * i));
            sha.update(head);
            byte[] part = new byte[(int) Math.min(size, MB)];
            in.readFully(part);
            sha.update(part);
            if (size > MB) {
                in.seek(size - MB);
                in.readFully(part);
                sha.update(part);
            }
        }
    }

    // ---------- the scripts file: a Ruby Marshal array of [number, name, zlib text] ----------

    /** The code of each script, or null when the file is something else. */
    static List<byte[]> codes(byte[] raw) {
        try {
            Marshal m = new Marshal(raw);
            if (m.next() != 4 || m.next() != 8 || m.next() != '[') return null;
            int count = m.integer();
            if (count < 0) return null;
            List<byte[]> out = new ArrayList<>();
            long total = 0;
            for (int i = 0; i < count; i++) {
                if (m.next() != '[' || m.integer() != 3) return null;
                m.skipSmall();
                m.skipSmall();
                byte[] code = inflate(m.string());
                if (code == null || (total += code.length) > MAX_CODE) return null;
                out.add(code);
            }
            return m.at == raw.length ? out : null;
        } catch (RuntimeException e) {
            return null;
        }
    }

    private static byte[] inflate(byte[] packed) {
        Inflater z = new Inflater();
        try {
            z.setInput(packed);
            ByteArrayOutputStream out = new ByteArrayOutputStream(packed.length * 4);
            byte[] buf = new byte[32 * 1024];
            while (!z.finished()) {
                int n = z.inflate(buf);
                if (n == 0 && !z.finished() && (z.needsInput() || z.needsDictionary())) return null;
                out.write(buf, 0, n);
                if (out.size() > MAX_CODE) return null;
            }
            return out.toByteArray();
        } catch (java.util.zip.DataFormatException e) {
            return null;
        } finally {
            z.end();
        }
    }

    private static final class Marshal {
        final byte[] b;
        int at;

        Marshal(byte[] b) { this.b = b; }

        int next() { return b[at++] & 255; }

        int integer() {
            int c = b[at++];
            if (c == 0) return 0;
            if (c > 4) return c - 5;
            if (c < -4) return c + 5;
            int n = Math.abs(c);
            int v = c < 0 ? -1 : 0;
            for (int i = 0; i < n; i++) {
                v &= ~(255 << (8 * i));
                v |= (b[at++] & 255) << (8 * i);
            }
            return v;
        }

        byte[] bytes() {
            int n = integer();
            if (n < 0 || at + n > b.length) throw new IllegalStateException();
            byte[] out = java.util.Arrays.copyOfRange(b, at, at + n);
            at += n;
            return out;
        }

        /** A string, with or without its encoding. */
        byte[] string() {
            int t = next();
            boolean ivars = t == 'I';
            if (ivars) t = next();
            if (t != '"') throw new IllegalStateException();
            byte[] out = bytes();
            if (ivars) {
                for (int i = integer(); i > 0; i--) {
                    int k = next();
                    if (k == ':') bytes();
                    else if (k == ';') integer();
                    else throw new IllegalStateException();
                    int v = next();
                    if (v == '"') bytes();
                    else if (v == '@') integer();
                    else if (v != 'T' && v != 'F') throw new IllegalStateException();
                }
            }
            return out;
        }

        /** The number and the name of a script: read and forgotten. */
        void skipSmall() {
            int t = b[at] & 255;
            if (t == '"' || t == 'I') {
                string();
                return;
            }
            at++;
            if (t == 'i' || t == '@') integer();
            else if (t == 'l') {
                at++;
                int words = integer();
                at += 2 * words;
            } else if (t != '0' && t != 'T' && t != 'F') throw new IllegalStateException();
        }
    }
}
