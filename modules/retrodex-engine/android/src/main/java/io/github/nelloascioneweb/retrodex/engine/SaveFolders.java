package io.github.nelloascioneweb.retrodex.engine;

import java.io.File;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.function.Supplier;

/**
 * The name of the folder that each game has inside saves/, save-backups/ and
 * art/: the one of the game's own folder, unless another game has it already.
 * Many games come in a folder called just "Game", and two of them must never
 * share their saves. Who has which name is written in save-folders.txt.
 *
 * Until 0.2.21 such games did share: the first time each gets a copy of all
 * there is, so none loses anything. Same rules in RetrodexSaveFolders.swift.
 */
public final class SaveFolders {
    /** One line for each game: its id, a tab, the name of its folder. */
    public static final String LIST = "save-folders.txt";
    private static final String[] KINDS = { "saves", "save-backups", "art" };

    private final File root;
    private final List<File> gameRoots;
    private final Supplier<Collection<File>> installed;

    /**
     * [root] holds saves/ and the others, [gameRoots] the installed games, one
     * folder each; [installed] finds the folders with the games themselves.
     */
    public SaveFolders(File root, List<File> gameRoots, Supplier<Collection<File>> installed) {
        this.root = root;
        this.gameRoots = gameRoots;
        this.installed = installed;
    }

    /** The folder name of [game]. */
    public String of(File game) {
        synchronized (SaveFolders.class) {
            try {
                String known = read().get(id(game));
                if (known != null) return known;
            } catch (IOException e) {
                // Guessing could give a game the saves of another.
                throw new UncheckedIOException(e);
            }
            try {
                return settle(game).get(id(game));
            } catch (IOException e) {
                // No space left: as before, unless the name is taken.
                try {
                    if (!taken(game.getName(), read(), byId(game))) return game.getName();
                } catch (IOException again) {
                    e.addSuppressed(again);
                }
                throw new UncheckedIOException(e);
            }
        }
    }

    /** Whether the folder of [game] is certainly of no other game. */
    public boolean isOwn(File game) {
        synchronized (SaveFolders.class) {
            try {
                return read().containsKey(id(game));
            } catch (IOException e) {
                return false;
            }
        }
    }

    /** Gives a folder to every installed game that has none yet. Call before adding a game. */
    public void settle() throws IOException {
        synchronized (SaveFolders.class) {
            settle(null);
        }
    }

    private Map<String, String> settle(File game) throws IOException {
        Map<String, String> names = read();
        Map<String, File> games = byId(game);
        // Games with the same name and no folder yet have shared theirs so far.
        Map<String, List<String>> waiting = new TreeMap<>();
        for (Map.Entry<String, File> e : games.entrySet())
            if (!names.containsKey(e.getKey())) waiting.computeIfAbsent(e.getValue().getName(), k -> new ArrayList<>()).add(e.getKey());
        for (Map.Entry<String, List<String>> e : waiting.entrySet()) {
            String name = e.getKey();
            List<String> ids = e.getValue();
            boolean taken = taken(name, names, games);
            // The one that keeps the folder comes last: if this stops half way, the next time goes on.
            for (int i = ids.size() - 1; i >= 0; i--) {
                String to = name;
                if (taken || i > 0) {
                    to = free(name, names, games);
                    if (!taken) copyAll(name, to);
                    // Only the safety copies of a deleted game are there: maybe the new one is another version of it.
                    else if (!inUse(name, names, games)) copy(in("save-backups", name), in("save-backups", to));
                } else {
                    // Of a deleted game that left nothing.
                    names.values().remove(name);
                }
                names.put(ids.get(i), to);
                write(names);
            }
        }
        return names;
    }

    private Map<String, File> byId(File game) throws IOException {
        Map<String, File> games = new TreeMap<>();
        for (File g : installed.get()) games.put(id(g), g);
        if (game != null) games.put(id(game), game);
        return games;
    }

    /** By a game, or by the safety copies that a deleted one left and finds again when it comes back. */
    private boolean taken(String name, Map<String, String> names, Map<String, File> games) {
        return inUse(name, names, games) || (names.containsValue(name) && in("save-backups", name).exists());
    }

    /** A deleted game takes its saves with it. With the saves there it may be on a storage not in reach now. */
    private boolean inUse(String name, Map<String, String> names, Map<String, File> games) {
        for (Map.Entry<String, String> e : names.entrySet())
            if (e.getValue().equals(name) && (games.containsKey(e.getKey()) || in("saves", name).exists())) return true;
        return false;
    }

    private File in(String kind, String name) {
        return new File(new File(root, kind), name);
    }

    /** All that the games shared, or nothing: what is left half way would fill the storage at every new try. */
    private void copyAll(String name, String to) throws IOException {
        try {
            copy(in("saves", name), in("saves", to));
            copy(in("save-backups", name), in("save-backups", to));
        } catch (IOException e) {
            delete(in("saves", to));
            delete(in("save-backups", to));
            throw e;
        }
        try {
            copy(in("art", name), in("art", to));
        } catch (IOException e) {
            // Only pictures: the app finds them again.
        }
    }

    private String free(String name, Map<String, String> names, Map<String, File> games) {
        for (int n = 2; ; n++) {
            String next = name + " " + n;
            boolean used = names.containsValue(next);
            for (File g : games.values()) used |= g.getName().equals(next);
            for (String kind : KINDS) used |= in(kind, next).exists();
            if (!used) return next;
        }
    }

    /** What tells a game from the others: its folder among the installed ones, wherever they are now. */
    private String id(File game) throws IOException {
        File at = game.getCanonicalFile();
        for (File up = at; up != null; up = up.getParentFile())
            for (int i = 0; i < gameRoots.size(); i++)
                if (gameRoots.get(i).getCanonicalFile().equals(up.getParentFile())) return (i == 0 ? "" : i + "/") + up.getName();
        return at.getPath();
    }

    private Map<String, String> read() throws IOException {
        Map<String, String> names = new TreeMap<>();
        File file = new File(root, LIST);
        if (!file.exists()) return names;
        for (String line : new String(Files.readAllBytes(file.toPath()), StandardCharsets.UTF_8).split("\n")) {
            int tab = line.indexOf('\t');
            if (tab > 0) names.put(plain(line.substring(0, tab)), plain(line.substring(tab + 1)));
        }
        return names;
    }

    private void write(Map<String, String> names) throws IOException {
        StringBuilder text = new StringBuilder();
        for (Map.Entry<String, String> e : names.entrySet()) text.append(safe(e.getKey())).append('\t').append(safe(e.getValue())).append('\n');
        CloudSaves.write(new File(root, LIST), text.toString().getBytes(StandardCharsets.UTF_8));
    }

    private static String safe(String s) {
        return s.replace("%", "%25").replace("\t", "%09").replace("\n", "%0A");
    }

    private static String plain(String s) {
        return s.replace("%0A", "\n").replace("%09", "\t").replace("%25", "%");
    }

    /** Complete or not there at all, with the dates of the files: they tell which save is in use. */
    private static void copy(File from, File to) throws IOException {
        if (!from.isDirectory()) return;
        File part = new File(to.getPath() + ".part");
        delete(part);
        try {
            copyInto(from, part);
            Files.move(part.toPath(), to.toPath(), StandardCopyOption.ATOMIC_MOVE);
        } catch (IOException e) {
            delete(part);
            throw e;
        }
    }

    private static void copyInto(File from, File to) throws IOException {
        if (!to.mkdirs()) throw new IOException("Cannot create " + to);
        File[] files = from.listFiles();
        if (files == null) throw new IOException("Cannot read " + from);
        for (File f : files) {
            File out = new File(to, f.getName());
            if (f.isDirectory()) copyInto(f, out);
            else Files.copy(f.toPath(), out.toPath(), StandardCopyOption.COPY_ATTRIBUTES);
        }
    }

    private static void delete(File f) {
        File[] files = f.listFiles();
        if (files != null) for (File inside : files) delete(inside);
        f.delete();
    }
}
