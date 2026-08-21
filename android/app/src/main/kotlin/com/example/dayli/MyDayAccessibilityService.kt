package com.example.dayli

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.view.KeyEvent
import android.view.accessibility.AccessibilityEvent

class MyDayAccessibilityService : AccessibilityService() {

    private var lastVolumeUpTime: Long = 0
    private val doublePressGap = 650L

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}

    override fun onInterrupt() {}

    override fun onKeyEvent(event: KeyEvent): Boolean {
        if (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP &&
            event.action == KeyEvent.ACTION_DOWN &&
            event.repeatCount == 0
        ) {
            val now = System.currentTimeMillis()

            if (now - lastVolumeUpTime <= doublePressGap) {
                lastVolumeUpTime = 0
                openMyDayAssistant()
                return true
            }

            lastVolumeUpTime = now
        }

        return false
    }

    private fun openMyDayAssistant() {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("open_myday_assistant", true)
        }
      android.util.Log.d(
    "MYDAY",
    "Launching MainActivity from Accessibility Service"
)

startActivity(intent)
    }
}