package io.github.janhurn9400.flyeq.ui.model

import android.content.Context
import android.graphics.Bitmap
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.GLES30
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import android.util.LruCache
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.coroutines.resume
import kotlin.math.cos
import kotlin.math.sin
import kotlinx.coroutines.suspendCancellableCoroutine

/**
 * Draws the models with OpenGL into bitmaps, on one thread of its own for the whole app. Bitmaps, not a view with a
 * surface: they also work in the pop-up's overlay window, follow every Compose animation, and the still picture is the
 * same drawing as the turning one. The graphics memory is given back once nothing was drawn for a few seconds.
 */
internal object ModelRenderer {
    private val thread by lazy { HandlerThread("models").apply { start() } }
    private val handler by lazy { Handler(thread.looper) }
    private val pictures = object : LruCache<Any, Bitmap>(12 shl 20) {
        override fun sizeOf(key: Any, value: Bitmap) = value.allocationByteCount
    }
    private var gl: Gl? = null
    private var broken = false
    private val release = Runnable { gl?.close(); gl = null }

    /** The finished still picture, if it was drawn before. */
    fun still(model: BudsModel, px: Int, line: Float): Bitmap? = pictures.get(Triple(model, px, line))

    suspend fun drawStill(context: Context, model: BudsModel, px: Int, line: Float): Bitmap? =
        still(model, px, line) ?: draw(context, model, ModelPose(model.rest), px, line, null)?.also { pictures.put(Triple(model, px, line), it) }

    /** Null when the device cannot draw it. [line]: width of the outline in the model's units, of a scene at [CaseScene.FRAME]. [into] is drawn over when it has the size. */
    suspend fun draw(context: Context, model: BudsModel, pose: ModelPose, px: Int, line: Float, into: Bitmap?): Bitmap? =
        draw(context, px, into) { draw(model, pose, it, line) }

    suspend fun draw(context: Context, scene: Scene, px: Int, line: Float, into: Bitmap?): Bitmap? =
        draw(context, px, into) { draw(scene.pieces(), scene.frame, it, line * scene.frame / CaseScene.FRAME, scene.light, scene.closeness) }

    private suspend fun draw(context: Context, px: Int, into: Bitmap?, paint: Gl.(Bitmap) -> Unit): Bitmap? = suspendCancellableCoroutine { done ->
        val app = context.applicationContext
        handler.post {
            handler.removeCallbacks(release)
            val target = into?.takeIf { it.width == px } ?: Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888).apply { setHasMipMap(true) }
            var result: Bitmap? = null
            // A second try with a new context: Android may take it away, for example when the graphics driver restarts.
            for (attempt in 0..1) {
                if (broken || result != null) break
                try {
                    (gl ?: Gl(app).also { gl = it }).paint(target)
                    result = target
                } catch (e: RuntimeException) {
                    Log.w("ModelRenderer", "Could not draw", e)
                    runCatching { gl?.close() }
                    gl = null
                    if (attempt == 1) broken = true
                }
            }
            handler.postDelayed(release, 5_000)
            done.resume(result)
        }
    }

    /** [cups]: the headphones' ear cups come first, so many indices. */
    private class Mesh(val array: Int, val count: Int, val solid: Int, val cups: Int, val middle: FloatArray)

    private class Gl(private val context: Context) {
        private val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        private val egl: android.opengl.EGLContext
        private val surface: android.opengl.EGLSurface
        private val program: Int
        private val places = HashMap<String, Int>()
        private val meshes = HashMap<String, Mesh>()
        private var side = 0
        private val frames = IntArray(2)
        private val buffers = IntArray(3)
        private var pixels = ByteBuffer.allocateDirect(0)

        init {
            val version = IntArray(2)
            check(EGL14.eglInitialize(display, version, 0, version, 1)) { "no display" }
            val configs = arrayOfNulls<EGLConfig>(1)
            val found = IntArray(1)
            EGL14.eglChooseConfig(display, intArrayOf(EGL14.EGL_RENDERABLE_TYPE, 0x40, EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT, // 0x40: ES 3
                EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8, EGL14.EGL_NONE), 0, configs, 0, 1, found, 0)
            check(found[0] > 0) { "no OpenGL ES 3" }
            egl = EGL14.eglCreateContext(display, configs[0], EGL14.EGL_NO_CONTEXT, intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE), 0)
            surface = EGL14.eglCreatePbufferSurface(display, configs[0], intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE), 0)
            check(EGL14.eglMakeCurrent(display, surface, surface, egl)) { "no context" }
            program = GLES30.glCreateProgram()
            for ((kind, file) in listOf(GLES30.GL_VERTEX_SHADER to "model.vert", GLES30.GL_FRAGMENT_SHADER to "model.frag")) {
                val shader = GLES30.glCreateShader(kind)
                GLES30.glShaderSource(shader, context.assets.open("models/$file").use { it.readBytes().decodeToString() })
                GLES30.glCompileShader(shader)
                val ok = IntArray(1)
                GLES30.glGetShaderiv(shader, GLES30.GL_COMPILE_STATUS, ok, 0)
                check(ok[0] != 0) { "$file: ${GLES30.glGetShaderInfoLog(shader)}" }
                GLES30.glAttachShader(program, shader)
            }
            GLES30.glLinkProgram(program)
            val ok = IntArray(1)
            GLES30.glGetProgramiv(program, GLES30.GL_LINK_STATUS, ok, 0)
            check(ok[0] != 0) { GLES30.glGetProgramInfoLog(program) }
            GLES30.glUseProgram(program)
            GLES30.glEnable(GLES30.GL_DEPTH_TEST)
            GLES30.glEnable(GLES30.GL_CULL_FACE)
            GLES30.glClearColor(0f, 0f, 0f, 0f)
            GLES30.glGenFramebuffers(2, frames, 0)
            GLES30.glGenRenderbuffers(3, buffers, 0)
        }

        private fun at(name: String) = places.getOrPut(name) { GLES30.glGetUniformLocation(program, name) }

        /** File: three counts, then the corners (place, slope, corner shade, part, way across the knit), then the triangles. */
        private fun mesh(name: String) = meshes.getOrPut(name) {
            val bytes = context.assets.open("models/$name.mesh").use { it.readBytes() }
            val data = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder()).put(bytes)
            data.rewind()
            val (corners, count, solid) = List(3) { data.getInt(it * 4) }
            fun place(corner: Int, axis: Int) = data.getShort(HEAD + corner * STRIDE + axis * 2) / 64f
            val middle = FloatArray(3) { axis ->
                var low = Float.MAX_VALUE
                var high = -Float.MAX_VALUE
                for (c in 0 until corners) place(c, axis).let { low = minOf(low, it); high = maxOf(high, it) }
                (low + high) / 2
            }
            val array = IntArray(1)
            val stores = IntArray(2)
            GLES30.glGenVertexArrays(1, array, 0)
            GLES30.glGenBuffers(2, stores, 0)
            GLES30.glBindVertexArray(array[0])
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, stores[0])
            data.position(HEAD)
            GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER, corners * STRIDE, data, GLES30.GL_STATIC_DRAW)
            for (i in 0..3) GLES30.glEnableVertexAttribArray(i)
            GLES30.glVertexAttribPointer(0, 3, GLES30.GL_SHORT, false, STRIDE, 0)
            GLES30.glVertexAttribPointer(1, 3, GLES30.GL_SHORT, true, STRIDE, 6)
            GLES30.glVertexAttribPointer(2, 2, GLES30.GL_UNSIGNED_BYTE, false, STRIDE, 12)
            GLES30.glVertexAttribPointer(3, 1, GLES30.GL_UNSIGNED_SHORT, false, STRIDE, 14)
            GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER, stores[1])
            data.position(HEAD + corners * STRIDE)
            GLES30.glBufferData(GLES30.GL_ELEMENT_ARRAY_BUFFER, count * 2, data, GLES30.GL_STATIC_DRAW)
            val cups = (0 until count).firstOrNull { i ->
                val corner = data.getShort(HEAD + corners * STRIDE + i * 2).toInt() and 0xFFFF
                data.get(HEAD + corner * STRIDE + 13).toInt().let { it != 5 && it != 6 }
            } ?: count
            Mesh(array[0], count, solid, cups, middle)
        }

        /** One smoothed frame to draw in and a plain one to read from; they only ever grow. */
        private fun frame(px: Int) {
            if (px <= side) return
            side = px
            val samples = IntArray(1)
            GLES30.glGetIntegerv(GLES30.GL_MAX_SAMPLES, samples, 0)
            for ((i, format) in listOf(GLES30.GL_RGBA8, GLES30.GL_DEPTH_COMPONENT24, GLES30.GL_RGBA8).withIndex()) {
                GLES30.glBindRenderbuffer(GLES30.GL_RENDERBUFFER, buffers[i])
                GLES30.glRenderbufferStorageMultisample(GLES30.GL_RENDERBUFFER, if (i == 2) 0 else minOf(4, samples[0]), format, px, px)
            }
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, frames[0])
            GLES30.glFramebufferRenderbuffer(GLES30.GL_FRAMEBUFFER, GLES30.GL_COLOR_ATTACHMENT0, GLES30.GL_RENDERBUFFER, buffers[0])
            GLES30.glFramebufferRenderbuffer(GLES30.GL_FRAMEBUFFER, GLES30.GL_DEPTH_ATTACHMENT, GLES30.GL_RENDERBUFFER, buffers[1])
            check(GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER) == GLES30.GL_FRAMEBUFFER_COMPLETE) { "no frame of $px" }
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, frames[1])
            GLES30.glFramebufferRenderbuffer(GLES30.GL_FRAMEBUFFER, GLES30.GL_COLOR_ATTACHMENT0, GLES30.GL_RENDERBUFFER, buffers[2])
        }

        fun draw(model: BudsModel, pose: ModelPose, target: Bitmap, line: Float) {
            val mesh = mesh(model.mesh)
            val yaw = Math.toRadians(pose.yaw.toDouble())
            val pitch = Math.toRadians(pose.pitch.toDouble())
            val cy = cos(yaw).toFloat(); val sy = sin(yaw).toFloat(); val cp = cos(pitch).toFloat(); val sp = sin(pitch).toFloat()
            val turn = floatArrayOf(cy, sp * sy, -cp * sy, 0f, cp, sp, sy, -sp * cy, cp * cy)
            if (pose.folded > 0 && model.shape == BudsModel.Shape.HEADPHONES)
                return draw(headphones(model.color, pose.folded).map { it.moved(turn, FloatArray(9) { i -> if (i % 4 == 0) 1f else 0f }, FloatArray(3),
                    floatArrayOf(0f, mesh.middle[1], mesh.middle[2])) }, model.frame, target, line, pose.light)
            // One earbud alone turns around its own middle, a pair around the one between them. In the mesh they show the viewer
            // their inner side; each is turned over in its own place, so the left one stays left at [BudsModel.rest].
            val off = if (model.shape == BudsModel.Shape.PAIR) 2f else if (model.mirrors.size == 1) 1f else 0f
            draw(model.mirrors.flatMap { mirror ->
                listOfNotNull(model.mesh, model.details(mirror)).map {
                    ModelPiece(model, it, ModelPiece.Range.ALL, mirror, turn,
                        floatArrayOf(off * mesh.middle[0] * mirror, mesh.middle[1], mesh.middle[2]))
                }
            }, model.frame, target, line, pose.light)
        }

        /** [light]: 0 drawn, 1 lit. [closeness]: see [Scene]. */
        fun draw(pieces: List<ModelPiece>, frame: Float, target: Bitmap, line: Float, light: Float, closeness: Float = 0f) {
            val px = target.width
            frame(px)
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, frames[0])
            GLES30.glViewport(0, 0, px, px)
            GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT or GLES30.GL_DEPTH_BUFFER_BIT)
            // y points down in the models; the first row read back is the lowest one, so nothing has to be flipped.
            GLES30.glUniform2f(at("uScale"), 2 / frame, 2 / frame)
            GLES30.glUniform1f(at("uLight"), light)
            GLES30.glUniform1f(at("uCloseness"), closeness)
            // The lit one needs less of an outline.
            for (piece in pieces) draw(piece, line * (1 - 0.4f * light))
            GLES30.glBindFramebuffer(GLES30.GL_READ_FRAMEBUFFER, frames[0])
            GLES30.glBindFramebuffer(GLES30.GL_DRAW_FRAMEBUFFER, frames[1])
            // Same size and place on both sides, as smoothed frames require.
            GLES30.glBlitFramebuffer(0, 0, px, px, 0, 0, px, px, GLES30.GL_COLOR_BUFFER_BIT, GLES30.GL_NEAREST)
            GLES30.glBindFramebuffer(GLES30.GL_READ_FRAMEBUFFER, frames[1])
            if (pixels.capacity() != px * px * 4) pixels = ByteBuffer.allocateDirect(px * px * 4).order(ByteOrder.nativeOrder())
            pixels.rewind()
            GLES30.glReadPixels(0, 0, px, px, GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, pixels)
            val error = GLES30.glGetError()
            check(error == GLES30.GL_NO_ERROR) { "OpenGL error $error" }
            pixels.rewind()
            target.copyPixelsFromBuffer(pixels)
        }

        private fun draw(piece: ModelPiece, line: Float) {
            val mesh = mesh(piece.mesh)
            val model = piece.model
            GLES30.glUniformMatrix3fv(at("uTurn"), 1, false, piece.turn, 0)
            piece.bend.let { GLES30.glUniform4f(at("uBend"), it[0], it[1], it[2], it[3]) }
            piece.wear.let { GLES30.glUniform4f(at("uWear"), it[0], it[1], it[2], it[3]) }
            model.colors.let { GLES30.glUniform3fv(at("uColor"), it.size / 3, it, 0) }
            model.deep.let { GLES30.glUniform3fv(at("uDeep"), 1, it, 0) }
            GLES30.glUniform1fv(at("uGloss"), GLOSS.size, GLOSS, 0)
            GLES30.glUniform1fv(at("uCloth"), CLOTH.size, model.cloth, 0)
            // Off: a line of negative width.
            GLES30.glBindVertexArray(mesh.array)
            GLES30.glUniform3f(at("uMirror"), piece.mirror, 1f, 1f)
            GLES30.glUniform3f(at("uMiddle"), piece.middle[0], piece.middle[1], piece.middle[2])
            for (outline in listOf(true, false)) {
                GLES30.glUniform1f(at("uLine"), if (outline) line else 0f)
                // The outline is the far side, a little larger.
                GLES30.glFrontFace(if ((piece.mirror > 0) == outline) GLES30.GL_CW else GLES30.GL_CCW)
                val all = if (outline) mesh.solid else mesh.count
                val from = if (piece.range == ModelPiece.Range.FRAME) mesh.cups else 0
                val to = if (piece.range == ModelPiece.Range.CUPS) mesh.cups else all
                GLES30.glDrawElements(GLES30.GL_TRIANGLES, to - from, GLES30.GL_UNSIGNED_SHORT, from * 2)
            }
        }

        fun close() {
            EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
            EGL14.eglDestroySurface(display, surface)
            EGL14.eglDestroyContext(display, egl) // with everything that was made in it
        }
    }

    private const val HEAD = 12
    private const val STRIDE = 16

    // Per part, see [BudsModel.colors].
    internal val GLOSS = floatArrayOf(1f, 0f, 0.35f, 0.45f, 0.35f, 0f, 0f, 0f, 0f)
    internal val CLOTH = floatArrayOf(0f, 0f, 0f, 0f, 0f, 0f, 0f, 1f, 0f)
    internal val CASE_CLOTH = floatArrayOf(1f, 1f, 1f, 2f, 2f, 2f, 2f, 2f, 2f)
}
