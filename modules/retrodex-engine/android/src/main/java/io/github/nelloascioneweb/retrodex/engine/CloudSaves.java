package io.github.nelloascioneweb.retrodex.engine;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * The player's saves as the cloud sees them (src/cloud): list them, and put
 * others in their place without ever losing the old ones.
 *
 * A game saves in its own save folder or, when it is an old one, next to
 * Game.ini. Everything in the save folder counts; in the game folder only
 * files written after the import (the others ship with the game).
 */
public final class CloudSaves {
    /** Files modified less than this long after the import are the game's own. */
    private static final long IMPORT_MARGIN_MS = 60_000;
    /** Safety copies kept for each game: the last ones, and the last one of each recent day. */
    private static final int KEEP_LAST = 6;
    private static final int KEEP_DAYS = 7;
    private static final long DAY_MS = 86_400_000;
    /** Folders of a game that never hold saves: some have thousands of files. */
    private static final List<String> SKIP = Arrays.asList("data", "graphics", "audio", "fonts", "scripts", "plugins");

    private final File game;
    private final File saves;
    private final File backups;
    private final boolean handheld;
    private final long installedAt;

    /** [installedAt]: when the game or its patch was imported (ms), 0 if unknown. */
    public CloudSaves(File game, File saves, File backups, boolean handheld, long installedAt) {
        this.game = game;
        this.saves = saves;
        this.backups = backups;
        this.handheld = handheld;
        this.installedAt = installedAt;
    }

    public static boolean isSaveName(String name) {
        String n = name.toLowerCase(Locale.ROOT);
        return n.endsWith(".rxdata") || n.endsWith(".rvdata") || n.endsWith(".rvdata2");
    }

    /** The current saves by name. With two files of the same name the last one written counts. */
    public Map<String, File> list() {
        Map<String, File> found = new LinkedHashMap<>();
        if (handheld) {
            File sram = new File(saves, "game.sav");
            if (sram.isFile() && sram.length() > 0) found.put(sram.getName(), sram);
            return found;
        }
        collect(saves, found, 0, 0);
        collect(game, found, installedAt > 0 ? installedAt + IMPORT_MARGIN_MS : 0, 0);
        return found;
    }

    private void collect(File dir, Map<String, File> out, long after, int depth) {
        File[] children = dir.listFiles();
        if (children == null || depth > 4) return;
        Arrays.sort(children);
        for (File f : children) {
            if (f.isDirectory()) {
                if (!SKIP.contains(f.getName().toLowerCase(Locale.ROOT))) collect(f, out, after, depth + 1);
            } else if (isSaveName(f.getName()) && f.length() > 0 && f.lastModified() > after) {
                File other = out.get(f.getName());
                if (other == null || f.lastModified() > other.lastModified()) out.put(f.getName(), f);
            }
        }
    }

    public static String sha256(File file) throws IOException {
        return GameFingerprint.hex(GameFingerprint.sha256().digest(Files.readAllBytes(file.toPath())));
    }

    /**
     * Puts [files] (name, content) in place of the current saves. The old ones
     * are first copied to [backups]; if anything goes wrong they stay in use.
     */
    public void replace(Map<String, byte[]> files) throws IOException {
        if (files.isEmpty()) throw new IOException("No saves to write");
        for (String name : files.keySet()) {
            if (name.contains("/") || name.contains("\\") || name.startsWith(".")) throw new IOException("Bad name " + name);
            if (!(handheld ? name.equals("game.sav") : isSaveName(name))) throw new IOException("Not a save: " + name);
        }
        Map<String, File> old = list();
        saves.mkdirs();

        // 1. A copy of what is there now, and of the game's own files about to be replaced.
        Map<String, File> kept = new LinkedHashMap<>(old);
        if (!handheld)
            for (String name : files.keySet()) {
                File beside = new File(game, name);
                if (beside.length() > 0) kept.putIfAbsent(name, beside);
            }
        keep(kept);

        // 2. The new files, complete, next to where they go.
        boolean inGame = !handheld && usesGameFolder(old);
        List<File[]> moves = new ArrayList<>();
        try {
            for (Map.Entry<String, byte[]> e : files.entrySet()) {
                List<File> targets = new ArrayList<>();
                targets.add(new File(saves, e.getKey()));
                File was = old.get(e.getKey());
                if (was != null && !was.equals(targets.get(0))) targets.add(was);
                else if (inGame || new File(game, e.getKey()).isFile()) targets.add(new File(game, e.getKey()));
                for (File target : targets) {
                    File part = new File(target.getParentFile(), target.getName() + ".cloudpart");
                    moves.add(new File[] { part, target });
                    try (FileOutputStream out = new FileOutputStream(part)) {
                        out.write(e.getValue());
                        out.getFD().sync();
                    }
                }
            }
        } catch (IOException e) {
            for (File[] m : moves) m[0].delete();
            throw e;
        }

        // 3. Renames only: each one happens completely or not at all.
        long now = System.currentTimeMillis();
        for (File[] m : moves) {
            Files.move(m[0].toPath(), m[1].toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
            m[1].setLastModified(now);
        }

        // 4. Slots that the other save does not have (their copy is in step 1).
        for (Map.Entry<String, File> e : list().entrySet())
            if (!files.containsKey(e.getKey())) e.getValue().delete();
        // 5. Where the player had left the game before: it belongs to the old save.
        if (handheld) new File(saves, "resume.state").delete();
    }

    /** True when this game keeps its saves next to Game.ini. */
    private boolean usesGameFolder(Map<String, File> old) {
        // Never saved here: nobody knows yet, so both places get the files.
        if (old.isEmpty()) return true;
        for (Map.Entry<String, File> e : old.entrySet())
            if (!e.getValue().toPath().startsWith(saves.toPath()) || new File(game, e.getKey()).isFile()) return true;
        return false;
    }

    // ---------- safety copies ----------

    /**
     * A copy of the current saves, unless the last copy is the same. Made
     * before every game starts and before anything touches the saves: it needs
     * no account and is what "Safety copies" in the game's menu shows.
     */
    public void snapshot() throws IOException {
        keep(list());
    }

    /** The safety copies, newest first. */
    public List<File> copies() {
        File[] all = backups.listFiles((dir, name) -> name.matches("\\d{1,18}"));
        List<File> out = all == null ? new ArrayList<>() : new ArrayList<>(Arrays.asList(all));
        out.sort((a, b) -> Long.compare(Long.parseLong(b.getName()), Long.parseLong(a.getName())));
        return out;
    }

    /** Puts a safety copy back in use; the saves of now become a copy too. */
    public void restore(String copy) throws IOException {
        for (File dir : copies()) {
            if (!dir.getName().equals(copy)) continue;
            Map<String, byte[]> files = new LinkedHashMap<>();
            for (File f : filesOf(dir)) files.put(f.getName(), Files.readAllBytes(f.toPath()));
            replace(files);
            return;
        }
        throw new IOException("No copy " + copy);
    }

    public static List<File> filesOf(File copy) {
        File[] files = copy.listFiles();
        if (files == null) return new ArrayList<>();
        Arrays.sort(files);
        return Arrays.asList(files);
    }

    private void keep(Map<String, File> now) throws IOException {
        if (now.isEmpty()) return;
        List<File> all = copies();
        if (!all.isEmpty() && same(all.get(0), now)) return;
        // Complete or not there at all: it gets its name only at the end.
        File part = new File(backups, "part");
        deleteCopy(part);
        if (!part.mkdirs()) throw new IOException("Cannot create " + part);
        try {
            for (Map.Entry<String, File> e : now.entrySet()) copy(e.getValue(), new File(part, e.getKey()));
        } catch (IOException e) {
            deleteCopy(part);
            throw e;
        }
        // Always after the others, even if the clock went back.
        long id = System.currentTimeMillis();
        if (!all.isEmpty()) id = Math.max(id, Long.parseLong(all.get(0).getName()) + 1);
        Files.move(part.toPath(), new File(backups, String.valueOf(id)).toPath());
        trimBackups();
    }

    private static boolean same(File copy, Map<String, File> now) throws IOException {
        List<File> files = filesOf(copy);
        if (files.size() != now.size()) return false;
        for (File f : files) {
            File other = now.get(f.getName());
            if (other == null || other.length() != f.length()
                || !Arrays.equals(Files.readAllBytes(f.toPath()), Files.readAllBytes(other.toPath()))) return false;
        }
        return true;
    }

    private static void copy(File from, File to) throws IOException {
        long time = from.lastModified();
        write(to, Files.readAllBytes(from.toPath()));
        to.setLastModified(time);
    }

    /** Writes a file completely or not at all, and only returns once it is on the storage. */
    public static void write(File to, byte[] data) throws IOException {
        File part = new File(to.getPath() + ".cloudpart");
        try {
            try (FileOutputStream out = new FileOutputStream(part)) {
                out.write(data);
                out.getFD().sync();
            }
            Files.move(part.toPath(), to.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
        } catch (IOException e) {
            part.delete();
            throw e;
        }
    }

    private void trimBackups() {
        java.util.Set<Long> days = new java.util.HashSet<>();
        int n = 0;
        for (File dir : copies()) {
            boolean lastOfDay = days.add(Long.parseLong(dir.getName()) / DAY_MS) && days.size() <= KEEP_DAYS;
            if (n++ >= KEEP_LAST && !lastOfDay) deleteCopy(dir);
        }
    }

    private static void deleteCopy(File dir) {
        for (File f : filesOf(dir)) f.delete();
        dir.delete();
    }

    // ---------- files put over an installed game ----------

    /**
     * Call before a patch, or the game itself, is extracted over an installed
     * game: a save next to Game.ini could be overwritten by one that ships
     * with it, and would look older than the installation. Give the result to
     * [giveBack] afterwards.
     */
    public Map<File, byte[]> protect() throws IOException {
        Map<File, byte[]> beside = new LinkedHashMap<>();
        snapshot();
        if (handheld) return beside;
        for (Map.Entry<String, File> e : list().entrySet()) {
            File f = e.getValue();
            if (f.toPath().startsWith(saves.toPath())) continue;
            beside.put(f, Files.readAllBytes(f.toPath()));
            saves.mkdirs();
            // The save folder has no date limit: there it stays the player's.
            copy(f, new File(saves, e.getKey()));
        }
        return beside;
    }

    public static void giveBack(Map<File, byte[]> beside) throws IOException {
        for (Map.Entry<File, byte[]> e : beside.entrySet()) {
            e.getKey().getParentFile().mkdirs();
            write(e.getKey(), e.getValue());
        }
    }
}
