package io.jeph.apollo.assistant.orb.pictures

import android.app.Activity
import android.app.Instrumentation
import android.content.res.Resources
import android.graphics.Bitmap
import android.os.Bundle
import io.jeph.apollo.assistant.orb.pictures.scenes.PICTURE_SIDE
import io.jeph.apollo.assistant.orb.pictures.scenes.PIP_SCENES
import io.jeph.apollo.assistant.orb.pictures.scenes.PipPlay
import io.jeph.apollo.assistant.orb.pictures.scenes.PipScene
import io.jeph.apollo.assistant.orb.pictures.scenes.SEAT
import io.jeph.apollo.assistant.orb.pictures.scenes.describePictures
import io.jeph.apollo.assistant.orb.pip.PipFigure
import io.jeph.apollo.assistant.orb.pip.pipStudio
import io.jeph.apollo.drawing.CanvasPen
import java.io.File

/** Draws all [PIP_SCENES] into files for `apollo-dev pip draw`. */
class PipPictures : Instrumentation() {
    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        start()
    }

    override fun onStart() {
        super.onStart()
        runCatching(::drawAll).fold(
            onSuccess = { finish(Activity.RESULT_OK, Bundle.EMPTY) },
            onFailure = {
                val failure = Bundle().apply { putString("failure", it.stackTraceToString()) }
                finish(Activity.RESULT_CANCELED, failure)
            }
        )
    }

    private fun drawAll() {
        val folder = File(targetContext.getExternalFilesDir(null), "pip-pictures")
        check(!folder.exists() || folder.deleteRecursively()) { "Can't empty $folder" }
        check(folder.mkdirs()) { "Can't create $folder" }
        PipCamera(PICTURE_SIDE).use { camera ->
            PIP_SCENES.forEach { targetContext.resources.draw(it, camera, folder) }
        }
        File(folder, "pictures.json").writeText(describePictures())
    }

    private fun Resources.draw(scene: PipScene, camera: PipCamera, folder: File) {
        val play = PipPlay(scene)
        val figure = PipFigure(pipStudio(this), scene.hat, play.pip)
        val pen = CanvasPen()
        play.perform(figure::showHatChange) { times ->
            camera.look { canvas ->
                figure.draw(pen.on(canvas), SEAT)
                figure.drawWand(pen.on(canvas), SEAT)
            }
            if (times.isEmpty()) return@perform
            val picture = camera.take()
            times.forEach { picture.save(File(folder, "${scene.pictureName(it)}.png")) }
        }
    }

    private fun Bitmap.save(file: File) = file.outputStream().use {
        check(compress(Bitmap.CompressFormat.PNG, BEST_QUALITY, it)) { "Can't save $file" }
    }
}

private const val BEST_QUALITY = 100
