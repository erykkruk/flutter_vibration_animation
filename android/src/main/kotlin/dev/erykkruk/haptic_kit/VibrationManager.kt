package dev.erykkruk.haptic_kit

import android.annotation.TargetApi
import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager as AndroidVibratorManager

/**
 * Thin wrapper over [Vibrator] / [AndroidVibratorManager] that hides the API-level
 * differences and clamps amplitudes to the device's capabilities.
 */
internal class VibrationManager(context: Context) {

    private val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? AndroidVibratorManager
        vm?.defaultVibrator
    } else {
        @Suppress("DEPRECATION")
        context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
    }

    private val hasVibrator: Boolean = vibrator?.hasVibrator() == true

    private val hasAmplitudeControl: Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            vibrator?.hasAmplitudeControl() == true

    fun oneShot(durationMs: Long, amplitude: Int?) {
        val v = vibrator ?: return
        if (!hasVibrator) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val amp = when {
                amplitude == null -> VibrationEffect.DEFAULT_AMPLITUDE
                hasAmplitudeControl -> amplitude.coerceIn(1, 255)
                else -> VibrationEffect.DEFAULT_AMPLITUDE
            }
            v.vibrate(VibrationEffect.createOneShot(durationMs, amp))
        } else {
            @Suppress("DEPRECATION")
            v.vibrate(durationMs)
        }
    }

    fun waveform(timings: LongArray, amplitudes: IntArray?, repeat: Int) {
        val v = vibrator ?: return
        if (!hasVibrator) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && hasAmplitudeControl && amplitudes != null) {
            val clamped = IntArray(amplitudes.size) { i -> amplitudes[i].coerceIn(0, 255) }
            v.vibrate(VibrationEffect.createWaveform(timings, clamped, repeat))
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            v.vibrate(VibrationEffect.createWaveform(timings, repeat))
        } else {
            @Suppress("DEPRECATION")
            v.vibrate(timings, repeat)
        }
    }

    fun predefined(effect: String) {
        val v = vibrator ?: return
        if (!hasVibrator) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val id = when (effect) {
                "tick" -> VibrationEffect.EFFECT_TICK
                "click" -> VibrationEffect.EFFECT_CLICK
                "doubleClick" -> VibrationEffect.EFFECT_DOUBLE_CLICK
                "heavyClick" -> VibrationEffect.EFFECT_HEAVY_CLICK
                else -> throw IllegalArgumentException("Unknown predefined effect: $effect")
            }
            v.vibrate(VibrationEffect.createPredefined(id))
        } else {
            // Pre-API 29 fallback — short oneShot of varying duration.
            val durationMs = when (effect) {
                "tick" -> 10L
                "click" -> 20L
                "doubleClick" -> 50L  // approximated as one slightly longer pulse
                "heavyClick" -> 40L
                else -> throw IllegalArgumentException("Unknown predefined effect: $effect")
            }
            oneShot(durationMs, null)
        }
    }

    fun playPattern(events: List<Map<String, Any?>>) {
        if (events.isEmpty()) return
        val v = vibrator ?: return
        if (!hasVibrator) return

        // Convert haptic events into a (timings, amplitudes) waveform.
        // Android has no perceptual sharpness — we map intensity (0..1) to amplitude (1..255).
        val segments = mutableListOf<Pair<Long, Int>>() // duration to amplitude
        var cursor = 0L
        for (event in events) {
            val intensity = (event["intensity"] as? Number)?.toDouble() ?: 0.0
            val durationMs = (event["durationMs"] as? Number)?.toLong() ?: 0L
            val relativeTime = (event["relativeTimeMs"] as? Number)?.toLong() ?: 0L

            val gap = relativeTime - cursor
            if (gap > 0) {
                segments.add(gap to 0)
                cursor += gap
            }
            val amp = (intensity * 255).toInt().coerceIn(1, 255)
            val effective = if (durationMs <= 0) 20L else durationMs
            segments.add(effective to amp)
            cursor += effective
        }

        val timings = LongArray(segments.size) { segments[it].first }
        val amplitudes = IntArray(segments.size) { segments[it].second }
        waveform(timings, amplitudes, -1)
    }

    /**
     * Plays a Dart `HapticComposition`. The native composition is used only
     * when the vibrator supports every primitive in it; otherwise the whole
     * composition plays as [fallbackEvents] (built on the Dart side), so a
     * composition never comes out half native and half approximated.
     */
    fun playComposition(primitives: List<Map<String, Any?>>, fallbackEvents: List<Map<String, Any?>>) {
        val v = vibrator ?: return
        if (!hasVibrator) return
        val ids = primitives.map { step ->
            val name = step["primitive"] as? String
            val primitive = PRIMITIVES[name]
                ?: throw IllegalArgumentException("Unknown haptic primitive: $name")
            primitive.takeIf { Build.VERSION.SDK_INT >= it.minSdk }?.id
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            ids.none { it == null } &&
            v.areAllPrimitivesSupported(*ids.filterNotNull().toIntArray())
        ) {
            val composition = VibrationEffect.startComposition()
            primitives.forEachIndexed { i, step ->
                val scale = (step["scale"] as? Number)?.toFloat() ?: 1f
                val delayMs = (step["delayMs"] as? Number)?.toInt() ?: 0
                composition.addPrimitive(ids[i]!!, scale.coerceIn(0f, 1f), delayMs.coerceAtLeast(0))
            }
            v.vibrate(composition.compose())
            return
        }
        playPattern(fallbackEvents)
    }

    /**
     * Plays an impact tap at [intensity] as a scaled composition primitive.
     * Returns false, having played nothing, when the device cannot (below
     * API 30 or the primitive is unsupported), so the caller plays the
     * unscaled tap instead.
     */
    fun scaledImpact(style: String, intensity: Float): Boolean {
        val v = vibrator ?: return false
        if (!hasVibrator || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        val primitive = when (style) {
            "light", "soft" -> VibrationEffect.Composition.PRIMITIVE_TICK
            "medium", "heavy", "rigid" -> VibrationEffect.Composition.PRIMITIVE_CLICK
            else -> throw IllegalArgumentException("Unknown impact style: $style")
        }
        if (!v.areAllPrimitivesSupported(primitive)) return false
        // A zero-scale primitive is valid but plays nothing, which is the
        // honest rendering of intensity 0.
        val effect = VibrationEffect.startComposition()
            .addPrimitive(primitive, intensity.coerceIn(0f, 1f))
            .compose()
        v.vibrate(effect)
        return true
    }

    /**
     * Plays a Dart `HapticEnvelope`. Android 16+ devices with envelope
     * support get a native `BasicEnvelopeBuilder` effect; everything else,
     * including an envelope the device rejects, plays [fallbackEvents]
     * (built on the Dart side) through the waveform path.
     */
    fun playEnvelope(
        initialSharpness: Float,
        points: List<Map<String, Any?>>,
        fallbackEvents: List<Map<String, Any?>>,
    ) {
        val v = vibrator ?: return
        if (!hasVibrator) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA && envelopeEffectsSupported()) {
            // A rejected envelope must not surface as a new error, so any
            // failure to build or start it falls through to the waveform.
            val played = try {
                buildEnvelope(v, initialSharpness, points)?.let { v.vibrate(it) } != null
            } catch (e: RuntimeException) {
                false
            }
            if (played) return
        }
        playPattern(fallbackEvents)
    }

    /**
     * Builds the native envelope, fitted to the vibrator's limits: steps
     * shorter than the minimum are stretched to it, steps longer than the
     * maximum are split into equal parts on the same straight line. Returns
     * null when the whole envelope is longer than the device can play.
     */
    @TargetApi(Build.VERSION_CODES.BAKLAVA)
    private fun buildEnvelope(
        v: Vibrator,
        initialSharpness: Float,
        points: List<Map<String, Any?>>,
    ): VibrationEffect? {
        val info = v.envelopeEffectInfo ?: return null
        val minMs = info.minControlPointDurationMillis.coerceAtLeast(1L)
        val maxMs = info.maxControlPointDurationMillis
        val builder = VibrationEffect.BasicEnvelopeBuilder()
            .setInitialSharpness(initialSharpness.coerceIn(0f, 1f))
        var fromIntensity = 0f
        var fromSharpness = initialSharpness.coerceIn(0f, 1f)
        var totalMs = 0L
        for (point in points) {
            val intensity = ((point["intensity"] as? Number)?.toFloat() ?: 0f).coerceIn(0f, 1f)
            val sharpness = ((point["sharpness"] as? Number)?.toFloat() ?: 0f).coerceIn(0f, 1f)
            val durationMs = ((point["durationMs"] as? Number)?.toLong() ?: minMs).coerceAtLeast(minMs)
            val parts = if (maxMs > 0) ((durationMs + maxMs - 1) / maxMs).coerceAtLeast(1L) else 1L
            val partMs = (durationMs / parts).coerceAtLeast(minMs)
            for (part in 1..parts) {
                val t = part.toFloat() / parts
                builder.addControlPoint(
                    fromIntensity + (intensity - fromIntensity) * t,
                    fromSharpness + (sharpness - fromSharpness) * t,
                    partMs,
                )
                totalMs += partMs
            }
            fromIntensity = intensity
            fromSharpness = sharpness
        }
        if (info.maxDurationMillis in 1 until totalMs) return null
        return builder.build()
    }

    // Guarded like supportedPrimitives, so the existing capabilities.query
    // can never fail because of this newer API.
    private fun envelopeEffectsSupported(): Boolean {
        val v = vibrator ?: return false
        if (!hasVibrator || Build.VERSION.SDK_INT < Build.VERSION_CODES.BAKLAVA) return false
        return try {
            v.areEnvelopeEffectsSupported()
        } catch (e: RuntimeException) {
            false
        }
    }

    // Guarded so that this newer query can never make the existing
    // capabilities.query call fail; worst case it reports no primitives.
    private fun supportedPrimitives(): List<String> {
        val v = vibrator ?: return emptyList()
        if (!hasVibrator || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()
        val available = PRIMITIVES.filterValues { Build.VERSION.SDK_INT >= it.minSdk }
        return try {
            val supported = v.arePrimitivesSupported(*available.values.map { it.id }.toIntArray())
            available.keys.filterIndexed { i, _ -> supported.getOrElse(i) { false } }
        } catch (e: RuntimeException) {
            emptyList()
        }
    }

    fun cancel() {
        vibrator?.cancel()
    }

    fun capabilities(): Map<String, Any> = mapOf(
        "hasVibrator" to hasVibrator,
        "hasAmplitudeControl" to hasAmplitudeControl,
        "supportsCustomPatterns" to (hasVibrator && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O),
        "supportsPredefinedEffects" to (hasVibrator && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q),
        "supportsImpactFeedback" to hasVibrator,
        "supportedPrimitives" to supportedPrimitives(),
        "supportsEnvelopeEffects" to envelopeEffectsSupported(),
    )

    private class Primitive(val id: Int, val minSdk: Int)

    private companion object {
        // Keys are the Dart `HapticPrimitive` enum names.
        val PRIMITIVES: Map<String, Primitive> = linkedMapOf(
            "click" to Primitive(VibrationEffect.Composition.PRIMITIVE_CLICK, Build.VERSION_CODES.R),
            "tick" to Primitive(VibrationEffect.Composition.PRIMITIVE_TICK, Build.VERSION_CODES.R),
            "lowTick" to Primitive(VibrationEffect.Composition.PRIMITIVE_LOW_TICK, Build.VERSION_CODES.S),
            "quickRise" to Primitive(VibrationEffect.Composition.PRIMITIVE_QUICK_RISE, Build.VERSION_CODES.R),
            "slowRise" to Primitive(VibrationEffect.Composition.PRIMITIVE_SLOW_RISE, Build.VERSION_CODES.R),
            "quickFall" to Primitive(VibrationEffect.Composition.PRIMITIVE_QUICK_FALL, Build.VERSION_CODES.R),
            "thud" to Primitive(VibrationEffect.Composition.PRIMITIVE_THUD, Build.VERSION_CODES.S),
            "spin" to Primitive(VibrationEffect.Composition.PRIMITIVE_SPIN, Build.VERSION_CODES.S),
        )
    }
}
