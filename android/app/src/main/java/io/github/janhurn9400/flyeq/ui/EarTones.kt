package io.github.janhurn9400.flyeq.ui

import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

// Tones for one ear, for the hearing test and for "Check left and right".

/** Whether media goes to Bluetooth headphones right now. */
internal fun playsToBluetooth(audio: AudioManager): Boolean {
    val types = setOf(AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLE_HEADSET, AudioDeviceInfo.TYPE_BLE_SPEAKER)
    val devices = if (Build.VERSION.SDK_INT >= 33) {
        audio.getAudioDevicesForAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build())
    } else audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS).toList()
    return devices.any { it.type in types }
}

private const val RATE = 48000

private fun track(samples: Int): AudioTrack = AudioTrack.Builder()
    .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
    .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_FLOAT).setSampleRate(RATE).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build())
    .setBufferSizeInBytes(samples * 4)
    .setTransferMode(AudioTrack.MODE_STATIC)
    .build()

/** Silence on a loop: keeps the Bluetooth audio stream open between the tones (and the buds' DSP running). */
internal class SilentCarrier {
    private var carrier: AudioTrack? = null

    fun start() {
        if (carrier != null) return
        val frames = RATE / 2
        carrier = runCatching {
            track(frames * 2).apply {
                write(FloatArray(frames * 2), 0, frames * 2, AudioTrack.WRITE_BLOCKING)
                setLoopPoints(0, frames, -1)
                play()
            }
        }.getOrNull()
    }

    fun stop() {
        carrier?.let { runCatching { it.stop() }; it.release() }
        carrier = null
    }
}

/** Plays three short tones on one ear; false when nothing could be heard. [level] null = silence of the same length. */
internal suspend fun playEarTone(audio: AudioManager, frequency: Double, level: Double?, ear: HearingTestRunner.Ear): Boolean = withContext(Dispatchers.Default) {
    if (audio.mode != AudioManager.MODE_NORMAL) return@withContext false // ringing or in a call
    val pulse = 0.225; val gap = 0.15; val ramp = 0.025
    val duration = 3 * pulse + 2 * gap
    val frames = (duration * RATE).toInt()
    val data = FloatArray(frames * 2)
    if (level != null) {
        val amplitude = 10.0.pow(level / 20)
        val channel = if (ear == HearingTestRunner.Ear.LEFT) 0 else 1
        for (i in 0 until frames) {
            val t = i.toDouble() / RATE
            val inPulse = t % (pulse + gap)
            if (inPulse >= pulse) continue
            val edge = min(inPulse, pulse - inPulse)
            val env = if (edge < ramp) 0.5 - 0.5 * cos(PI * edge / ramp) else 1.0
            data[i * 2 + channel] = (amplitude * env * sin(2 * PI * frequency * t)).toFloat()
        }
    }
    val track = runCatching { track(data.size) }.getOrNull() ?: return@withContext false
    try {
        if (track.write(data, 0, data.size, AudioTrack.WRITE_BLOCKING) != data.size) return@withContext false
        track.play()
        delay((duration * 1000).toLong() + 80)
        // A stream the system took away stands still.
        val played = track.playbackHeadPosition >= frames / 2
        track.stop()
        played && audio.mode == AudioManager.MODE_NORMAL
    } catch (_: IllegalStateException) {
        false
    } finally {
        track.release()
    }
}
