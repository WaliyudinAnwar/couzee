package id.couzee.couzee

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer

/**
 * Dering panggilan masuk dan nada tunggu saat menelepon, diulang terus
 * sampai dihentikan. Suara ada di res/raw (dibuat oleh scripts/make_ringtones.py).
 */
object Tones {
    private var player: MediaPlayer? = null

    fun play(context: Context, kind: String) {
        stop()
        val incoming = kind == "incoming"
        val usage = if (incoming) AudioAttributes.USAGE_NOTIFICATION_RINGTONE
        else AudioAttributes.USAGE_VOICE_COMMUNICATION_SIGNALLING
        val attrs = AudioAttributes.Builder()
            .setUsage(usage)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val res = if (incoming) R.raw.couzee_dering else R.raw.couzee_tunggu
        val p = MediaPlayer.create(context.applicationContext, res, attrs, 0) ?: return
        p.isLooping = true
        if (!incoming) p.setVolume(0.6f, 0.6f)
        p.start()
        player = p
    }

    fun stop() {
        player?.let {
            try {
                it.stop()
            } catch (_: Exception) {
            }
            it.release()
        }
        player = null
    }
}
