import io.github.nelloascioneweb.retrodex.engine.CloudSaves;
import io.github.nelloascioneweb.retrodex.engine.ResumePoint;
import io.github.nelloascioneweb.retrodex.engine.SaveFolders;
import io.github.nelloascioneweb.retrodex.engine.SaveRoom;
import io.github.nelloascioneweb.retrodex.engine.GameFingerprint;
import io.github.nelloascioneweb.retrodex.engine.VersionFacts;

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

        // The lines that may say a version: the same on every device.
        List<String> lines = new java.util.ArrayList<>();
        for (String l : VersionFacts.code(new File(args[0], "v"))) lines.add("code " + l);
        for (String l : VersionFacts.texts(new File(args[0], "v"))) lines.add("text " + l);
        for (String l : VersionFacts.rom(new File(args[0], "v.gba"))) lines.add("rom " + l);
        ok(lines.equals(Files.readAllLines(new File(new File(args[1]).getAbsoluteFile().getParentFile(), "versions-expected.txt").toPath())), "versions: " + lines);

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
        ok(read(new File(game, "Game.rxdata")).equals("v2"), "also where an old game reads");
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
        ok(gba.copies().size() == 6, "six copies");

        // Safety copies: only when something changed, the last of each day, back in use when asked.
        saves = new File(root, "saves/Safe");
        back = new File(root, "backups/Safe");
        game = new File(root, "games/Safe");
        game.mkdirs();
        CloudSaves safe = new CloudSaves(game, saves, back, false, t);
        safe.snapshot();
        ok(safe.copies().isEmpty(), "nothing to copy");
        write(new File(saves, "Game.rxdata"), "good", t + 100_000);
        safe.snapshot();
        safe.snapshot();
        ok(safe.copies().size() == 1, "one copy of the same save");
        ok(CloudSaves.filesOf(safe.copies().get(0)).get(0).lastModified() == t + 100_000, "the copy keeps its date");
        write(new File(saves, "Game.rxdata"), "damaged", t + 200_000);
        safe.restore(safe.copies().get(0).getName());
        ok(read(new File(saves, "Game.rxdata")).equals("good"), "restored");
        ok(read(new File(safe.copies().get(0), "Game.rxdata")).equals("damaged"), "what was there is a copy too");
        for (int day = 1; day <= 12; day++)
            for (int n = 0; n < 2; n++) write(new File(back, (t + day * 86_400_000L + n) + "/Game.rxdata"), day + "." + n, t);
        write(new File(saves, "Game.rxdata"), "today", t + 300_000);
        safe.snapshot();
        ok(safe.copies().size() == 10, "last six and seven days: " + safe.copies());
        write(new File(back, "part/Game.rxdata"), "half a copy", t);
        ok(safe.copies().size() == 10, "a copy left halfway does not count");
        try {
            safe.restore("part");
            ok(false, "restored half a copy");
        } catch (java.io.IOException e) {
            checks++;
        }

        // A patch, or the game again, over a game that saves next to Game.ini.
        game = new File(root, "games/Patched");
        saves = new File(root, "saves/Patched");
        write(new File(game, "Game.rxdata"), "forty hours", t + 100_000);
        CloudSaves before = new CloudSaves(game, saves, new File(root, "backups/Patched"), false, t);
        Map<File, CloudSaves.Kept> beside = before.protect();
        write(new File(game, "Game.rxdata"), "ships with the patch", t + 500_000);
        CloudSaves.giveBack(beside);
        CloudSaves after = new CloudSaves(game, saves, new File(root, "backups/Patched"), false, System.currentTimeMillis());
        ok(read(new File(game, "Game.rxdata")).equals("forty hours"), "the game still finds the save");
        ok(read(after.list().get("Game.rxdata")).equals("forty hours"), "still the player's save");

        // A file of the game replaced by a save from the cloud is kept as well.
        game = new File(root, "games/Hidden");
        write(new File(game, "Game.rxdata"), "looks old", t);
        CloudSaves hidden = new CloudSaves(game, new File(root, "saves/Hidden"), new File(root, "backups/Hidden"), false, t);
        hidden.replace(set("Game.rxdata", "cloud"));
        ok(read(new File(hidden.copies().get(0), "Game.rxdata")).equals("looks old"), "kept before replacing");

        // Seen on 22/12/2026: a save only in the save folder, for a game that reads next to Game.ini.
        game = new File(root, "games/Left");
        game.mkdirs();
        saves = new File(root, "saves/Left");
        write(new File(saves, "Game.rxdata"), "left", t + 100_000);
        CloudSaves left = new CloudSaves(game, saves, new File(root, "backups/Left"), false, t + 200_000);
        left.snapshot();
        left.restore(left.copies().get(0).getName());
        ok(read(new File(game, "Game.rxdata")).equals("left"), "restored where the game reads");
        left.replace(set("Game.rxdata", "cloud", "Game_1.rxdata", "slot"));
        ok(read(new File(game, "Game.rxdata")).equals("cloud"), "downloaded where the game reads");
        left.replace(set("Game.rxdata", "cloud"));
        ok(left.list().size() == 1 && !new File(game, "Game_1.rxdata").exists(), "no slot comes back from the other place");
        left.add(set("Game_2.rxdata", "by hand"));
        ok(left.list().size() == 2 && read(new File(game, "Game_2.rxdata")).equals("by hand"), "added next to the others");

        // Both places have the player's save: a patch must not touch either.
        beside = left.protect();
        write(new File(game, "Game.rxdata"), "ships with the patch", System.currentTimeMillis());
        left.installed(beside);
        CloudSaves.giveBack(beside);
        ok(read(new File(game, "Game.rxdata")).equals("cloud"), "the game still finds it");
        ok(left.list().size() == 2, "still the player's");

        // Left by a deleted game: a safety copy, then a clean start.
        saves = new File(root, "saves/Again");
        game = new File(root, "games/Again");
        write(new File(saves, "Game.rxdata"), "old playthrough", t);
        write(new File(game, "Sample.rxdata"), "ships with the game", t);
        long now = System.currentTimeMillis();
        CloudSaves again = new CloudSaves(game, saves, new File(root, "backups/Again"), false, now);
        again.installed(Collections.emptyMap());
        again.shelve();
        ok(again.list().isEmpty() && again.copies().size() == 1, "shelved: " + again.list());
        // Right after the import, or with the clock moved back: still the player's.
        write(new File(game, "Game.rxdata"), "first minute", now + 1_000);
        ok(again.list().size() == 1, "seen in the first minute");
        write(new File(game, "Game.rxdata"), "clock moved back", now - 86_400_000L);
        ok(read(again.list().get("Game.rxdata")).equals("clock moved back"), "seen with the clock moved back");
        write(new File(saves, "Game.rxdata"), "written in the future", now + 86_400_000L);
        ok(read(again.list().get("Game.rxdata")).equals("clock moved back"), "a date in the future is not the newest");
        again.replace(set("Game.rxdata", "cloud"));
        ok(again.copies().size() == 3, "two files with the same name: both kept");

        // Seen on 22/12/2026: put back today, played with the clock a day behind, then the clock put right.
        game = new File(root, "games/Clock");
        game.mkdirs();
        saves = new File(root, "saves/Clock");
        CloudSaves clock = new CloudSaves(game, saves, new File(root, "backups/Clock"), false, now - 1_000_000);
        write(new File(game, "Sample.rxdata"), "ships with the game", now - 2_000_000);
        clock.replace(set("Game.rxdata", "put back"));
        ok(clock.list().size() == 1, "what ships with a game of an older Retrodex stays out");
        write(new File(game, "Game.rxdata"), "played after", now - 86_400_000L);
        ok(read(clock.list().get("Game.rxdata")).equals("played after"), "the file the game wrote, not the later date");
        // A patch: the order stays, and the next save is still seen.
        beside = clock.protect();
        clock.installed(beside);
        CloudSaves.giveBack(beside);
        ok(read(clock.list().get("Game.rxdata")).equals("played after"), "still after a patch");
        write(new File(game, "Game.rxdata"), "played again", now - 172_800_000L);
        ok(read(clock.list().get("Game.rxdata")).equals("played again"), "and the one after");
        // A game that saves in the save folder: the other copy is old, also after a patch.
        clock.replace(set("Game.rxdata", "put back"));
        write(new File(saves, "Game.rxdata"), "in the folder", now - 86_400_000L);
        beside = clock.protect();
        clock.installed(beside);
        CloudSaves.giveBack(beside);
        ok(read(clock.list().get("Game.rxdata")).equals("in the folder"), "the old copy next to Game.ini does not win");

        // Installed by an older Retrodex with the clock ahead.
        game = new File(root, "games/Ahead");
        write(new File(game, "Game.rxdata"), "played", now);
        ok(new CloudSaves(game, new File(root, "saves/Ahead"), new File(root, "backups/Ahead"), false, now + 86_400_000L).list().size() == 1,
            "seen even if the import looks like tomorrow");

        // Where a GBA or DS game was left: only while its save is the one of then.
        File point = new File(root, "resume.state"), sav = new File(root, "game.sav");
        byte[] state = "the console".getBytes("UTF-8");
        write(sav, "first", now);
        CloudSaves.write(point, ResumePoint.seal(state, sav));
        ok(java.util.Arrays.equals(state, ResumePoint.open(point, sav, now)), "goes on");
        point.setLastModified(now - 86_400_000L);
        ok(java.util.Arrays.equals(state, ResumePoint.open(point, sav, now)), "goes on, whatever the dates");
        write(sav, "later", now);
        point.setLastModified(now + 86_400_000L);
        ok(ResumePoint.open(point, sav, now) == null, "a later save wins over a point dated tomorrow");
        CloudSaves.write(point, state);
        point.setLastModified(now - 60_000);
        ok(ResumePoint.open(point, sav, now) == null, "of before, older");
        point.setLastModified(now);
        ok(java.util.Arrays.equals(state, ResumePoint.open(point, sav, now)), "of before, newer");
        CloudSaves.write(point, state);
        point.setLastModified(now + 86_400_000L);
        ok(java.util.Arrays.equals(state, ResumePoint.open(point, sav, now)), "of before, dated tomorrow");
        write(sav, "saved after going on", now);
        point.setLastModified(now + 86_400_000L);
        ok(ResumePoint.open(point, sav, now) == null, "a save made after going on from it wins");
        sav.delete();
        CloudSaves.write(point, ResumePoint.seal(state, sav));
        ok(java.util.Arrays.equals(state, ResumePoint.open(point, sav, 0)), "never saved");
        write(sav, "first save", now - 86_400_000L);
        ok(ResumePoint.open(point, sav, now - 86_400_000L) == null, "saved for the first time after");

        // Storage full: the space kept aside is given back and the save is tried again.
        File room = new File(root, "save-room"), nowhere = new File(root, "missing/game.sav");
        SaveRoom.keep(room);
        ok(room.length() == 2 * 1024 * 1024, "room kept");
        SaveRoom.write(sav, state, room);
        ok(room.isFile() && java.util.Arrays.equals(state, java.nio.file.Files.readAllBytes(sav.toPath())), "not touched without need");
        try {
            SaveRoom.write(nowhere, state, room);
            ok(false, "a save that cannot be written says so");
        } catch (java.io.IOException e) {
            ok(!room.exists(), "the room was given back first");
        }

        // Any order of playing, putting saves back and patching, with a clock that
        // jumps, for a game that writes in one place or the other: the player's
        // last save is always the one in use, where the game reads it.
        for (int seed = 0; seed < 60; seed++) {
            java.util.Random r = new java.util.Random(seed);
            boolean nextToGame = r.nextBoolean(), old = r.nextBoolean();
            game = new File(root, "games/R" + seed);
            saves = new File(root, "saves/R" + seed);
            write(new File(game, "Sample.rxdata"), "ships with the game", now - 9_000_000_000L);
            CloudSaves any = new CloudSaves(game, saves, new File(root, "backups/R" + seed), false, now - 8_000_000_000L);
            if (!old) any.installed(Collections.emptyMap());
            File reads = new File(nextToGame ? game : saves, "Game.rxdata");
            String last = null;
            for (int n = 0; n < 40; n++) {
                String text = seed + " " + n + (r.nextBoolean() ? " longer" : "");
                switch (r.nextInt(4)) {
                    case 0:
                    case 1:
                        // As the app does: a safety copy, then the game starts and saves.
                        any.snapshot();
                        write(reads, last = text, now + (r.nextInt(21) - 10) * 43_200_000L + n);
                        break;
                    case 2:
                        any.replace(set("Game.rxdata", last = text));
                        break;
                    default:
                        Map<File, CloudSaves.Kept> aside = any.protect();
                        write(new File(game, "Game.rxdata"), "of the patch", now);
                        any.installed(aside);
                        CloudSaves.giveBack(aside);
                        if (last == null) last = nextToGame ? "of the patch" : null;
                }
                if (last == null || last.equals("of the patch")) continue;
                ok(read(any.list().get("Game.rxdata")).equals(last), "seed " + seed + " step " + n + ": " + read(any.list().get("Game.rxdata")) + ", not " + last);
                ok(read(reads).equals(last), "seed " + seed + " step " + n + ": the game reads " + read(reads) + ", not " + last);
            }
        }
        sameNames(new File(root, "files"));
        System.out.println(checks + " checks passed");
    }

    /** Games with the same folder name inside (SaveFolders): each has its own saves. */
    static void sameNames(File files) throws Exception {
        long t = 1_700_000_000_000L;
        File games = new File(files, "games"), usb = new File(files, "usb");
        SaveFolders folders = new SaveFolders(files, java.util.Arrays.asList(games, usb), () -> {
            java.util.List<File> all = new java.util.ArrayList<>();
            for (File dir : new File[] { games, usb }) {
                File[] tops = dir.listFiles();
                if (tops == null) continue;
                for (File top : tops) all.add(new File(top, "Game.ini").isFile() ? top : top.listFiles()[0]);
            }
            return all;
        });
        File red = add(games, "Red/Game"), blue = add(games, "Blue/Game"), alone = add(games, "Alone");
        write(new File(files, "saves/Game/Game.rxdata"), "shared", t);
        write(new File(files, "saves/Game/retrodex-placed.txt"), "6 " + t + " Game.rxdata", t);
        write(new File(files, "save-backups/Game/123/Game.rxdata"), "older", t - 1000);
        write(new File(files, "art/Game/hero-1.png"), "picture", t);
        write(new File(files, "saves/Alone/Game.rxdata"), "alone", t);
        ok(folders.of(alone).equals("Alone"), "a game with a name of its own keeps its folder");
        ok(folders.of(blue).equals("Game") && folders.of(red).equals("Game 2"), "two games, two folders");
        for (String n : new String[] { "Game", "Game 2" }) {
            File saved = new File(files, "saves/" + n + "/Game.rxdata");
            ok(read(saved).equals("shared") && new File(files, "saves/" + n + "/retrodex-placed.txt").isFile(), n + ": nothing lost");
            ok(saved.lastModified() == t, n + ": with its date");
            ok(read(new File(files, "save-backups/" + n + "/123/Game.rxdata")).equals("older")
                && read(new File(files, "art/" + n + "/hero-1.png")).equals("picture"), n + ": copies and pictures");
        }
        File green = add(games, "Green/Game");
        ok(folders.of(green).equals("Game 3") && !new File(files, "saves/Game 3").exists(), "a new game starts with no saves of others");
        add(games, "Yellow/Game 4");
        ok(folders.of(add(games, "Pink/Game")).equals("Game 5"), "never the name of another game");
        ok(folders.of(add(usb, "Pink/Game")).equals("Game 6"), "also copied by hand with the same name");
        // Deleted, with its saves: the same game finds its folder again.
        delete(new File(games, "Red"));
        delete(new File(files, "saves/Game 2"));
        ok(folders.of(add(games, "Red/Game")).equals("Game 2"), "added again");
        delete(new File(games, "Blue"));
        ok(folders.of(add(games, "White/Game")).equals("Game 7"), "saves still there are never given away");
        delete(new File(files, "saves/Game"));
        ok(folders.of(add(games, "Black/Game")).equals("Game 8") && read(new File(files, "save-backups/Game 8/123/Game.rxdata")).equals("older"),
            "safety copies of a deleted game: offered to a new one");
        ok(folders.of(add(games, "Blue/Game")).equals("Game") && read(new File(files, "save-backups/Game/123/Game.rxdata")).equals("older"),
            "and still there when it comes back");
        delete(new File(games, "Blue"));
        delete(new File(files, "save-backups/Game"));
        ok(folders.of(add(games, "Violet/Game")).equals("Game"), "the name of a deleted game that left nothing is free");
        ok(folders.isOwn(red) && !folders.isOwn(new File(games, "Never/Game")), "own");

        // One writes, or puts a save back with other slots: the other does not notice.
        CloudSaves one = of(files, folders, red), two = of(files, folders, green);
        two.replace(set("Game.rxdata", "green", "Game_1.rxdata", "green 1"));
        one.replace(set("Game.rxdata", "red"));
        ok(read(two.list().get("Game.rxdata")).equals("green") && two.list().size() == 2, "apart");

        // Stopped half way, or with no space: the next time goes on, and until then nothing changes.
        File half = new File(files, "half"), roots = new File(half, "games");
        File a = add(roots, "A/Game"), b = add(roots, "B/Game");
        write(new File(half, "saves/Game/Game.rxdata"), "shared", t);
        File blocked = new File(half, SaveFolders.LIST);
        blocked.mkdirs();
        write(new File(blocked, "x"), "in the way", t);
        SaveFolders later = new SaveFolders(half, Collections.singletonList(roots), () -> java.util.Arrays.asList(a, b));
        try {
            later.of(a);
            ok(false, "a list that cannot be read is never guessed");
        } catch (java.io.UncheckedIOException e) {
            ok(read(new File(half, "saves/Game/Game.rxdata")).equals("shared"), "untouched");
        }
        delete(blocked);
        // A safety copy that cannot be read: nothing half done stays, at any try.
        File broken = new File(half, "save-backups/Game/5/Game.rxdata");
        broken.getParentFile().mkdirs();
        Files.createSymbolicLink(broken.toPath(), new File(half, "missing").toPath());
        for (int i = 0; i < 3; i++) ok(later.of(a).equals("Game") && later.of(b).equals("Game") && !later.isOwn(a), "shared as before");
        ok(new File(half, "saves").list().length == 1 && new File(half, "save-backups").list().length == 1, "nothing left behind");
        delete(broken);
        write(new File(half, "saves/Game 2.part/Game.rxdata"), "left half way", t);
        ok(later.of(b).equals("Game 2") && later.of(a).equals("Game"), "goes on");
        ok(read(new File(half, "saves/Game 2/Game.rxdata")).equals("shared"), "complete");
    }

    static CloudSaves of(File files, SaveFolders folders, File game) {
        String name = folders.of(game);
        return new CloudSaves(game, new File(files, "saves/" + name), new File(files, "save-backups/" + name), false, 0);
    }

    static File add(File root, String path) throws Exception {
        write(new File(root, path + "/Game.ini"), "[Game]", 1_700_000_000_000L);
        return new File(root, path);
    }

    static void delete(File f) {
        File[] files = f.listFiles();
        if (files != null) for (File inside : files) delete(inside);
        f.delete();
    }
}
