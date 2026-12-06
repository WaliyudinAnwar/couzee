package id.couzee.couzee

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.os.Build
import android.util.Log
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.audio.AudioProcessingAdapter
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread
import kotlin.math.max
import kotlin.math.min

/**
 * Mencampur suara game (AudioPlaybackCapture, Android 10+) ke suara mikrofon
 * yang dikirim ke sepupu. Memakai MediaProjection yang sama dengan berbagi
 * layar, karena satu izin hanya boleh dipakai sekali di Android 14+.
 *
 * Game bisa menolak direkam (allowAudioPlaybackCapture=false). Jika begitu,
 * sepupu tetap mendengar suara game lewat mikrofon.
 */
object GameAudioMixer : AudioProcessingAdapter.ExternalAudioFrameProcessing {
    private const val TAG = "CouzeeGameAudio"
    private const val RATE = 48000
    private const val GAIN = 0.7f

    private var record: AudioRecord? = null
    @Volatile private var running = false
    private val ring = FloatArray(RATE) // 1 detik penyangga
    private var writePos = 0
    private var readPos = 0
    private var available = 0
    private val lock = Any()

    @SuppressLint("MissingPermission")
    fun start(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || running) return false
        val projection = findProjection() ?: run {
            Log.w(TAG, "MediaProjection tidak ditemukan; suara game lewat mic saja")
            return false
        }
        return try {
            val config = AudioPlaybackCaptureConfiguration.Builder(projection)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                .build()
            val format = AudioFormat.Builder()
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(RATE)
                .setChannelMask(AudioFormat.CHANNEL_IN_MONO)
                .build()
            val minBuf = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            val r = AudioRecord.Builder()
                .setAudioFormat(format)
                .setBufferSizeInBytes(max(minBuf * 2, 9600))
                .setAudioPlaybackCaptureConfig(config)
                .build()
            r.startRecording()
            record = r
            running = true
            FlutterWebRTCPlugin.sharedSingleton?.audioProcessingController
                ?.capturePostProcessing?.addProcessor(this)
            thread(name = "couzee-game-audio") { readLoop(r) }
            true
        } catch (e: Exception) {
            Log.w(TAG, "Gagal merekam suara game", e)
            false
        }
    }

    fun stop() {
        running = false
        FlutterWebRTCPlugin.sharedSingleton?.audioProcessingController
            ?.capturePostProcessing?.removeProcessor(this)
        try {
            record?.stop()
            record?.release()
        } catch (_: Exception) {
        }
        record = null
        synchronized(lock) { available = 0; readPos = 0; writePos = 0 }
    }

    private fun readLoop(r: AudioRecord) {
        val buf = ShortArray(960)
        while (running) {
            val n = r.read(buf, 0, buf.size)
            if (n <= 0) continue
            synchronized(lock) {
                for (i in 0 until n) {
                    ring[writePos] = buf[i].toFloat()
                    writePos = (writePos + 1) % ring.size
                }
                available = min(ring.size, available + n)
                if (available == ring.size) readPos = writePos
            }
        }
    }

    // --- dipanggil WebRTC untuk setiap 10 ms suara mic ---

    override fun initialize(sampleRateHz: Int, numChannels: Int) {}

    override fun reset(newRate: Int) {}

    override fun process(numBands: Int, numFrames: Int, buffer: ByteBuffer) {
        if (!running) return
        // Pita pertama berisi numFrames sampel per 10 ms: laju = numFrames * 100.
        val bandRate = numFrames * 100
        val step = RATE.toFloat() / bandRate
        val needed = (numFrames * step).toInt()
        val floats = buffer.duplicate().order(ByteOrder.nativeOrder()).asFloatBuffer()
        synchronized(lock) {
            if (available < needed) return
            for (i in 0 until numFrames) {
                // Ambil rata-rata beberapa sampel 48 kHz untuk satu sampel pita.
                var sum = 0f
                val count = max(1, step.toInt())
                for (k in 0 until count) {
                    sum += ring[(readPos + (i * step).toInt() + k) % ring.size]
                }
                val game = sum / count * GAIN
                val mixed = floats.get(i) + game
                floats.put(i, mixed.coerceIn(-32768f, 32767f))
            }
            readPos = (readPos + needed) % ring.size
            available -= needed
        }
    }

    /** Mengambil MediaProjection dari perekam layar flutter_webrtc. */
    private fun findProjection(): MediaProjection? = try {
        val plugin = FlutterWebRTCPlugin.sharedSingleton ?: return null
        val handler = field(plugin, "methodCallHandler") ?: return null
        val gum = field(handler, "getUserMediaImpl") ?: return null
        @Suppress("UNCHECKED_CAST")
        val capturers = field(gum, "mVideoCapturers") as? Map<String, Any> ?: return null
        capturers.values.firstNotNullOfOrNull { info ->
            val capturer = info.javaClass.getField("capturer").get(info) ?: return@firstNotNullOfOrNull null
            field(capturer, "mediaProjection") as? MediaProjection
        }
    } catch (e: Exception) {
        Log.w(TAG, "Tidak bisa membaca MediaProjection", e)
        null
    }

    private fun field(target: Any, name: String): Any? {
        var c: Class<*>? = target.javaClass
        while (c != null) {
            try {
                val f = c.getDeclaredField(name)
                f.isAccessible = true
                return f.get(target)
            } catch (_: NoSuchFieldException) {
                c = c.superclass
            }
        }
        return null
    }
}
