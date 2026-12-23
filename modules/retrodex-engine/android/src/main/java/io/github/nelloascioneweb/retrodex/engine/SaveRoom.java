package io.github.nelloascioneweb.retrodex.engine;

import java.io.File;
import java.io.IOException;
import java.util.Random;

/**
 * A little space kept aside for the saves: when the storage is full it is given
 * back, and the save of the game still fits. The same in
 * engine/handheld/main.cpp and ios/RetrodexEmulator.mm.
 */
public final class SaveRoom {
    /** A cartridge save is 1 MB at most, and the new one is written next to the old. */
    static final int SIZE = 2 * 1024 * 1024;

    private SaveRoom() {}

    /** At the start of a game. Without space for it nothing is left behind. */
    public static void keep(File room) {
        if (room.length() >= SIZE) return;
        // Not zeros: some storages would not give them any space.
        byte[] data = new byte[SIZE];
        new Random().nextBytes(data);
        try {
            CloudSaves.write(room, data);
        } catch (IOException e) {
            room.delete();
        }
    }

    /** Writes a save, with the space kept aside if there is no other. */
    public static void write(File to, byte[] data, File room) throws IOException {
        try {
            CloudSaves.write(to, data);
        } catch (IOException e) {
            if (!room.delete()) throw e;
            // The space of a deleted file can take a moment to be free.
            for (int i = 0; ; i++) {
                try {
                    Thread.sleep(200);
                    CloudSaves.write(to, data);
                    return;
                } catch (InterruptedException stop) {
                    throw e;
                } catch (IOException again) {
                    if (i == 3) throw again;
                }
            }
        }
    }
}
