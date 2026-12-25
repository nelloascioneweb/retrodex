package io.github.nelloascioneweb.retrodex.engine

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ProcessLifecycleOwner
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

private const val TITLE = "retrodex.title"
private const val BODY = "retrodex.body"
private const val CHANNEL = "retrodex.channel"
private const val OPEN = "retrodex.open"

/**
 * Notifications ("the problem you reported is fixed", "a new version is out"),
 * used by src/lib/notifications.ts.
 */
object Notifications {
  /** What the tapped notification is about ("reports" or "versions"), until the app asks. */
  @Volatile private var opened: String? = null

  /** Told when a notification arrives while the app is on screen: nothing is shown then. */
  @Volatile var onArrived: ((String) -> Unit)? = null

  fun takeOpened(): String? = opened.also { opened = null }

  internal fun setOpened(what: String) {
    opened = what
  }

  /** False on phones without Google's services, and in a build without google-services.json. */
  fun available(context: Context): Boolean = try {
    FirebaseApp.getApps(context).isNotEmpty() &&
      context.packageManager.getApplicationInfo("com.google.android.gms", 0).enabled
  } catch (e: Exception) {
    false
  }

  /** The app is on screen: not the case during a game, which is another process. */
  internal fun appOnScreen() = ProcessLifecycleOwner.get().lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)

  internal fun show(context: Context, what: String, title: String, body: String) {
    if (Build.VERSION.SDK_INT >= 33 &&
      ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
    ) return
    val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    // The app makes the channels, with their names, when the player says yes.
    if (Build.VERSION.SDK_INT >= 26 && manager.getNotificationChannel(what) == null) {
      manager.createNotificationChannel(NotificationChannel(what, "Retrodex", NotificationManager.IMPORTANCE_DEFAULT))
    }
    val open = Intent(context, NotificationOpenActivity::class.java).putExtra(OPEN, what)
      .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    val tap = PendingIntent.getActivity(
      context, what.hashCode(), open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
    // The icon and its colour come from expo-notifications' settings in app.json.
    val meta = context.packageManager.getApplicationInfo(context.packageName, PackageManager.GET_META_DATA).metaData
    val icon = meta?.getInt("com.google.firebase.messaging.default_notification_icon") ?: 0
    val color = meta?.getInt("com.google.firebase.messaging.default_notification_color") ?: 0
    val built = NotificationCompat.Builder(context, what)
      .setSmallIcon(if (icon != 0) icon else context.applicationInfo.icon)
      .apply { if (color != 0) setColor(ContextCompat.getColor(context, color)) }
      .setContentTitle(title)
      .setContentText(body)
      .setStyle(NotificationCompat.BigTextStyle().bigText(body))
      .setContentIntent(tap)
      .setAutoCancel(true)
      .build()
    // One for each kind: a newer one takes the place of the one before.
    manager.notify(what, 0, built)
  }
}

/**
 * Receives the notifications, in place of the one of expo-notifications.
 *
 * Google's library shows by itself those that arrive with the app in the
 * background, which is also the case during a game. Its tap opens the app with
 * FLAG_ACTIVITY_CLEAR_TOP: Android closes the running game, and what was not
 * saved is lost. Here every notification passes through onMessageReceived
 * and its tap only brings Retrodex, game included, back to the front.
 */
class NotificationService : FirebaseMessagingService() {
  override fun handleIntent(intent: Intent) {
    val extras = intent.extras
    val title = extras?.getString("gcm.n.title") ?: extras?.getString("gcm.notification.title")
    if (title != null) {
      intent.putExtra(TITLE, title)
      intent.putExtra(BODY, extras?.getString("gcm.n.body") ?: extras?.getString("gcm.notification.body"))
      intent.putExtra(CHANNEL, extras?.getString("gcm.n.android_channel_id") ?: extras?.getString("gcm.notification.android_channel_id"))
      extras?.keySet()?.filter { it.startsWith("gcm.n.") || it.startsWith("gcm.notification.") }?.forEach(intent::removeExtra)
    }
    super.handleIntent(intent)
  }

  override fun onMessageReceived(message: RemoteMessage) {
    val data = message.data
    val title = data[TITLE] ?: data["title"] ?: return
    val what = if ((data[CHANNEL] ?: data["channelId"]) == "versions") "versions" else "reports"
    val onArrived = Notifications.onArrived
    if (Notifications.appOnScreen() && onArrived != null) onArrived(what)
    else Notifications.show(this, what, title, data[BODY] ?: data["message"] ?: "")
  }
}

/** A tapped notification: back to Retrodex as it was left (a running game stays open). */
class NotificationOpenActivity : Activity() {
  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    Notifications.setOpened(intent.getStringExtra(OPEN) ?: "reports")
    try {
      val tasks = (getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).appTasks
      val app = packageManager.getLaunchIntentForPackage(packageName)
      val task = tasks.firstOrNull { t -> t.taskInfo?.let { it.numActivities > 0 && it.baseIntent.component == app?.component } == true }
      if (task != null) task.moveToFront() else if (app != null) startActivity(app)
    } catch (e: Exception) {
      Log.w("Retrodex", "Could not open the app from the notification", e)
    }
    finish()
  }
}
