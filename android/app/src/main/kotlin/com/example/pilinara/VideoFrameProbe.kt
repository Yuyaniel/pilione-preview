package com.example.pilinara

import android.graphics.SurfaceTexture
import com.alexmercerind.media_kit_video.MediaKitVideoPlugin
import com.alexmercerind.media_kit_video.VideoOutput
import com.alexmercerind.media_kit_video.VideoOutputManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.view.TextureRegistry
import java.lang.reflect.Field

/** Read-only texture timestamp lookup. Reflection failures safely return null. */
internal object VideoFrameProbe {
  private class Fields(
    val managerField: Field,
    val outputsField: Field,
    val entryField: Field,
  )

  private val fields: Fields? by lazy {
    try {
      Fields(
        MediaKitVideoPlugin::class.java.getDeclaredField("videoOutputManager").apply {
          isAccessible = true
        },
        VideoOutputManager::class.java.getDeclaredField("videoOutputs").apply {
          isAccessible = true
        },
        VideoOutput::class.java.getDeclaredField("surfaceTextureEntry").apply {
          isAccessible = true
        },
      )
    } catch (_: Exception) {
      null
    }
  }

  fun timestamp(engine: FlutterEngine?, textureId: Long): Long? {
    if (engine == null) return null
    val f = fields ?: return null
    return try {
      val plugin = engine.plugins.get(MediaKitVideoPlugin::class.java) ?: return null
      val manager = f.managerField.get(plugin) ?: return null
      val outputs = f.outputsField.get(manager) as? Map<*, *> ?: return null
      for (output in outputs.values.toList()) {
        if (output == null) continue
        val entry = f.entryField.get(output) as? TextureRegistry.SurfaceTextureEntry
          ?: continue
        if (entry.id() != textureId) continue
        val surfaceTexture: SurfaceTexture = entry.surfaceTexture() ?: continue
        return surfaceTexture.timestamp.takeIf { it > 0 }
      }
      null
    } catch (_: Exception) {
      null
    }
  }
}
