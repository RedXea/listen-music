package com.ymusic.yandex_music_player

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.media.AudioManager
import android.media.audiofx.Visualizer
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Дополнительно к audio_service: системная громкость (STREAM_MUSIC).
 *
 * Ползунок в плеере синхронизирован с телефоном в обе стороны. Значение
 * нормализовано в 0…1, чтобы не зависеть от числа ступеней громкости.
 */
class MainActivity : AudioServiceActivity() {
    companion object {
        private const val METHOD_CHANNEL = "listen/system_volume"
        private const val EVENT_CHANNEL = "listen/system_volume/events"
        private const val VIS_METHOD_CHANNEL = "listen/visualizer"
        private const val VIS_EVENT_CHANNEL = "listen/visualizer/events"
        private const val VIS_PERMISSION_REQUEST = 4107

        // Максимальная частота захвата (~20 Гц): на слух 10 Гц уже давали
        // заметное запаздывание вспышек относительно удара.
        private val VIS_CAPTURE_RATE = Visualizer.getMaxCaptureRate()
    }

    private val handler = Handler(Looper.getMainLooper())
    private var volumeObserver: ContentObserver? = null
    private var eventSink: EventChannel.EventSink? = null

    private var visualizer: Visualizer? = null
    private var visualizerSink: EventChannel.EventSink? = null
    private var visualizerSession = -1
    private var pendingVisualizerSession = 0
    private var visualizerPermissionDenied = false
    private var visualizerPermissionRequested = false

    private val audioManager: AudioManager
        get() = getSystemService(Context.AUDIO_SERVICE) as AudioManager

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "get" -> result.success(currentVolume())
                    "set" -> {
                        val args = call.arguments as? Map<*, *>
                        val value = (args?.get("value") as? Number)?.toDouble()
                        if (value == null) {
                            result.error("bad_args", "value is required", null)
                        } else {
                            val showUi = args?.get("showUi") as? Boolean ?: false
                            result.success(applyVolume(value, showUi))
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(
                object : EventChannel.StreamHandler {
                    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                        eventSink = events
                        startObserving()
                        events?.success(currentVolume())
                    }

                    override fun onCancel(arguments: Any?) {
                        eventSink = null
                        stopObserving()
                    }
                },
            )

        // Реальный спектр воспроизводимого звука для живого фона плеера.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VIS_METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val sessionId = (call.arguments as? Number)?.toInt() ?: 0
                        result.success(startVisualizer(sessionId))
                    }
                    "stop" -> {
                        stopVisualizer()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, VIS_EVENT_CHANNEL)
            .setStreamHandler(
                object : EventChannel.StreamHandler {
                    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                        visualizerSink = events
                    }

                    override fun onCancel(arguments: Any?) {
                        visualizerSink = null
                    }
                },
            )
    }

    override fun onResume() {
        super.onResume()
        eventSink?.success(currentVolume())
    }

    override fun onDestroy() {
        stopObserving()
        eventSink = null
        stopVisualizer()
        super.onDestroy()
    }

    private fun currentVolume(): Double {
        return try {
            val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                .coerceAtLeast(1)
            val current = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
            (current.toDouble() / max).coerceIn(0.0, 1.0)
        } catch (_: Exception) {
            1.0
        }
    }

    private fun applyVolume(value: Double, showUi: Boolean): Boolean {
        return try {
            val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                .coerceAtLeast(1)
            val target = (value.coerceIn(0.0, 1.0) * max)
                .roundToInt()
                .coerceIn(0, max)
            val flags = if (showUi) AudioManager.FLAG_SHOW_UI else 0
            audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, target, flags)
            eventSink?.success(currentVolume())
            true
        } catch (_: Exception) {
            // Например, режим фиксированной громкости или запрет DND.
            false
        }
    }

    private fun startObserving() {
        if (volumeObserver != null) return
        val observer = object : ContentObserver(handler) {
            override fun onChange(selfChange: Boolean) {
                eventSink?.success(currentVolume())
            }
        }
        volumeObserver = observer
        contentResolver.registerContentObserver(
            Settings.System.CONTENT_URI,
            true,
            observer,
        )
    }

    private fun stopObserving() {
        val observer = volumeObserver ?: return
        contentResolver.unregisterContentObserver(observer)
        volumeObserver = null
    }

    /**
     * Подключает Visualizer к аудиосессии плеера. Своя сессия не требует
     * разрешения RECORD_AUDIO, поэтому спектр снимается без диалогов.
     */
    private fun startVisualizer(sessionId: Int): Boolean {
        if (sessionId <= 0) return false
        if (!hasRecordPermission()) {
            pendingVisualizerSession = sessionId
            if (!visualizerPermissionDenied && !visualizerPermissionRequested) {
                visualizerPermissionRequested = true
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    requestPermissions(
                        arrayOf(Manifest.permission.RECORD_AUDIO),
                        VIS_PERMISSION_REQUEST,
                    )
                }
            }
            return false
        }
        if (visualizer != null && visualizerSession == sessionId) return true
        stopVisualizer()
        return try {
            val vis = Visualizer(sessionId)
            // 1024 отсчёта (23 мс при 44.1 кГц) — достаточное окно, чтобы
            // поймать бас 30…200 Гц, и при этом дешёвое для слабых устройств.
            vis.captureSize = min(Visualizer.getCaptureSizeRange()[1], 1024)
            // AS_PLAYED: громкость воспроизведения влияет на спектр, поэтому
            // тихая музыка не «пульсирует» так же сильно, как громкая.
            vis.scalingMode = Visualizer.SCALING_MODE_AS_PLAYED
            vis.setDataCaptureListener(
                object : Visualizer.OnDataCaptureListener {
                    private var lastLog = 0L
                    private var lastFrameAt = 0L
                    private var lastBeatAt = 0L
                    private var fastBass = 0.0
                    private var slowBass = 0.0
                    private var prevLevel = 0.0

                    // Сколько ударов нашли с прошлой строки лога: по числу
                    // за 4 секунды легко проверить темп (beats * 15 = BPM).
                    private var beats = 0

                    // Считаем полосы по волновой форме, а не по готовому FFT:
                    // массив FFT на части устройств (и в эмуляторе) приходит
                    // нулевым, хотя звук играет. 1024 отсчёта при 44.1 кГц —
                    // это 23 мс, бас 30…200 Гц успевает попасть в окно.
                    override fun onWaveFormDataCapture(
                        visualizer: Visualizer?,
                        waveform: ByteArray?,
                        samplingRate: Int,
                    ) {
                        if (waveform == null || waveform.size < 64) return
                        val n = waveform.size

                        // Байты знаковые; у части прошивок тишина — это -128,
                        // то есть сигнал смещён на 128. Вычитание среднего
                        // убирает постоянную составляющую в обоих случаях.
                        var mean = 0.0
                        for (b in waveform) mean += b.toInt()
                        mean /= n

                        // Android отдаёт частоту в миллигерцах, поэтому
                        // переводим её в герцы перед расчётом фильтров.
                        val fs = (samplingRate / 1000.0).coerceAtLeast(8000.0)
                        val aBass = 1.0 - exp(-2.0 * PI * 200.0 / fs)
                        val aMid = 1.0 - exp(-2.0 * PI * 1500.0 / fs)
                        val aFloor = 1.0 - exp(-2.0 * PI * 30.0 / fs)
                        var lpBass = 0.0
                        var lpMid = 0.0
                        var lpFloor = 0.0
                        var bassSum = 0.0
                        var midSum = 0.0
                        var highSum = 0.0
                        var levelSum = 0.0
                        for (b in waveform) {
                            val x = (b.toInt() - mean) / 128.0
                            lpBass += (x - lpBass) * aBass
                            lpMid += (x - lpMid) * aMid
                            lpFloor += (x - lpFloor) * aFloor
                            val bass = lpBass - lpFloor
                            val mid = lpMid - lpBass
                            val high = x - lpMid
                            bassSum += bass * bass
                            midSum += mid * mid
                            highSum += high * high
                            levelSum += x * x
                        }

                        // Мягкое насыщение вместо жёсткого клипа: даже в
                        // громком припеве полосы не «залипают» на единице,
                        // поэтому фон продолжает дышать вместе с музыкой.
                        fun curve(x: Double, k: Double): Double =
                            (1.0 - exp(-k * x)).coerceIn(0.0, 1.0)

                        val rBass = sqrt(bassSum / n)
                        val rMid = sqrt(midSum / n)
                        val rHigh = sqrt(highSum / n)
                        val rLevel = sqrt(levelSum / n)
                        val bass = curve(rBass, 3.0)
                        val midBand = curve(rMid, 2.2)
                        val high = curve(rHigh, 1.9)
                        val level = curve(rLevel, 2.0)

                        // ---- удар -------------------------------------------------
                        // Ищем именно момент удара: резкий подъём баса над его
                        // медленной средней. Считаем это прямо в аудиопотоке,
                        // чтобы фон вспыхивал синхронно с музыкой, а не по
                        // сглаженной огибающей в UI.
                        val nowMs = System.currentTimeMillis()
                        val dt = if (lastFrameAt == 0L) {
                            0.05
                        } else {
                            ((nowMs - lastFrameAt) / 1000.0).coerceIn(0.02, 0.15)
                        }
                        lastFrameAt = nowMs

                        fastBass += (rBass - fastBass) *
                            (1.0 - exp(-dt / 0.06))
                        slowBass += (rBass - slowBass) *
                            (1.0 - exp(-dt / 0.60))
                        val rise = fastBass - slowBass

                        var beat = 0.0
                        if (nowMs - lastBeatAt > 170 && rBass > 0.07) {
                            val threshold = slowBass * 0.16 + 0.014
                            if (rise > threshold) {
                                beat = ((rise - threshold) * 9.0 + 0.35)
                                    .coerceIn(0.0, 1.0)
                                lastBeatAt = nowMs
                            }
                        }
                        // Треки без выраженного баса: ловим подъём общего
                        // уровня, чтобы кнопки и обложка всё равно попадали
                        // в ритм, но вспышка была слабее.
                        if (beat == 0.0 &&
                            nowMs - lastBeatAt > 380 &&
                            rLevel - prevLevel > 0.075
                        ) {
                            beat = ((rLevel - prevLevel) * 4.0)
                                .coerceIn(0.0, 0.65)
                            lastBeatAt = nowMs
                        }
                        prevLevel = rLevel
                        if (beat > 0.0) beats++

                        if (nowMs - lastLog > 4000) {
                            lastLog = nowMs
                            Log.i(
                                "ListenMusic",
                                "wave bass=$bass mid=$midBand " +
                                    "high=$high level=$level beat=$beat " +
                                    "beats=$beats raw=$rBass " +
                                    "fast=$fastBass slow=$slowBass " +
                                    "rise=$rise",
                            )
                            beats = 0
                        }
                        handler.post {
                            visualizerSink?.success(
                                mapOf(
                                    "bass" to bass,
                                    "mid" to midBand,
                                    "high" to high,
                                    "level" to level,
                                    "beat" to beat,
                                ),
                            )
                        }
                    }

                    override fun onFftDataCapture(
                        visualizer: Visualizer?,
                        fft: ByteArray?,
                        samplingRate: Int,
                    ) = Unit
                },
                // 10 Гц достаточно для ритма, но вдвое дешевле максимальной
                // частоты: на слабых устройствах меньше нагрузки на аудиопоток.
                VIS_CAPTURE_RATE,
                true,
                false,
            )
            vis.enabled = true
            visualizer = vis
            visualizerSession = sessionId
            Log.i(
                "ListenMusic",
                "visualizer started session=$sessionId size=${vis.captureSize} mode=as_played",
            )
            true
        } catch (t: Throwable) {
            Log.w("ListenMusic", "visualizer failed: $t")
            handler.post {
                visualizerSink?.success(
                    mapOf("error" to (t.message ?: t.javaClass.simpleName)),
                )
            }
            false
        }
    }

    private fun stopVisualizer() {
        val vis = visualizer
        visualizer = null
        visualizerSession = -1
        if (vis != null) {
            try {
                vis.enabled = false
                vis.release()
            } catch (_: Throwable) {
                // Устройство могло уже освободить эффект.
            }
        }
    }

    private fun hasRecordPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != VIS_PERMISSION_REQUEST) return
        visualizerPermissionRequested = false
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (granted) {
            visualizerPermissionDenied = false
            val session = pendingVisualizerSession
            if (session > 0) startVisualizer(session)
        } else {
            visualizerPermissionDenied = true
            pendingVisualizerSession = 0
            handler.post {
                visualizerSink?.success(mapOf("error" to "permission denied"))
            }
        }
    }
}
