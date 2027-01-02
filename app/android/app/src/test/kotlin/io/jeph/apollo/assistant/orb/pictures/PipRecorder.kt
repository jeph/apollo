package io.jeph.apollo.assistant.orb.pictures

import io.jeph.apollo.assistant.orb.pictures.scenes.PICTURE_SIDE
import io.jeph.apollo.assistant.orb.pictures.scenes.PIP_SCENES
import io.jeph.apollo.assistant.orb.pictures.scenes.PipPlay
import io.jeph.apollo.assistant.orb.pictures.scenes.PipScene
import io.jeph.apollo.assistant.orb.pictures.scenes.SEAT
import io.jeph.apollo.assistant.orb.pictures.scenes.describePictures
import io.jeph.apollo.assistant.orb.pip.PipFigure
import io.jeph.apollo.drawing.Recording
import java.io.File
import java.io.OutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.json.JSONObject
import org.junit.Assume.assumeTrue
import org.junit.Test

/** Records the pictures of `PipPictures` for `apollo-dev pip draw-mac`, and nothing otherwise. */
class PipRecorder {
    @Test
    fun `should record every frame of every scene`() {
        val path = System.getenv("PIP_FRAMES").orEmpty()
        assumeTrue(path.isNotEmpty())
        val folder = File(path).apply { mkdirs() }
        val shaders = File("../../shaders/pip").listFiles { it.extension == "frag" }.orEmpty()
        val scenes = File(folder, "frames.bin").outputStream().buffered().use { frames ->
            PIP_SCENES.map { it.recordTo(frames) }
        }
        val list = mapOf(
            "side" to PICTURE_SIDE,
            "shaders" to shaders.map { it.nameWithoutExtension },
            "scenes" to scenes
        )
        File(folder, "frames.json").writeText(JSONObject(list).toString())
        File(folder, "pictures.json").writeText(describePictures())
    }

    private fun PipScene.recordTo(out: OutputStream): Map<String, Any> {
        val recording = Recording()
        val play = PipPlay(this)
        val figure = PipFigure(recording.studio, hat, play.pip)
        val frames = mutableListOf<List<Any>>()
        play.perform(figure::showHatChange) { times ->
            figure.draw(recording.pen, SEAT)
            figure.drawWand(recording.pen, SEAT)
            out.write(recording.toBytes())
            frames += listOf(recording.size, times.map(::pictureName))
            recording.startAgain()
        }
        return mapOf("programs" to recording.programs, "frames" to frames)
    }

    private fun Recording.toBytes(): ByteArray {
        val bytes = ByteBuffer.allocate(size * Float.SIZE_BYTES).order(ByteOrder.LITTLE_ENDIAN)
        bytes.asFloatBuffer().put(steps, 0, size)
        return bytes.array()
    }
}
