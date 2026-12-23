package io.github.nelloascioneweb.retrodex.engine

import android.app.Activity
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Binder
import android.os.Bundle
import android.os.IBinder
import android.util.Log
import com.mkxpz.GameLink
import java.io.File

/** Does nothing by itself: a running game holds on to it, see [GameLink]. */
class GameWatchService : Service() {
  private val binder = Binder()
  override fun onBind(intent: Intent?): IBinder = binder
  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_NOT_STICKY
}

/** Notices when the game being played writes a save. */
class GameWatch(private val context: Context, private val changed: (String) -> Unit) {
  private var thread: Thread? = null

  private fun marker(): File = File(File(context.filesDir, "retrodex").apply { mkdirs() }, GameLink.MARKER)

  /** Call while the app is still on screen, just before the game opens. */
  @Synchronized
  fun start(path: String, saves: CloudSaves) {
    stop()
    marker().writeText("1")
    try {
      context.startService(Intent(context, GameWatchService::class.java))
    } catch (e: Exception) {
      Log.w(TAG, "Saves will be copied after the game", e)
    }
    thread = Thread({
      try {
        var sent = signature(saves)
        var before = sent
        while (true) {
          Thread.sleep(POLL_MS)
          val now = signature(saves)
          // Two equal looks in a row: the game has finished writing.
          if (now == before && now != sent) {
            sent = now
            changed(path)
          }
          before = now
        }
      } catch (e: InterruptedException) {
        // The game ended.
      }
    }, "retrodex-saves").apply { isDaemon = true; start() }
  }

  @Synchronized
  fun stop() {
    thread?.interrupt()
    thread = null
    marker().delete()
    try {
      context.stopService(Intent(context, GameWatchService::class.java))
    } catch (e: Exception) {
      // Not running.
    }
  }

  private fun signature(saves: CloudSaves): String =
    saves.list().entries.joinToString("|") { (name, f) -> "$name:${f.length()}:${f.lastModified()}" }

  private companion object {
    const val TAG = "RetrodexGameWatch"
    const val POLL_MS = 4_000L
  }
}

/**
 * Receives retrodex-login://auth when the browser finishes the sign-in, hands
 * it to the app and closes the browser page on top of it. The code inside is
 * useless to anyone but the app that started the login (PKCE).
 */
class LoginReturnActivity : Activity() {
  override fun onCreate(state: Bundle?) {
    super.onCreate(state)
    last = intent?.dataString
    listener?.invoke()
    packageManager.getLaunchIntentForPackage(packageName)?.let {
      startActivity(it.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP))
    }
    finish()
  }

  companion object {
    @Volatile private var last: String? = null
    @Volatile var listener: (() -> Unit)? = null

    /** The address that came back, once. */
    fun take(): String? = last.also { last = null }
  }
}
