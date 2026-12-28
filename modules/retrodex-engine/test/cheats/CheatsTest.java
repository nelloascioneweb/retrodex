import io.github.nelloascioneweb.retrodex.engine.Cheats;

import java.io.File;
import java.nio.file.Files;

/** The same list as in engine/handheld/test/cheats-list.cpp and desktop/test/cheats.test.mjs. */
public class CheatsTest {
    private static void check(String what, boolean ok) {
        System.out.println((ok ? "ok   " : "FAIL ") + what);
        if (!ok) System.exit(1);
    }

    public static void main(String[] args) throws Exception {
        String text = "retrodex-cheats 1 ok\n+ Money \u00e9\n82025840 270F\n- Walk\n509197D3 542975F4\n78DA95DF 44018CB4\n";
        Cheats all = Cheats.parse(text);
        check("two cheats, one on", all.accepted && all.list.size() == 2 && all.on() == 1);
        check("the same text again", all.text().equals(text));
        check("lines in one code", all.list.get(1).line().equals("509197D3 542975F4+78DA95DF 44018CB4"));
        Cheats now = all.turned(0).turned(1);
        check("turned over", now.on() == 1 && now.text().contains("- Money") && now.text().contains("+ Walk") && all.on() == 1);
        check("lines of Windows", Cheats.parse("retrodex-cheats 1\r\n+ A\r\n82025840 270F\r\n").text().equals("retrodex-cheats 1\n+ A\n82025840 270F\n"));
        check("nothing, or another file", Cheats.parse("").list.isEmpty() && Cheats.parse("+ A\n82025840 270F\n").list.isEmpty());
        check("not accepted yet", !Cheats.parse("retrodex-cheats 1\n- A\n82025840 270F\n").accepted);
        File game = Files.createTempDirectory("game").toFile();
        check("a game without", Cheats.of(game).list.isEmpty() && Cheats.read(game).isEmpty());
        Cheats.write(game, now.text());
        check("written and read", Cheats.of(game).text().equals(now.text()) && game.list().length == 1);
    }
}
