import io.github.nelloascioneweb.retrodex.engine.VoidArchive;
import java.io.File;
import java.nio.file.Files;
import java.security.MessageDigest;

/** javac VoidArchive.java VoidArchiveTest.java; java VoidArchiveTest <folder of make-game.mjs> */
public class VoidArchiveTest {
    static void ok(boolean v, String what) {
        if (!v) throw new AssertionError(what);
        System.out.println("ok: " + what);
    }

    static void stops(File game, String code) throws Exception {
        try {
            VoidArchive.unpack(game, (d, t) -> {});
        } catch (VoidArchive.Stop e) {
            ok(e.code.equals(code) && new File(game, "Game.rgssad").exists(), game.getName() + ": " + e.getMessage());
            return;
        }
        throw new AssertionError(game.getName() + " opened");
    }

    public static void main(String[] args) throws Exception {
        File root = new File(args[0]), good = new File(root, "good");
        long[] last = new long[2];
        ok(VoidArchive.unpack(good, (d, t) -> { last[0] = d; last[1] = t; }), "opened");
        ok(last[0] == last[1] && last[1] > 0, "progress reaches the end");
        ok(!new File(good, "Game.rgssad").exists(), "the archive is gone");
        for (String line : Files.readAllLines(new File(root, "expected.txt").toPath())) {
            String name = line.substring(65);
            StringBuilder sha = new StringBuilder();
            for (byte b : MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(new File(good, name).toPath()))) sha.append(String.format("%02x", b));
            ok(sha.toString().equals(line.substring(0, 64)), name);
        }
        ok(new File(good, "Graphics/Characters").list().length == 2 && !new File(good, "graphics/characters/loose.png.x").exists(), "no second folder or file for another letter case");
        ok(!VoidArchive.unpack(good, (d, t) -> {}), "nothing to do the second time");
        stops(new File(root, "no-key"), "ERR_ARCHIVE_KEY");
        stops(new File(root, "no-exe"), "ERR_ARCHIVE_KEY");
        stops(new File(root, "damaged"), "ERR_ARCHIVE_DAMAGED");
        stops(new File(root, "cut"), "ERR_ARCHIVE_DAMAGED");
        stops(new File(root, "outside"), "ERR_ARCHIVE_DAMAGED");
        ok(!new File(root, "outside.txt").exists(), "nothing outside the game");
    }
}
