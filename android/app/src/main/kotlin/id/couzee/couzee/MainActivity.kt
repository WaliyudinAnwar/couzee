package id.couzee.couzee

import android.app.PictureInPictureParams
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.util.Rational
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Jembatan kecil ke Android untuk hal yang tidak ada di Flutter:
 * layanan latar saat berbagi layar, suara game, dan jendela wajah kecil (PiP).
 */
class MainActivity : FlutterActivity() {
    private var pipWhileSharing = false
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "couzee/tones").setMethodCallHandler { call, result ->
            when (call.method) {
                "play" -> {
                    Tones.play(this, call.arguments as? String ?: "incoming")
                    result.success(null)
                }
                "stop" -> {
                    Tones.stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "couzee/native").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "robloxInstalled" -> result.success(robloxIntent() != null)
                    "openGame" -> {
                        openGame()
                        result.success(null)
                    }
                    // Dipakai petunjuk berbagi layar: tulisan tombol izin berbeda
                    // antara Android 13 dan Android 14 ke atas.
                    "androidSdk" -> result.success(Build.VERSION.SDK_INT)
                    "startCaptureService" -> {
                        // Tunggu sampai layanan benar-benar aktif (maks 3 detik).
                        val handler = android.os.Handler(mainLooper)
                        var done = false
                        val finish = {
                            if (!done) {
                                done = true
                                result.success(null)
                            }
                        }
                        CaptureService.onStarted = { handler.post { finish() } }
                        handler.postDelayed({ finish() }, 3000)
                        try {
                            ContextCompat.startForegroundService(this, Intent(this, CaptureService::class.java))
                        } catch (e: Exception) {
                            CaptureService.onStarted = null
                            if (!done) {
                                done = true
                                result.error("service", e.message, null)
                            }
                        }
                    }
                    "stopCaptureService" -> {
                        stopService(Intent(this, CaptureService::class.java))
                        result.success(null)
                    }
                    "openUrl" -> try {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.arguments as String)))
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("open", e.message, null)
                    }
                    "startGameAudio" -> result.success(GameAudioMixer.start(this))
                    "stopGameAudio" -> {
                        GameAudioMixer.stop()
                        result.success(null)
                    }
                    "setPipWhileSharing" -> {
                        pipWhileSharing = call.arguments as? Boolean ?: false
                        updatePipParams()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun robloxIntent(): Intent? = packageManager.getLaunchIntentForPackage("com.roblox.client")

    /**
     * Mengecilkan Couzee menjadi gelembung wajah, lalu membuka Roblox. Jika
     * Roblox tidak terpasang, anak dibawa ke layar utama untuk memilih game.
     */
    private fun openGame() {
        if (pipWhileSharing && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Bisa ditolak jika jendela kecil dimatikan di pengaturan tablet.
            try {
                pipParams()?.let { enterPictureInPictureMode(it) }
            } catch (_: Exception) {
            }
        }
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(robloxIntent() ?: home)
    }

    private fun pipParams(): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val b = PictureInPictureParams.Builder().setAspectRatio(Rational(2, 1)) // pil pendek: dua gelembung wajah
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Android 12+: masuk PiP otomatis saat anak pindah ke game.
            b.setAutoEnterEnabled(pipWhileSharing)
        }
        return b.build()
    }

    private fun updatePipParams() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) pipParams()?.let { setPictureInPictureParams(it) }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (pipWhileSharing && Build.VERSION.SDK_INT in Build.VERSION_CODES.O until Build.VERSION_CODES.S) {
            pipParams()?.let { enterPictureInPictureMode(it) }
        }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        channel?.invokeMethod("pipChanged", isInPictureInPictureMode)
    }
}
