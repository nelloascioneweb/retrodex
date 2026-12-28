import com.mkxpz.gamepad.DsScreens;
import com.mkxpz.gamepad.PadLayout;
import java.nio.file.*;
import java.util.*;

/** Runs the commands of a script on DsScreens and prints what it answers (see run.sh). */
public class DsTest
{
    public static void main(String[] args) throws Exception
    {
        DsScreens p = null;
        for (String line : Files.readAllLines(Paths.get(args[0]))) {
            String[] a = line.trim().split("\\s+");
            String out = "";
            switch (a[0]) {
                case "screen": p = new DsScreens(d(a[1]), d(a[2]), d(a[3]), d(a[4])); continue;
                case "upright": p = DsScreens.upright(d(a[1]), d(a[2]), d(a[3]), d(a[4])); continue;
                case "home": p.setHome(i(a[1]), d(a[2]), d(a[3]), d(a[4])); continue;
                case "set": if (a[1].equals("guides")) p.guides = a[2].equals("1"); else p.snap = a[2].equals("1"); break;
                case "load": p.load(a.length > 1 ? a[1] : ""); break;
                case "pick": out = p.pick(d(a[1]), d(a[2]), i(a[3])) + ""; break;
                case "begin": p.begin(i(a[1]), a[2].equals("1")); break;
                case "move":
                    p.move(d(a[1]) * p.unit, d(a[2]) * p.unit);
                    for (PadLayout.Line l : p.lines)
                        out += String.format(Locale.ROOT, "%c %d,", l.type, t(l.a));
                    out += (p.isBad(0) ? "bad0" : "") + (p.isBad(1) ? "bad1" : "");
                    break;
                case "end": out = p.end() ? "1" : "0"; break;
                case "resize": out = "" + p.resize(i(a[1]), i(a[2])); break;
                case "mirror": p.setMirror(a[1].equals("1")); break;
                case "flip": p.flip(); break;
                case "undo": p.undo(); break;
                case "reset": p.reset(); break;
                default: continue;
            }
            for (int k = 0; k < p.count; k++) {
                DsScreens.Rect r = p.get(k);
                if (r.x < -0.01 || r.y < -0.01 || r.right() > p.width + 0.01 || r.bottom() > p.height + 0.01)
                    out += " OUTSIDE:" + k;
            }
            DsScreens.Rect u = p.get(0), t = p.count == 2 ? p.get(1) : new DsScreens.Rect(0, 0, 0);
            if (p.count == 2 && !a[0].equals("move") && Math.min(u.right(), t.right()) - Math.max(u.x, t.x) > 1.01 * p.unit
                && Math.min(u.bottom(), t.bottom()) - Math.max(u.y, t.y) > 1.01 * p.unit)
                out += " OVER";
            // What is saved must come back the same.
            String s = p.save();
            System.out.println(line.trim() + " -> " + out + " [" + s + "] "
                + String.format(Locale.ROOT, "%d,%d,%d %d,%d,%d %d %d %d", t(u.x), t(u.y), t(u.w), t(t.x), t(t.y), t(t.w), p.percent(0), p.count == 2 ? p.percent(1) : 0, p.canUndo() ? 1 : 0) + (p.isMirror() ? " mirror" : ""));
        }
    }

    /** In tenths: printf rounds a half its own way in each language. */
    static long t(double v) { return (long) Math.floor(v * 10 + 0.5); }
    static double d(String s) { return Double.parseDouble(s); }
    static int i(String s) { return Integer.parseInt(s); }
}
