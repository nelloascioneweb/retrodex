package io.github.nelloascioneweb.retrodex.engine

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File
import java.io.IOException
import java.net.URL

/** FileProvider of its own, so it never clashes with other libraries' providers. */
class UpdateFileProvider : FileProvider()

/**
 * New Retrodex APKs (published on GitHub Releases): download, check and hand
 * over to Android's installer, which always asks the user to confirm.
 * Used by src/lib/app-updates.ts.
 */
object AppUpdater {
  private const val FILE_NAME = "retrodex-update.apk"

  private fun authority(context: Context) = "${context.packageName}.retrodex.updates"

  private fun updatesDir(context: Context) = File(context.cacheDir, "updates")

  /**
   * False in the Google Play build: Play forbids apps that update themselves,
   * so plugins/with-play-store.js removes REQUEST_INSTALL_PACKAGES from its
   * manifest and updates come from the Play Store only.
   */
  fun isAllowed(context: Context): Boolean = try {
    @Suppress("DEPRECATION")
    val info = context.packageManager.getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS)
    info.requestedPermissions?.contains(Manifest.permission.REQUEST_INSTALL_PACKAGES) == true
  } catch (e: Exception) {
    false
  }

  /** True when the user allowed Retrodex to install apps ("unknown sources"). */
  fun canInstall(context: Context): Boolean =
    Build.VERSION.SDK_INT < Build.VERSION_CODES.O || context.packageManager.canRequestPackageInstalls()

  /** Opens the system page where the user allows Retrodex to install apps. */
  fun openInstallPermission(context: Context) {
    val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}"))
    } else {
      Intent(Settings.ACTION_SECURITY_SETTINGS)
    }
    context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
  }

  /**
   * Downloads the APK at [url] (https only) and checks it is Retrodex.
   * [onProgress] gets (bytes done, bytes total). Returns the file path.
   */
  fun download(context: Context, url: String, expectedSize: Long, onProgress: (Long, Long) -> Unit): String {
    if (!url.startsWith("https://")) throw IllegalArgumentException("Only https downloads")
    val dir = updatesDir(context)
    dir.mkdirs()
    dir.listFiles()?.forEach { it.delete() }
    val part = File(dir, "$FILE_NAME.part")
    ResumingDownload.fetch(URL(url), part, expectedSize, onProgress = onProgress)
    val apk = File(dir, FILE_NAME)
    if (!part.renameTo(apk)) throw IOException("Cannot save the update")
    @Suppress("DEPRECATION")
    val info = context.packageManager.getPackageArchiveInfo(apk.absolutePath, 0)
    if (info == null || info.packageName != context.packageName) {
      apk.delete()
      throw IOException("The downloaded file is not a Retrodex APK")
    }
    return apk.absolutePath
  }

  /** Opens Android's installer on a file returned by [download]. */
  fun install(context: Context, path: String) {
    val apk = File(path).canonicalFile
    if (apk.parentFile != updatesDir(context).canonicalFile || !apk.isFile) {
      throw IllegalArgumentException("Not a downloaded update: $path")
    }
    val uri = FileProvider.getUriForFile(context, authority(context), apk)
    val intent = Intent(Intent.ACTION_VIEW)
      .setDataAndType(uri, "application/vnd.android.package-archive")
      .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    context.startActivity(intent)
  }
}
