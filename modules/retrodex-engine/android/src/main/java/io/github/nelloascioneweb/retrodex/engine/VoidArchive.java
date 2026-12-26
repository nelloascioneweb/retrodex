package io.github.nelloascioneweb.retrodex.engine;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.io.RandomAccessFile;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.zip.CRC32;
import java.util.zip.DataFormatException;
import java.util.zip.Inflater;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

/**
 * Pokémon Void packs its files in an encrypted archive of its own ("VOIDPAK1"),
 * which only its Game.exe reads. Its developers let Retrodex open it: the files
 * are taken out once, next to Game.ini, and the archive is removed.
 *
 * The key is not here: it is found in the Game.exe of the player's own copy,
 * and the archive's header says when it is the right one.
 *
 * The same code exists in three places: here, in ios/RetrodexVoidArchive.swift
 * and in desktop/src/void-archive.ts. test/void makes an invented archive that
 * all three must open.
 */
public final class VoidArchive {
    public interface Progress {
        void at(long done, long total);
    }

    /** ERR_ARCHIVE_KEY, ERR_ARCHIVE_DAMAGED or ERR_NO_SPACE. */
    public static final class Stop extends IOException {
        public final String code;

        Stop(String code, String message) {
            super(message);
            this.code = code;
        }
    }

    private static final int HEAD = 0x50;
    private static final int CHUNK = 1024 * 1024;
    private static final long ROOM = 50L * 1024 * 1024;

    private static final class Entry {
        String name;
        long offset, stored, size;
        int crc;
        boolean packed;
        byte[] ordinal;
    }

    /** A folder of the game, with the files it had before, whatever their letter case. */
    private static final class Folder {
        final File dir;
        final Map<String, String> before = new HashMap<>();

        Folder(File dir) {
            this.dir = dir;
            String[] names = dir.list();
            if (names != null) for (String n : names) before.put(n.toLowerCase(Locale.ROOT), n);
        }

        File at(String name) {
            String old = before.get(name.toLowerCase(Locale.ROOT));
            return new File(dir, old != null ? old : name);
        }
    }

    private VoidArchive() {}

    /** The archive of this game, or null when it has none of this kind. */
    public static File find(File game) {
        File f = child(game, "Game.rgssad");
        if (f == null || f.length() < HEAD) return null;
        try (RandomAccessFile in = new RandomAccessFile(f, "r")) {
            byte[] b = new byte[8];
            in.readFully(b);
            return "VOIDPAK1".equals(new String(b, StandardCharsets.ISO_8859_1)) ? f : null;
        } catch (IOException e) {
            return null;
        }
    }

    /**
     * Takes the files out; false when the game has no such archive. The archive
     * goes only at the end: after an interruption it is done again from the start.
     */
    public static boolean unpack(File game, Progress progress) throws IOException {
        File file = find(game);
        if (file == null) return false;
        try (RandomAccessFile in = new RandomAccessFile(file, "r")) {
            byte[] head = new byte[HEAD];
            in.readFully(head);
            byte[] salt = Arrays.copyOfRange(head, 8, 24);
            byte[] key = key(game, head);
            byte[] tableKey = hmac(key, salt, text("VOID_TABLE_KEY"));
            byte[] dataKey = hmac(key, salt, text("VOID_DATA_KEY"));
            List<Entry> entries = index(in, head, tableKey);
            long total = 0;
            for (Entry e : entries) total += e.size;
            if (game.getUsableSpace() < total + ROOM) throw new Stop("ERR_NO_SPACE", "Not enough space: " + (total + ROOM) + " bytes needed");
            Map<String, Folder> folders = new HashMap<>();
            folders.put("", new Folder(game));
            long done = 0, said = 0;
            for (Entry e : entries) {
                int cut = e.name.lastIndexOf('/');
                File to = folder(folders, cut < 0 ? "" : e.name.substring(0, cut)).at(e.name.substring(cut + 1));
                extract(in, e, dataKey, to);
                done += e.size;
                if (done - said > 4L * CHUNK) {
                    said = done;
                    progress.at(done, total);
                }
            }
            progress.at(total, total);
        }
        if (!file.delete()) throw new IOException("Cannot delete " + file.getName());
        return true;
    }

    private static Folder folder(Map<String, Folder> known, String path) throws IOException {
        String id = path.toLowerCase(Locale.ROOT);
        Folder f = known.get(id);
        if (f != null) return f;
        int cut = path.lastIndexOf('/');
        File dir = folder(known, cut < 0 ? "" : path.substring(0, cut)).at(path.substring(cut + 1));
        if (!dir.isDirectory() && !dir.mkdirs()) throw new IOException("Cannot create " + path);
        f = new Folder(dir);
        known.put(id, f);
        return f;
    }

    private static void extract(RandomAccessFile in, Entry e, byte[] key, File to) throws IOException {
        ChaCha cipher = new ChaCha(key, hmac(key, text("FILE_NONCE:"), e.ordinal));
        CRC32 crc = new CRC32();
        Inflater inflater = e.packed ? new Inflater() : null;
        byte[] buffer = new byte[(int) Math.min(CHUNK, Math.max(1, e.stored))];
        byte[] open = e.packed ? new byte[CHUNK] : null;
        long size = 0;
        in.seek(e.offset);
        try (OutputStream out = new FileOutputStream(to)) {
            for (long left = e.stored; left > 0; ) {
                int n = (int) Math.min(buffer.length, left);
                in.readFully(buffer, 0, n);
                left -= n;
                cipher.apply(buffer, n);
                if (inflater == null) {
                    crc.update(buffer, 0, n);
                    out.write(buffer, 0, n);
                    size += n;
                    continue;
                }
                inflater.setInput(buffer, 0, n);
                for (int got; (got = inflater.inflate(open)) > 0; ) {
                    if ((size += got) > e.size) throw damaged(e.name);
                    crc.update(open, 0, got);
                    out.write(open, 0, got);
                }
            }
        } catch (DataFormatException bad) {
            throw damaged(e.name);
        } finally {
            if (inflater != null) inflater.end();
        }
        if (size != e.size || (int) crc.getValue() != e.crc) throw damaged(e.name);
    }

    private static List<Entry> index(RandomAccessFile in, byte[] head, byte[] key) throws IOException {
        ByteBuffer h = ByteBuffer.wrap(head).order(ByteOrder.LITTLE_ENDIAN);
        long count = h.getLong(0x18), at = h.getLong(0x20), length = h.getLong(0x28), end = in.length();
        if (count < 0 || at < HEAD || length <= 0 || length > 64L * CHUNK || at > end - length) throw damaged("index");
        byte[] packed = new byte[(int) length];
        in.seek(at);
        in.readFully(packed);
        new ChaCha(key, hmac(key, text("TABLE_NONCE"))).apply(packed, packed.length);
        ByteBuffer t = ByteBuffer.wrap(inflate(packed)).order(ByteOrder.LITTLE_ENDIAN);
        List<Entry> out = new ArrayList<>();
        while (t.hasRemaining()) {
            if (t.remaining() < 2) throw damaged("index");
            byte[] name = new byte[t.getShort() & 0xFFFF];
            if (t.remaining() < name.length + 37) throw damaged("index");
            t.get(name);
            Entry e = new Entry();
            e.name = new String(name, StandardCharsets.UTF_8);
            e.offset = t.getLong();
            e.stored = t.getLong();
            e.size = t.getLong();
            e.crc = t.getInt();
            e.packed = t.get() == 1;
            e.ordinal = new byte[8];
            t.get(e.ordinal);
            if (!safe(e.name) || e.offset < HEAD || e.stored < 0 || e.size < 0 || e.stored > end || e.offset > end - e.stored) throw damaged(e.name);
            out.add(e);
        }
        if (out.size() != count) throw damaged("index");
        return out;
    }

    /** Only paths inside the game's folder, and never the files Retrodex reads there. */
    private static boolean safe(String name) {
        if (name.isEmpty() || name.indexOf('\\') >= 0 || name.indexOf(':') >= 0 || name.indexOf('\0') >= 0) return false;
        for (String part : name.split("/", -1)) if (part.isEmpty() || part.equals(".") || part.equals("..")) return false;
        return !name.equalsIgnoreCase("Game.rgssad") && !name.equalsIgnoreCase("retrodex.json");
    }

    private static byte[] inflate(byte[] packed) throws IOException {
        Inflater inflater = new Inflater();
        try {
            inflater.setInput(packed);
            java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
            byte[] buffer = new byte[64 * 1024];
            for (int n; (n = inflater.inflate(buffer)) > 0; ) {
                out.write(buffer, 0, n);
                if (out.size() > 256 * CHUNK) throw damaged("index");
            }
            if (!inflater.finished()) throw damaged("index");
            return out.toByteArray();
        } catch (DataFormatException e) {
            throw damaged("index");
        } finally {
            inflater.end();
        }
    }

    /** The key in the game's program: the 32 bytes that give the check in the archive's header. */
    private static byte[] key(File game, byte[] head) throws IOException {
        File exe = child(game, "Game.exe");
        if (exe == null || exe.length() > 256L * CHUNK) throw new Stop("ERR_ARCHIVE_KEY", "Game.exe is missing");
        byte[] b = new byte[(int) exe.length()];
        try (RandomAccessFile in = new RandomAccessFile(exe, "r")) {
            in.readFully(b);
        }
        byte[] salt = Arrays.copyOfRange(head, 8, 24), numbers = Arrays.copyOfRange(head, 0x18, 0x30), want = Arrays.copyOfRange(head, 0x30, HEAD);
        ByteBuffer pe = ByteBuffer.wrap(b).order(ByteOrder.LITTLE_ENDIAN);
        try {
            int start = pe.getInt(0x3c), sections = pe.getShort(start + 6) & 0xFFFF;
            int table = start + 24 + (pe.getShort(start + 20) & 0xFFFF);
            byte[] key = new byte[32];
            for (int step : new int[] { 16, 8, 4 }) {
                for (String name : new String[] { ".rodata", ".rdata", ".data" }) {
                    for (int s = table; s < table + sections * 40; s += 40) {
                        if (!new String(b, s, 8, StandardCharsets.ISO_8859_1).replace("\0", "").equals(name)) continue;
                        int from = pe.getInt(s + 20), to = (int) Math.min(b.length, from + (long) Math.min(pe.getInt(s + 8), pe.getInt(s + 16)));
                        for (int a = from; a + 32 <= to; a += step) {
                            // Tried in the round before.
                            if (step < 16 && (a - from) % (step * 2) == 0) continue;
                            int zeros = 0;
                            for (int i = 0; i < 32; i++) if (b[a + i] == 0) zeros++;
                            if (zeros > 4) continue;
                            System.arraycopy(b, a, key, 0, 32);
                            if (MessageDigest.isEqual(hmac(hmac(key, salt, text("VOID_AUTH_KEY")), salt, numbers), want)) return key;
                        }
                    }
                }
            }
        } catch (IndexOutOfBoundsException e) {
            throw new Stop("ERR_ARCHIVE_KEY", "Game.exe is not a Windows program");
        }
        throw new Stop("ERR_ARCHIVE_KEY", "The key is not in Game.exe");
    }

    private static Stop damaged(String what) {
        return new Stop("ERR_ARCHIVE_DAMAGED", "Damaged archive: " + what);
    }

    private static File child(File dir, String name) {
        String[] names = dir.list();
        if (names != null) for (String n : names) if (n.equalsIgnoreCase(name)) return new File(dir, n);
        return null;
    }

    private static byte[] text(String s) {
        return s.getBytes(StandardCharsets.US_ASCII);
    }

    private static final ThreadLocal<Mac> MAC = new ThreadLocal<>();

    private static byte[] hmac(byte[] key, byte[]... parts) {
        try {
            Mac mac = MAC.get();
            if (mac == null) MAC.set(mac = Mac.getInstance("HmacSHA256"));
            mac.init(new SecretKeySpec(key, "HmacSHA256"));
            for (byte[] p : parts) mac.update(p);
            return mac.doFinal();
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException(e);
        }
    }

    /** The original ChaCha20: a 64-bit block counter that starts from the first 8 bytes of `iv`. */
    private static final class ChaCha {
        private final int[] s = new int[16];

        ChaCha(byte[] key, byte[] iv) {
            s[0] = 0x61707865;
            s[1] = 0x3320646e;
            s[2] = 0x79622d32;
            s[3] = 0x6b206574;
            ByteBuffer k = ByteBuffer.wrap(key).order(ByteOrder.LITTLE_ENDIAN), v = ByteBuffer.wrap(iv).order(ByteOrder.LITTLE_ENDIAN);
            for (int i = 0; i < 8; i++) s[4 + i] = k.getInt(i * 4);
            for (int i = 0; i < 4; i++) s[12 + i] = v.getInt(i * 4);
        }

        /** In place. Every call but the last takes whole blocks of 64 bytes. */
        void apply(byte[] data, int length) {
            int[] x = new int[16];
            for (int p = 0; p < length; p += 64) {
                block(x);
                for (int i = 0, n = Math.min(64, length - p); i < n; i++) data[p + i] ^= (byte) (x[i >> 2] >>> ((i & 3) * 8));
                if (++s[12] == 0) s[13]++;
            }
        }

        private void block(int[] out) {
            int a = s[0], b = s[1], c = s[2], d = s[3], e = s[4], f = s[5], g = s[6], h = s[7];
            int i = s[8], j = s[9], k = s[10], l = s[11], m = s[12], n = s[13], o = s[14], q = s[15];
            for (int r = 0; r < 10; r++) {
                a += e; m = Integer.rotateLeft(m ^ a, 16); i += m; e = Integer.rotateLeft(e ^ i, 12);
                a += e; m = Integer.rotateLeft(m ^ a, 8); i += m; e = Integer.rotateLeft(e ^ i, 7);
                b += f; n = Integer.rotateLeft(n ^ b, 16); j += n; f = Integer.rotateLeft(f ^ j, 12);
                b += f; n = Integer.rotateLeft(n ^ b, 8); j += n; f = Integer.rotateLeft(f ^ j, 7);
                c += g; o = Integer.rotateLeft(o ^ c, 16); k += o; g = Integer.rotateLeft(g ^ k, 12);
                c += g; o = Integer.rotateLeft(o ^ c, 8); k += o; g = Integer.rotateLeft(g ^ k, 7);
                d += h; q = Integer.rotateLeft(q ^ d, 16); l += q; h = Integer.rotateLeft(h ^ l, 12);
                d += h; q = Integer.rotateLeft(q ^ d, 8); l += q; h = Integer.rotateLeft(h ^ l, 7);
                a += f; q = Integer.rotateLeft(q ^ a, 16); k += q; f = Integer.rotateLeft(f ^ k, 12);
                a += f; q = Integer.rotateLeft(q ^ a, 8); k += q; f = Integer.rotateLeft(f ^ k, 7);
                b += g; m = Integer.rotateLeft(m ^ b, 16); l += m; g = Integer.rotateLeft(g ^ l, 12);
                b += g; m = Integer.rotateLeft(m ^ b, 8); l += m; g = Integer.rotateLeft(g ^ l, 7);
                c += h; n = Integer.rotateLeft(n ^ c, 16); i += n; h = Integer.rotateLeft(h ^ i, 12);
                c += h; n = Integer.rotateLeft(n ^ c, 8); i += n; h = Integer.rotateLeft(h ^ i, 7);
                d += e; o = Integer.rotateLeft(o ^ d, 16); j += o; e = Integer.rotateLeft(e ^ j, 12);
                d += e; o = Integer.rotateLeft(o ^ d, 8); j += o; e = Integer.rotateLeft(e ^ j, 7);
            }
            out[0] = a + s[0]; out[1] = b + s[1]; out[2] = c + s[2]; out[3] = d + s[3];
            out[4] = e + s[4]; out[5] = f + s[5]; out[6] = g + s[6]; out[7] = h + s[7];
            out[8] = i + s[8]; out[9] = j + s[9]; out[10] = k + s[10]; out[11] = l + s[11];
            out[12] = m + s[12]; out[13] = n + s[13]; out[14] = o + s[14]; out[15] = q + s[15];
        }
    }
}
