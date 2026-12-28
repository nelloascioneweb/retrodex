package io.github.nelloascioneweb.retrodex.engine;

import android.content.Context;
import android.util.Log;

import org.json.JSONObject;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

/** Where the saves of an installed game and their safety copies are. */
public final class GameSaves {
    private GameSaves() {}

    public static CloudSaves of(Context context, File game) {
        JSONObject meta = new JSONObject();
        File file = new File(game, "retrodex.json");
        if (file.isFile()) {
            try {
                meta = new JSONObject(new String(Files.readAllBytes(file.toPath()), StandardCharsets.UTF_8));
            } catch (Exception e) {
                Log.w("Retrodex", "Could not read " + file, e);
            }
        }
        String name = InstalledGames.saveFolders(context).of(game);
        return new CloudSaves(
            game,
            new File(new File(context.getFilesDir(), "saves"), name),
            new File(new File(context.getFilesDir(), "save-backups"), name),
            Handheld.INSTANCE.isRomSystem(meta.optString("system", null)),
            Math.max(meta.optLong("importedAt", 0), meta.optLong("patchedAt", 0)));
    }
}
