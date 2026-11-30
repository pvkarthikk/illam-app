package io.github.pvkarthikk.illam.update

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

object SelfUpdateBridge {
    private const val CHANNEL = "io.github.pvkarthikk.illam/self_update"

    @Volatile
    private var activity: Activity? = null

    @Volatile
    private var channel: MethodChannel? = null

    fun attach(activity: Activity, flutterEngine: FlutterEngine) {
        this.activity = activity
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        ch.setMethodCallHandler { call, result ->
            val act = this.activity
            if (act == null) {
                result.error("detached", "Activity detached", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "isSupported" -> result.success(true)
                "supportedAbis" -> result.success(Build.SUPPORTED_ABIS.toList())
                "canRequestPackageInstalls" ->
                    result.success(act.packageManager.canRequestPackageInstalls())
                "openInstallPermissionSettings" -> {
                    val intent = Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:${act.packageName}"),
                    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    act.startActivity(intent)
                    result.success(true)
                }
                "installApk" -> {
                    val path = (call.argument<String>("path") ?: "").trim()
                    if (path.isEmpty()) {
                        result.error("invalid_args", "Missing APK path", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val updatesDir = File(act.cacheDir, "updates").canonicalFile
                        val apkFile = File(path).canonicalFile
                        val prefix = updatesDir.path + File.separator
                        if (!apkFile.path.startsWith(prefix) || !apkFile.isFile) {
                            result.error("invalid_path", "APK outside updates cache directory", null)
                            return@setMethodCallHandler
                        }
                        val uri = FileProvider.getUriForFile(
                            act,
                            "${act.packageName}.update_fileprovider",
                            apkFile,
                        )
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_ACTIVITY_NEW_TASK,
                            )
                        }
                        act.startActivity(intent)
                        result.success(true)
                    } catch (t: Throwable) {
                        result.error("install_failed", t.message ?: "Could not launch installer", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        channel = ch
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        activity = null
    }
}
