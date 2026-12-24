import com.mkxpz.gamepad.PadLayout;
import java.nio.file.*;
import java.util.*;

/** Runs the commands of a script on PadLayout and prints what it answers (see run.sh). */
public class PadTest
{
    static List<String> ids(String s) { return s.equals("*") ? null : Arrays.asList(s.split(",")); }

    public static void main(String[] args) throws Exception
    {
        PadLayout p = null;
        for (String line : Files.readAllLines(Paths.get(args[0]))) {
            String[] a = line.trim().split("\\s+");
            String out = "";
            switch (a[0]) {
                case "screen": p = new PadLayout(d(a[1]), d(a[2]), d(a[3])); continue;
                case "key": p.add(a[1], d(a[2]), d(a[3]), d(a[4]), d(a[5]), a[6].equals("1")); continue;
                case "menu": p.setMenu(d(a[1]), d(a[2]), d(a[3]), d(a[4])); continue;
                case "set": set(p, a[1], a[2].equals("1")); break;
                case "load": p.load(a.length > 1 ? a[1] : ""); break;
                case "begin": out = String.join(",", p.begin(a[1])); break;
                case "move": {
                    PadLayout.Box b = p.startBox();
                    p.move(b.x() + d(a[1]) * p.unit, b.y() + d(a[2]) * p.unit);
                    for (PadLayout.Line l : p.lines)
                        out += String.format(Locale.ROOT, "%c %.1f %.1f %.1f %d,", l.type, l.a, l.b, l.c, l.dashed ? 1 : 0);
                    break;
                }
                case "end": out = "" + p.end(); break;
                case "resize": out = "" + p.resize(ids(a[1]), Integer.parseInt(a[2])); break;
                case "undo": p.undo(); break;
                case "reset": out = "" + p.reset(ids(a[1])); break;
                case "pick": out = "" + p.pick(d(a[1]), d(a[2])); break;
                default: continue;
            }
            for (PadLayout.Key k : p.keys)
                if (k.x - k.w / 2 < -0.01 || k.x + k.w / 2 > p.width + 0.01 || k.y - k.h / 2 < -0.01 || k.y + k.h / 2 > p.height + 0.01)
                    out += " OUTSIDE:" + k.id;
            System.out.println(line.trim() + " -> " + out + " [" + p.save() + "] " + String.join(",", p.clashes()));
        }
    }

    static double d(String s) { return Double.parseDouble(s); }

    static void set(PadLayout p, String what, boolean on)
    {
        if (what.equals("guides")) p.guides = on;
        if (what.equals("snap")) p.snap = on;
        if (what.equals("mirror")) p.mirror = on;
        if (what.equals("group")) p.group = on;
    }
}
