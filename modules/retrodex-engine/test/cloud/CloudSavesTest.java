import io.github.nelloascioneweb.retrodex.engine.CloudSaves;
import io.github.nelloascioneweb.retrodex.engine.GameFingerprint;

import java.io.File;
import java.nio.file.Files;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** java CloudSavesTest <folder made by make-games.rb> <expected.txt> <empty folder> */
public class CloudSavesTest {
    static int checks = 0;

    static void ok(boolean value, String what) {
        checks++;
        if (!value) throw new AssertionError(what);
    }

    static void write(File f, String text, long time) throws Exception {
        f.getParentFile().mkdirs();
        Files.write(f.toPath(), text.getBytes("UTF-8"));
        ok(f.setLastModified(time), "time of " + f);
    }

    static String read(File f) throws Exception {
        return new String(Files.readAllBytes(f.toPath()), "UTF-8");
    }

    static Map<String, byte[]> set(String... pairs) throws Exception {
        Map<String, byte[]> m = new LinkedHashMap<>();
        for (int i = 0; i < pairs.length; i += 2) m.put(pairs[i], pairs[i + 1].getBytes("UTF-8"));
        return m;
    }

    public static void main(String[] args) throws Exception {
        List<String> expected = Files.readAllLines(new File(args[1]).toPath());
        for (String line : expected) {
            String[] p = line.split(" ");
            String fp = GameFingerprint.of(new File(args[0], p[0]));
            ok(fp.equals(p[1]), "fingerprint of " + p[0] + ": " + fp);
        }

        long t = 1_700_000_000_000L;
        File root = new File(args[2]);

        // A game that saves in its own folder.
        File game = new File(root, "games/One"), saves = new File(root, "saves/One"), back = new File(root, "backups/One");
        CloudSaves one = new CloudSaves(game, saves, back, false, t);
        write(new File(game, "Data/Map001.rxdata"), "map", t + 900_000);
        write(new File(game, "Shipped.rxdata"), "ships with the game", t);
        ok(one.list().isEmpty(), "no saves yet");
        write(new File(saves, "Game.rxdata"), "v1", t + 100_000);
        write(new File(saves, "Game_1.rxdata"), "slot 1", t + 100_000);
        ok(one.list().keySet().toString().equals("[Game.rxdata, Game_1.rxdata]"), one.list().toString());
        one.replace(set("Game.rxdata", "v2"));
        ok(read(new File(saves, "Game.rxdata")).equals("v2"), "replaced");
        ok(!new File(saves, "Game_1.rxdata").exists(), "slots follow the chosen save");
        ok(!new File(game, "Game.rxdata").exists(), "game folder untouched");
        ok(read(new File(game, "Shipped.rxdata")).equals("ships with the game"), "shipped file untouched");
        File copy = back.listFiles()[0];
        ok(read(new File(copy, "Game.rxdata")).equals("v1") && read(new File(copy, "Game_1.rxdata")).equals("slot 1"), "backup");

        // An old game that saves next to Game.ini, with a stale copy in the save folder.
        game = new File(root, "games/Two");
        saves = new File(root, "saves/Two");
        CloudSaves two = new CloudSaves(game, saves, new File(root, "backups/Two"), false, t);
        write(new File(saves, "Game.rxdata"), "imported once", t + 100_000);
        write(new File(game, "Game.rxdata"), "played later", t + 200_000);
        ok(read(two.list().get("Game.rxdata")).equals("played later"), "the last one written counts");
        two.replace(set("Game.rxdata", "from the cloud"));
        ok(read(new File(game, "Game.rxdata")).equals("from the cloud"), "written where the game reads");
        ok(read(two.list().get("Game.rxdata")).equals("from the cloud"), "seen as the player's save");

        // First save on a new device: both places, because nobody knows yet.
        game = new File(root, "games/Three");
        game.mkdirs();
        CloudSaves three = new CloudSaves(game, new File(root, "saves/Three"), new File(root, "backups/Three"), false, t);
        three.replace(set("Game.rxdata", "x"));
        ok(new File(game, "Game.rxdata").isFile() && new File(root, "saves/Three/Game.rxdata").isFile(), "both places");
        ok(!new File(root, "backups/Three").exists(), "nothing to back up");

        // Bad names and empty sets change nothing.
        for (String bad : new String[] { "../Game.rxdata", "a\\b.rxdata", "Game.exe", ".rxdata" }) {
            try {
                three.replace(set(bad, "evil"));
                ok(false, "accepted " + bad);
            } catch (java.io.IOException e) {
                checks++;
            }
        }
        try {
            three.replace(Collections.emptyMap());
            ok(false, "accepted nothing");
        } catch (java.io.IOException e) {
            checks++;
        }
        ok(read(new File(game, "Game.rxdata")).equals("x"), "still there");

        // Handheld games: one cartridge save, quick states left alone.
        saves = new File(root, "saves/Gba");
        CloudSaves gba = new CloudSaves(new File(root, "games/Gba"), saves, new File(root, "backups/Gba"), true, t);
        write(new File(saves, "game.sav"), "sram", t);
        write(new File(saves, "quick.state"), "state", t);
        ok(gba.list().keySet().toString().equals("[game.sav]"), "only the cartridge");
        for (int i = 0; i < 8; i++) {
            gba.replace(set("game.sav", "sram" + i));
            Thread.sleep(3);
        }
        ok(read(new File(saves, "quick.state")).equals("state"), "quick state untouched");
        ok(new File(root, "backups/Gba").listFiles().length == 5, "five backups");
        System.out.println(checks + " checks passed");
    }
}
