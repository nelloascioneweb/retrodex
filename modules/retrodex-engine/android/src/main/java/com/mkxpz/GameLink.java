package com.mkxpz;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.os.IBinder;
import android.util.Log;

import java.io.File;

/**
 * Keeps the app's process awake while a game is on screen.
 *
 * Games run in their own process: the app behind them is put to sleep by
 * Android, so a save made in the game would reach the cloud only after going
 * back to the Library. While the game holds this link the app can notice a new
 * save and copy it at once (io.github...engine.GameWatchService).
 *
 * Only with cloud saves on: without the marker file nothing is linked.
 */
public final class GameLink {
    private static final String TAG = "RetrodexGameLink";
    /** Written by the app (filesDir/retrodex) before the game starts, removed when it ends. */
    public static final String MARKER = "watching";
    private static final String SERVICE = "io.github.nelloascioneweb.retrodex.engine.GameWatchService";

    private static ServiceConnection link;

    private GameLink() {}

    public static synchronized void start(Context context) {
        if (link != null || !new File(new File(context.getFilesDir(), "retrodex"), MARKER).isFile()) return;
        ServiceConnection c = new ServiceConnection() {
            @Override public void onServiceConnected(ComponentName name, IBinder binder) {}
            @Override public void onServiceDisconnected(ComponentName name) {}
        };
        try {
            // No BIND_AUTO_CREATE: if Android had to close the app to give the
            // game more memory, it must stay closed.
            context.bindService(new Intent().setClassName(context, SERVICE), c, Context.BIND_IMPORTANT);
            link = c;
        } catch (Exception e) {
            Log.w(TAG, "No link with the app", e);
        }
    }

    public static synchronized void stop(Context context) {
        if (link == null) return;
        try {
            context.unbindService(link);
        } catch (Exception e) {
            Log.w(TAG, "Link already closed", e);
        }
        link = null;
    }
}
