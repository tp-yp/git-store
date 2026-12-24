package io.github.tpyp.git_store

import android.annotation.SuppressLint
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.TranslatorOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "git_store/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "open" -> result.success(open(File(call.argument<String>("path")!!)))
                    "apkInfo" -> {
                        val info = packageManager.getPackageArchiveInfo(call.argument<String>("path")!!, 0)
                        result.success(info?.let { mapOf("package" to it.packageName, "version" to code(it)) })
                    }
                    "installedVersion" -> result.success(
                        try {
                            code(packageManager.getPackageInfo(call.argument<String>("package")!!, 0))
                        } catch (_: PackageManager.NameNotFoundException) {
                            null
                        },
                    )
                    "batteryUnrestricted" -> result.success(
                        getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName),
                    )
                    "askBatteryUnrestricted" -> {
                        askBatteryUnrestricted()
                        result.success(null)
                    }
                    "appSettings" -> {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, ownUri()))
                        result.success(null)
                    }
                    "translate" -> translate(call.argument<List<String>>("texts")!!, result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun translate(texts: List<String>, result: MethodChannel.Result) {
        val translator = Translation.getClient(
            TranslatorOptions.Builder()
                .setSourceLanguage(TranslateLanguage.ENGLISH)
                .setTargetLanguage(TranslateLanguage.HEBREW)
                .build(),
        )
        translator.downloadModelIfNeeded()
            .addOnFailureListener {
                Log.w("GitStore", "No translation model", it)
                translator.close()
                result.error("model", it.message, null)
            }
            .addOnSuccessListener {
                Tasks.whenAllSuccess<String>(texts.map(translator::translate))
                    .addOnSuccessListener { result.success(it) }
                    .addOnFailureListener {
                        Log.w("GitStore", "Translation failed", it)
                        result.error("translate", it.message, null)
                    }
                    .addOnCompleteListener { translator.close() }
            }
    }

    private fun ownUri(): Uri = Uri.parse("package:$packageName")

    @SuppressLint("BatteryLife") // Checking for updates on time is what the app is for.
    private fun askBatteryUnrestricted() {
        try {
            startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, ownUri()))
        } catch (_: ActivityNotFoundException) {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, ownUri()))
        }
    }

    private fun code(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else @Suppress("DEPRECATION") info.versionCode.toLong()

    private fun open(file: File): String {
        val isApk = file.extension.equals("apk", ignoreCase = true)
        if (isApk && Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, ownUri()))
            return "permission"
        }
        val type = if (isApk) {
            "application/vnd.android.package-archive"
        } else {
            MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase()) ?: "application/octet-stream"
        }
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
            startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, type)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
            )
            "opened"
        } catch (_: ActivityNotFoundException) {
            "failed"
        } catch (_: IllegalArgumentException) {
            "failed"
        }
    }
}
