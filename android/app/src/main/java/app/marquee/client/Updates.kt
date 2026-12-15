package app.marquee.client

import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.provider.Settings
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.SystemUpdate
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.pm.PackageInfoCompat
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import okhttp3.Request
import org.json.JSONArray
import java.io.File

/** Checks the public PlexFlix repo for a newer Android build and installs it. */
object Updates {
    const val REPO = "Fudgeamin99/PlexFlix"

    data class Release(val build: Int, val page: String, val apk: String?)

    fun currentBuild(context: Context): Int = try {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        PackageInfoCompat.getLongVersionCode(info).toInt()
    } catch (e: Exception) {
        0
    }

    suspend fun latest(): Release? {
        val req = Request.Builder()
            .url("https://api.github.com/repos/$REPO/releases?per_page=30")
            .header("Accept", "application/vnd.github+json")
            .build()
        val (code, body) = Http.call(req)
        if (code != 200) throw PlexException("Couldn't check for updates (HTTP $code).")
        val a = JSONArray(body)
        var best: Release? = null
        for (i in 0 until a.length()) {
            val r = a.optJSONObject(i) ?: continue
            val tag = r.optString("tag_name")
            if (!tag.startsWith("android-")) continue
            val n = tag.removePrefix("android-").toIntOrNull() ?: continue
            if (n <= (best?.build ?: 0)) continue
            val assets = r.arr("assets")
            val apk = assets.firstOrNull { it.optString("name").endsWith(".apk") }?.optString("browser_download_url")
            best = Release(n, r.optString("html_url"), apk)
        }
        return best
    }

    /** Downloads the APK, then hands it to Android's installer. Returns an error message, or null when the installer opened. */
    suspend fun install(context: Context, release: Release, onProgress: (Float) -> Unit): String? {
        val url = release.apk ?: return "That release has no Android app attached."
        if (android.os.Build.VERSION.SDK_INT >= 26 && !context.packageManager.canRequestPackageInstalls()) {
            context.startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            return "Allow PlexFlix to install apps, then press Install again."
        }
        val dm = context.getSystemService(DownloadManager::class.java)
        val name = "PlexFlix-${release.build}.apk"
        File(context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), name).delete()
        val id = dm.enqueue(
            DownloadManager.Request(Uri.parse(url))
                .setTitle("PlexFlix update")
                .setMimeType("application/vnd.android.package-archive")
                .setDestinationInExternalFilesDir(context, Environment.DIRECTORY_DOWNLOADS, name),
        )
        while (true) {
            delay(700)
            val c = dm.query(DownloadManager.Query().setFilterById(id)) ?: return "Download failed."
            val status = c.use {
                if (!it.moveToFirst()) return "Download was cancelled."
                val got = it.getLong(it.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
                val total = it.getLong(it.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
                if (total > 0) onProgress(got.toFloat() / total)
                it.getInt(it.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            }
            if (status == DownloadManager.STATUS_FAILED) return "Download failed."
            if (status == DownloadManager.STATUS_SUCCESSFUL) break
        }
        val uri = dm.getUriForDownloadedFile(id) ?: return "Download failed."
        context.startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        return null
    }
}

@Composable
fun UpdateSection(app: AppState) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var checking by remember { mutableStateOf(false) }
    var found by remember { mutableStateOf<Updates.Release?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var progress by remember { mutableStateOf<Float?>(null) }
    val current = remember { Updates.currentBuild(context) }

    Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text("APP", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = Color(0xFFA3A3A3))
        Row(
            Modifier
                .fillMaxWidth()
                .tvFocus()
                .clickable(enabled = !checking && progress == null) {
                    val f = found
                    if (f == null) {
                        checking = true
                        message = null
                        scope.launch {
                            try {
                                val r = Updates.latest()
                                if (r != null && r.build > current) found = r else message = "You're on the latest version."
                            } catch (e: Exception) {
                                message = "Couldn't check for updates right now."
                            }
                            checking = false
                        }
                    } else {
                        progress = 0f
                        message = null
                        scope.launch {
                            message = runCatching { Updates.install(context, f) { progress = it } }
                                .getOrElse { it.message ?: "Update failed." }
                            progress = null
                        }
                    }
                }
                .heightIn(min = 48.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Icon(Icons.Filled.SystemUpdate, null, tint = if (found != null) Brand else Color(0xFFA3A3A3))
            val f = found
            val p = progress
            Text(
                when {
                    p != null -> "Downloading update… ${(p * 100).toInt()}%"
                    f != null -> "Install PlexFlix build ${f.build}"
                    else -> "Check for updates"
                },
                color = if (f != null) Brand else Color.White,
                fontWeight = if (f != null) FontWeight.Bold else FontWeight.Normal,
                modifier = Modifier.weight(1f),
            )
            if (checking || p != null) CircularProgressIndicator(Modifier.size(20.dp), color = Brand, strokeWidth = 2.dp)
        }
        message?.let { Text(it, fontSize = 12.sp, color = Color(0xFFA3A3A3)) }
        Text("This is build $current", fontSize = 12.sp, color = Color(0xFFA3A3A3))
    }
}
