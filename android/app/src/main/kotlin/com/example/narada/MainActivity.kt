package com.example.narada

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

// audio_service shares this activity's Flutter engine with its service.
class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NaradaWidgetBridge.attach(applicationContext, flutterEngine)
    }
}
