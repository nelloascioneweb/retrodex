package io.github.nelloascioneweb.retrodex.engine

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL

/**
 * A large download that goes on after the connection drops. Android closes the
 * open connections when the phone moves between Wi-Fi and mobile data, or puts
 * the app to sleep ("Software caused connection abort"): the rest is asked for
 * from where it stopped, on a new connection.
 */
object ResumingDownload {
  /** The server answered, with a refusal: asking again would not help. */
  class Refused(code: Int) : IOException("HTTP $code")

  /** Failures in a row, without one new byte, before giving up. */
  private const val MAX_FAILURES = 8

  /**
   * Downloads [url] into [target]. [expectedSize] is used when the server does
   * not say the size. [onProgress] gets (bytes done, bytes total).
   */
  fun fetch(
    url: URL,
    target: File,
    expectedSize: Long,
    pause: (Long) -> Unit = { Thread.sleep(it) },
    onProgress: (Long, Long) -> Unit,
  ) {
    target.delete()
    var failures = 0
    while (true) {
      val before = target.length()
      try {
        return part(url, target, expectedSize, onProgress)
      } catch (e: Refused) {
        throw e
      } catch (e: IOException) {
        failures = if (target.length() > before) 1 else failures + 1
        if (failures >= MAX_FAILURES) throw e
        pause(1000L * failures)
      }
    }
  }

  private fun part(url: URL, target: File, expectedSize: Long, onProgress: (Long, Long) -> Unit) {
    var done = target.length()
    val conn = url.openConnection() as HttpURLConnection
    conn.connectTimeout = 15000
    conn.readTimeout = 30000
    conn.setRequestProperty("User-Agent", "Retrodex")
    if (done > 0) conn.setRequestProperty("Range", "bytes=$done-")
    try {
      val code = conn.responseCode
      // A server in trouble for a moment is asked again, as after a dropped connection.
      if (code >= 500) throw IOException("HTTP $code")
      if (code !in 200..299) throw Refused(code)
      // Without 206 the server sends the whole file again.
      if (code != HttpURLConnection.HTTP_PARTIAL) done = 0
      val length = conn.contentLengthLong
      val total = if (length > 0) done + length else expectedSize
      conn.inputStream.use { input ->
        FileOutputStream(target, done > 0).use { out ->
          val buffer = ByteArray(256 * 1024)
          var lastReport = done
          while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            out.write(buffer, 0, n)
            done += n
            if (done - lastReport >= 512 * 1024) {
              lastReport = done
              onProgress(done, total)
            }
          }
        }
      }
      // A connection closed early can look like the end of the file.
      if (length > 0 && done < total) throw IOException("The download stopped at $done of $total bytes")
      onProgress(done, total)
    } finally {
      conn.disconnect()
    }
  }
}
