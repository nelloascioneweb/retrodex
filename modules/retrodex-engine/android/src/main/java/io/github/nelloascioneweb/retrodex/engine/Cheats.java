package io.github.nelloascioneweb.retrodex.engine;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.List;

/**
 * The cheats of a GBA, GB or DS game: "cheats.txt" in the game's folder, written
 * by the app (src/lib/cheats/core.ts has the format). Here they are only read and
 * turned on and off. iPhone, Windows and Mac have the same rules in RetrodexCheats.h.
 */
public final class Cheats {
    public static final String FILE = "cheats.txt";
    private static final String HEAD = "retrodex-cheats 1";

    public static final class Cheat {
        public final String name;
        public final String code;
        public final boolean on;

        Cheat(String name, String code, boolean on) {
            this.name = name;
            this.code = code;
            this.on = on;
        }

        /** The code as the emulators want it: in one line. */
        public String line() {
            return code.replace('\n', '+');
        }
    }

    /** The player has read the warning, and has a copy of the save of before. */
    public final boolean accepted;
    public final List<Cheat> list;

    private Cheats(boolean accepted, List<Cheat> list) {
        this.accepted = accepted;
        this.list = list;
    }

    public static Cheats parse(String text) {
        String[] lines = text.split("\r?\n");
        List<Cheat> list = new ArrayList<>();
        if (!lines[0].startsWith(HEAD)) return new Cheats(false, list);
        for (int i = 1; i < lines.length; ) {
            String head = lines[i++];
            if (!isHead(head)) continue;
            StringBuilder code = new StringBuilder();
            for (; i < lines.length && !isHead(lines[i]); i++) {
                if (lines[i].isEmpty()) continue;
                if (code.length() > 0) code.append('\n');
                code.append(lines[i]);
            }
            list.add(new Cheat(head.substring(2), code.toString(), head.charAt(0) == '+'));
        }
        return new Cheats(lines[0].equals(HEAD + " ok"), list);
    }

    private static boolean isHead(String line) {
        return line.startsWith("+ ") || line.startsWith("- ");
    }

    public String text() {
        StringBuilder out = new StringBuilder(HEAD).append(accepted ? " ok\n" : "\n");
        for (Cheat c : list) out.append(c.on ? "+ " : "- ").append(c.name).append('\n').append(c.code).append('\n');
        return out.toString();
    }

    public int on() {
        int n = 0;
        for (Cheat c : list) if (c.on) n++;
        return n;
    }

    /** The same list with one cheat turned over; from here on the warning counts as read. */
    public Cheats turned(int index) {
        List<Cheat> now = new ArrayList<>(list);
        Cheat c = list.get(index);
        now.set(index, new Cheat(c.name, c.code, !c.on));
        return new Cheats(true, now);
    }

    /** Empty when the game has none, or the file cannot be read. */
    public static Cheats of(File game) {
        try {
            return parse(read(game));
        } catch (IOException e) {
            return parse("");
        }
    }

    public static String read(File game) throws IOException {
        File file = new File(game, FILE);
        return file.isFile() ? new String(Files.readAllBytes(file.toPath()), StandardCharsets.UTF_8) : "";
    }

    public static void write(File game, String text) throws IOException {
        CloudSaves.write(new File(game, FILE), text.getBytes(StandardCharsets.UTF_8));
    }
}
