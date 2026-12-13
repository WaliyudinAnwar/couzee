package id.couzee.couzee

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

/**
 * Layanan latar yang wajib ada selama layar dibagikan (MediaProjection),
 * sekaligus menjaga kamera dan mikrofon tetap hidup saat anak main game.
 */
class CaptureService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Berbagi game", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val n: Notification = NotificationCompat.Builder(this, CHANNEL)
            .setContentTitle("Couzee")
            .setContentText("Layarmu sedang terlihat oleh sepupu")
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentIntent(open)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            var type = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA or
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            }
            try {
                startForeground(ID, n, type)
            } catch (e: Exception) {
                // Beberapa ROM menolak tipe kamera/mikrofon; perekaman layar
                // tetap yang paling penting.
                startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            }
        } else {
            startForeground(ID, n)
        }
        // Beri tahu aplikasi bahwa layanan sudah berjalan: Android 14 menolak
        // perekaman layar jika layanan ini belum aktif.
        onStarted?.invoke()
        onStarted = null
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        GameAudioMixer.stop()
        super.onDestroy()
    }

    companion object {
        var onStarted: (() -> Unit)? = null
        private const val CHANNEL = "couzee_share"
        private const val ID = 7
    }
}
