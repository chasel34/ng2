package com.chasel.ng2n.ui.image

import android.net.Uri
import android.widget.VideoView
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.chasel.ng2n.core.local.INITIAL_IMAGE_ASPECT
import kotlin.math.max

@Composable
fun GifMp4Player(
  url: String,
  modifier: Modifier = Modifier,
) {
  var aspect by remember(url) { mutableFloatStateOf(INITIAL_IMAGE_ASPECT) }
  var failed by remember(url) { mutableStateOf(false) }
  val lifecycleOwner = LocalLifecycleOwner.current
  val holder = remember { VideoViewHolder() }

  DisposableEffect(lifecycleOwner, url) {
    val observer = LifecycleEventObserver { _, event ->
      when (event) {
        Lifecycle.Event.ON_RESUME -> holder.view?.start()
        Lifecycle.Event.ON_PAUSE -> holder.view?.pause()
        else -> Unit
      }
    }
    lifecycleOwner.lifecycle.addObserver(observer)
    onDispose {
      lifecycleOwner.lifecycle.removeObserver(observer)
      holder.view?.stopPlayback()
    }
  }

  if (failed) {
    PlaceholderRow(text = "视频加载失败", modifier = modifier)
    return
  }

  Box(
    modifier = modifier
      .fillMaxWidth()
      .aspectRatio(aspect.coerceAtLeast(0.1f))
      .clip(RoundedCornerShape(10.dp))
      .background(MaterialTheme.colorScheme.surfaceVariant),
  ) {
    AndroidView(
      factory = { context ->
        VideoView(context).apply {
          setOnPreparedListener { player ->
            player.isLooping = true
            player.setVolume(0f, 0f)
            val width = player.videoWidth
            val height = player.videoHeight
            if (width > 0 && height > 0) {
              aspect = width.toFloat() / max(1, height).toFloat()
            }
            start()
          }
          setOnErrorListener { _, _, _ ->
            failed = true
            true
          }
          setVideoURI(Uri.parse(url))
          tag = url
          holder.view = this
        }
      },
      update = { view ->
        holder.view = view
        if (view.tag != url) {
          view.tag = url
          view.setVideoURI(Uri.parse(url))
        }
      },
      modifier = Modifier.fillMaxSize(),
    )
  }
}

private class VideoViewHolder {
  var view: VideoView? = null
}
