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
    /** Copies of replaced saves kept on the device for each game. */
    private static final int KEEP_BACKUPS = 5;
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

        // 1. A copy of what is there now.
        if (!old.isEmpty()) {
            File copy = new File(backups, String.valueOf(System.currentTimeMillis()));
            if (!copy.mkdirs()) throw new IOException("Cannot create " + copy);
            for (Map.Entry<String, File> e : old.entrySet())
                Files.copy(e.getValue().toPath(), new File(copy, e.getKey()).toPath(),
                    StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.COPY_ATTRIBUTES);
        }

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
        trimBackups();
    }

    /** True when this game keeps its saves next to Game.ini. */
    private boolean usesGameFolder(Map<String, File> old) {
        // Never saved here: nobody knows yet, so both places get the files.
        if (old.isEmpty()) return true;
        for (File f : old.values()) if (!f.toPath().startsWith(saves.toPath())) return true;
        return false;
    }

    private void trimBackups() {
        File[] all = backups.listFiles(File::isDirectory);
        if (all == null || all.length <= KEEP_BACKUPS) return;
        Arrays.sort(all, (a, b) -> a.getName().compareTo(b.getName()));
        for (int i = 0; i < all.length - KEEP_BACKUPS; i++) {
            File[] files = all[i].listFiles();
            if (files != null) for (File f : files) f.delete();
            all[i].delete();
        }
    }
}
