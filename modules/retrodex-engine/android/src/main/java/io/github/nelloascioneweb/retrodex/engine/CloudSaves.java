package io.github.nelloascioneweb.retrodex.engine;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.channels.FileChannel;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;
import java.util.Collections;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.function.Predicate;

/**
 * The player's saves as the cloud sees them (src/cloud): list them, and put
 * others in their place without ever losing the old ones.
 *
 * A game saves in its own save folder or, when it is an old one, next to
 * Game.ini. Everything in the save folder counts; in the game folder only
 * what did not ship with the game. New saves always go to both places: nobody
 * can tell for sure where a game reads, and a save it does not read is lost
 * for the player.
 */
public final class CloudSaves {
    /** Files modified less than this long after the import are the game's own. */
    private static final long IMPORT_MARGIN_MS = 60_000;
    /** In the game folder: size and SHA-256 of the save files that ship with the game. */
    private static final String SHIPPED = "retrodex-shipped.txt";
    /** In the save folder: size, date and name of the files written here in both places. */
    private static final String PLACED = "retrodex-placed.txt";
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

    /**
     * The current saves by name. Of two files with the same name, one in each
     * place, the one that the game has written since they were put there
     * counts, whatever the clock said; otherwise the last one written.
     */
    public Map<String, File> list() {
        Map<String, File> found = new LinkedHashMap<>();
        if (handheld) {
            File sram = new File(saves, "game.sav");
            if (sram.isFile() && sram.length() > 0) found.put(sram.getName(), sram);
            return found;
        }
        collect(saves, found, f -> true, 0);
        Map<String, File> inGame = new LinkedHashMap<>();
        collect(game, inGame, players(), 0);
        Set<String> placed = lines(new File(saves, PLACED));
        for (Map.Entry<String, File> e : inGame.entrySet()) {
            File beside = e.getValue(), other = found.get(e.getKey());
            boolean touched = !placed.contains(line(beside)), otherTouched = other != null && !placed.contains(line(other));
            if (other == null || (touched == otherTouched ? writtenAt(beside) > writtenAt(other) : touched)) found.put(e.getKey(), beside);
        }
        return found;
    }

    /** Tells the player's files in the game folder from the ones that ship with the game. */
    private Predicate<File> players() {
        Set<String> shipped = shipped();
        // Installed by an older Retrodex: only the dates can tell. An
        // installation in the future means a wrong clock, and tells nothing.
        long after = installedAt > 0 && installedAt <= System.currentTimeMillis() ? installedAt + IMPORT_MARGIN_MS : 0;
        return f -> shipped == null ? f.lastModified() > after : !isShipped(f, shipped);
    }

    /** All the player's saves in the game folder, also when the save folder has newer ones. */
    private List<File> besideGame() {
        Predicate<File> players = players();
        List<File> out = new ArrayList<>();
        collect(game, new LinkedHashMap<>(), f -> {
            if (players.test(f)) out.add(f);
            return false;
        }, 0);
        return out;
    }

    private void collect(File dir, Map<String, File> out, Predicate<File> players, int depth) {
        File[] children = dir.listFiles();
        if (children == null || depth > 4) return;
        Arrays.sort(children);
        for (File f : children) {
            if (f.isDirectory()) {
                if (!SKIP.contains(f.getName().toLowerCase(Locale.ROOT))) collect(f, out, players, depth + 1);
            } else if (isSaveName(f.getName()) && f.length() > 0 && players.test(f)) {
                File other = out.get(f.getName());
                if (other == null || writtenAt(f) > writtenAt(other)) out.put(f.getName(), f);
            }
        }
    }

    /** A date in the future comes from a clock that was wrong: anything written since is newer. */
    private static long writtenAt(File f) {
        long time = f.lastModified();
        return time > System.currentTimeMillis() + 2_000 ? time - Long.MAX_VALUE : time;
    }

    /** What [installed] wrote, or null for a game installed by an older Retrodex. */
    private Set<String> shipped() {
        File file = new File(game, SHIPPED);
        return file.isFile() ? lines(file) : null;
    }

    private static Set<String> lines(File file) {
        try {
            return file.isFile() ? new HashSet<>(Files.readAllLines(file.toPath())) : new HashSet<>();
        } catch (IOException e) {
            return new HashSet<>();
        }
    }

    private static String line(File f) {
        return f.length() + " " + f.lastModified() + " " + f.getName();
    }

    /** Remembers [files] as just written here; what was known of the names in [forget] is gone. */
    private void placed(Collection<File> files, Predicate<String> forget) {
        File file = new File(saves, PLACED);
        Set<String> lines = new TreeSet<>();
        for (String line : lines(file)) if (!forget.test(line.substring(line.indexOf(' ', line.indexOf(' ') + 1) + 1))) lines.add(line);
        for (File f : files) lines.add(line(f));
        try {
            write(file, String.join("\n", lines).getBytes(StandardCharsets.UTF_8));
        } catch (IOException e) {
            // The dates will tell.
            file.delete();
        }
    }

    private static boolean isShipped(File f, Set<String> shipped) {
        String size = f.length() + " ";
        for (String line : shipped) {
            if (!line.startsWith(size)) continue;
            try {
                return shipped.contains(size + sha256(f));
            } catch (IOException e) {
                return false;
            }
        }
        return false;
    }

    /**
     * Call when the game, or something over it, has just been installed and
     * before [giveBack]: the save files that are there now ship with it, apart
     * from the player's ([beside], from [protect]).
     */
    public void installed(Map<File, Kept> beside) {
        if (handheld) return;
        Set<String> players = new HashSet<>();
        for (Kept k : beside.values()) players.add(k.data.length + " " + GameFingerprint.hex(GameFingerprint.sha256().digest(k.data)));
        Set<String> lines = new TreeSet<>();
        File file = new File(game, SHIPPED);
        try {
            collect(game, new LinkedHashMap<>(), f -> {
                try {
                    lines.add(f.length() + " " + sha256(f));
                } catch (IOException e) {
                    // Not readable: it counts as the player's.
                }
                return false;
            }, 0);
            lines.removeAll(players);
            write(file, String.join("\n", lines).getBytes(StandardCharsets.UTF_8));
        } catch (IOException e) {
            // The dates will tell, as before.
            file.delete();
        }
    }

    /** A game installed by an older Retrodex: from now on the clock no longer matters for it either. */
    private void adopt() throws IOException {
        if (handheld || !game.isDirectory() || new File(game, SHIPPED).isFile()) return;
        Map<File, Kept> players = new LinkedHashMap<>();
        for (File f : besideGame()) players.put(f, new Kept(Files.readAllBytes(f.toPath()), f.lastModified()));
        installed(players);
    }

    /**
     * For a game just installed that was not there before: saves already in its
     * folder were left by a deleted one. They become a safety copy, which the
     * app offers, instead of standing in a place the game may never read.
     */
    public void shelve() throws IOException {
        Map<String, File> left = list();
        keep(left);
        for (File f : left.values()) if (f.toPath().startsWith(saves.toPath())) f.delete();
    }

    public static String sha256(File file) throws IOException {
        return GameFingerprint.hex(GameFingerprint.sha256().digest(Files.readAllBytes(file.toPath())));
    }

    /**
     * Puts [files] (name, content) in place of the current saves. The old ones
     * are first copied to [backups]; if anything goes wrong they stay in use.
     */
    public void replace(Map<String, byte[]> files) throws IOException {
        put(files, true);
    }

    /** Like [replace], but the saves with other names stay. */
    public void add(Map<String, byte[]> files) throws IOException {
        put(files, false);
    }

    private void put(Map<String, byte[]> files, boolean only) throws IOException {
        if (files.isEmpty()) throw new IOException("No saves to write");
        for (String name : files.keySet()) {
            if (name.contains("/") || name.contains("\\") || name.startsWith(".")) throw new IOException("Bad name " + name);
            if (!(handheld ? name.equals("game.sav") : isSaveName(name))) throw new IOException("Not a save: " + name);
        }
        adopt();
        Map<String, File> old = list();
        saves.mkdirs();

        // 1. A copy of what is there now, and of the game's own files about to be replaced.
        Map<String, File> kept = new LinkedHashMap<>(old);
        if (!handheld)
            for (String name : files.keySet()) {
                File beside = new File(game, name);
                if (beside.length() > 0) kept.putIfAbsent(name, beside);
            }
        // Two different files with the same name: both are kept, the one in use last.
        Map<String, File> others = new LinkedHashMap<>(kept);
        if (!handheld)
            for (Map.Entry<String, File> e : kept.entrySet())
                for (File f : new File[] { new File(saves, e.getKey()), new File(game, e.getKey()) })
                    if (f.length() > 0 && !f.equals(e.getValue()) && !sameContent(f, e.getValue())) others.put(e.getKey(), f);
        if (!others.equals(kept)) keep(others);
        keep(kept);

        // 2. The new files, complete, next to where they go.
        List<File[]> moves = new ArrayList<>();
        try {
            for (Map.Entry<String, byte[]> e : files.entrySet()) {
                Set<File> targets = new LinkedHashSet<>();
                targets.add(new File(saves, e.getKey()));
                if (!handheld) targets.add(new File(game, e.getKey()));
                if (old.containsKey(e.getKey())) targets.add(old.get(e.getKey()));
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
        Set<File> folders = new LinkedHashSet<>();
        for (File[] m : moves) folders.add(m[1].getParentFile());
        for (File folder : folders) keepNames(folder);
        if (!handheld) {
            List<File> written = new ArrayList<>();
            for (File[] m : moves) written.add(m[1]);
            placed(written, name -> only || files.containsKey(name));
        }

        // 4. Slots that the other save does not have (their copy is in step 1).
        if (only)
            for (Map.Entry<String, File> e : old.entrySet()) {
                if (files.containsKey(e.getKey())) continue;
                e.getValue().delete();
                new File(saves, e.getKey()).delete();
                File beside = new File(game, e.getKey());
                if (!handheld && beside.isFile() && players().test(beside)) beside.delete();
            }
        // 5. Where the player had left the game before: it belongs to the old save.
        if (handheld) new File(saves, "resume.state").delete();
    }

    // ---------- safety copies ----------

    /**
     * A copy of the current saves, unless the last copy is the same. Made
     * before every game starts and before anything touches the saves: it needs
     * no account and is what "Safety copies" in the game's menu shows.
     */
    public void snapshot() throws IOException {
        adopt();
        keep(list());
    }

    /** Saves of another version of this game: a safety copy, which the app offers when it has none. */
    public void offer(Map<String, File> others) throws IOException {
        keep(others);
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
            if (other == null || !sameContent(f, other)) return false;
        }
        return true;
    }

    private static boolean sameContent(File a, File b) throws IOException {
        return a.length() == b.length() && Arrays.equals(Files.readAllBytes(a.toPath()), Files.readAllBytes(b.toPath()));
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
        keepNames(to.getAbsoluteFile().getParentFile());
    }

    /**
     * A phone that dies right after a rename can come back with the old file
     * under that name, or none: the folder has to reach the storage as well.
     */
    private static void keepNames(File folder) {
        try (FileChannel dir = FileChannel.open(folder.toPath(), StandardOpenOption.READ)) {
            dir.force(true);
        } catch (IOException e) {
            // Not every storage can: the file is in its place all the same.
        }
    }

    private void trimBackups() {
        Set<Long> days = new HashSet<>();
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
    public Map<File, Kept> protect() throws IOException {
        Map<File, Kept> beside = new LinkedHashMap<>();
        snapshot();
        if (handheld) return beside;
        Map<String, File> now = list();
        for (File f : besideGame()) {
            beside.put(f, new Kept(Files.readAllBytes(f.toPath()), f.lastModified()));
            if (!f.equals(now.get(f.getName()))) continue;
            // In the save folder it stays the player's whatever happens to the game.
            saves.mkdirs();
            File to = new File(saves, f.getName());
            copy(f, to);
            placed(Collections.singletonList(to), f.getName()::equals);
        }
        return beside;
    }

    public static void giveBack(Map<File, Kept> beside) throws IOException {
        for (Map.Entry<File, Kept> e : beside.entrySet()) {
            e.getKey().getParentFile().mkdirs();
            write(e.getKey(), e.getValue().data);
            // With its own date: an old copy must not look newer than the save in use.
            e.getKey().setLastModified(e.getValue().time);
        }
    }

    /** A file set aside by [protect]. */
    public static final class Kept {
        final byte[] data;
        final long time;

        Kept(byte[] data, long time) {
            this.data = data;
            this.time = time;
        }
    }
}
