package io.github.nelloascioneweb.retrodex.engine;

import java.io.File;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Arrays;

/**
 * resume.state: where the player left a GBA or DS game. It goes on from there
 * only while the save of the game is the one of that moment: a save made after
 * wins, whatever the clock said. For this the file ends with a mark of
 * game.sav. The same in engine/handheld/main.cpp and ios/RetrodexEmulator.mm.
 */
public final class ResumePoint {
    private static final byte[] NAME = "RDXSAVE1".getBytes(StandardCharsets.US_ASCII);
    private static final int TAIL = NAME.length + 8;
    /** Files of before, without the mark: a point this much older than the save still counts. */
    private static final long SLACK_MS = 5_000L;

    private ResumePoint() {}

    public static byte[] seal(byte[] state, File save) throws IOException {
        return ByteBuffer.allocate(state.length + TAIL).put(state).put(NAME).putLong(mark(save)).array();
    }

    /** The state to go on from, or null when the game must start from its own save. */
    public static byte[] open(File file, File save, long newestSave) throws IOException {
        if (!file.isFile()) return null;
        byte[] data = Files.readAllBytes(file.toPath());
        int end = data.length - TAIL;
        boolean marked = end > 0 && Arrays.equals(NAME, Arrays.copyOfRange(data, end, end + NAME.length));
        long then = marked ? ByteBuffer.wrap(data, end + NAME.length, 8).getLong() : 0, now = mark(save);
        boolean good = marked && (then != 0 || now != 0) ? then == now : file.lastModified() + SLACK_MS >= newestSave;
        if (!good || data.length == 0) return null;
        if (marked) return Arrays.copyOf(data, end);
        // From now on a save made after wins, even if this point is dated tomorrow.
        try {
            CloudSaves.write(file, seal(data, save));
        } catch (IOException e) {
            // No room: the point is still good, and stays as it was.
        }
        return data;
    }

    /** FNV-1a of the file; 0 without one. */
    private static long mark(File save) throws IOException {
        if (!save.isFile() || save.length() == 0) return 0;
        long hash = 0xcbf29ce484222325L;
        for (byte b : Files.readAllBytes(save.toPath())) hash = (hash ^ (b & 0xff)) * 0x100000001b3L;
        return hash;
    }
}
