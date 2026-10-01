package com.example.cinewords

import android.app.PictureInPictureParams
import android.os.Build
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
	private val pipChannelName = "cinewords/picture_in_picture"
	private var pipEnabled = false

	override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
		super.configureFlutterEngine(flutterEngine)

		MethodChannel(flutterEngine.dartExecutor.binaryMessenger, pipChannelName)
			.setMethodCallHandler { call, result ->
				when (call.method) {
					"setAutoEnterEnabled" -> {
						pipEnabled = call.arguments as? Boolean ?: false
						updatePictureInPictureParams()
						result.success(null)
					}
					"enter" -> result.success(enterPictureInPicture())
					else -> result.notImplemented()
				}
			}
	}

	override fun onUserLeaveHint() {
		super.onUserLeaveHint()
		if (pipEnabled && Build.VERSION.SDK_INT in Build.VERSION_CODES.O until Build.VERSION_CODES.S) {
			enterPictureInPicture()
		}
	}

	private fun updatePictureInPictureParams() {
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return

		val params = PictureInPictureParams.Builder()
			.setAspectRatio(Rational(16, 9))
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
			params.setAutoEnterEnabled(pipEnabled)
		}
		setPictureInPictureParams(params.build())
	}

	private fun enterPictureInPicture(): Boolean {
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
		return enterPictureInPictureMode(
			PictureInPictureParams.Builder()
				.setAspectRatio(Rational(16, 9))
				.build(),
		)
	}
}
