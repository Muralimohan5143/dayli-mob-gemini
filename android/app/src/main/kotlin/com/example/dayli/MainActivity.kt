package com.example.dayli

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import android.net.Uri


class MainActivity : FlutterActivity() {
    private val assistantChannelName = "dayli/myday_assistant"
    private val appsChannelName = "dayli/apps"
    private val upiChannelName = "dayli/upi"

   

  private val upiRequestCode = 9001
private var pendingUpiResult: MethodChannel.Result? = null

    companion object {
        var pendingOpenMyDayAssistant: Boolean = false
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        if (intent?.getBooleanExtra("open_myday_assistant", false) == true) {
            pendingOpenMyDayAssistant = true
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            assistantChannelName
        ).setMethodCallHandler { call, result ->
            if (call.method == "consumeOpenMyDayAssistant") {
                val shouldOpen = pendingOpenMyDayAssistant
                pendingOpenMyDayAssistant = false
                result.success(shouldOpen)
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            appsChannelName
        ).setMethodCallHandler { call, result ->
            if (call.method == "launchAppByName") {
                val appName = call.argument<String>("appName") ?: ""
                val launched = launchAppByName(appName)
                result.success(launched)
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            upiChannelName
        ).setMethodCallHandler { call, result ->

            if (call.method == "startUpiPayment") {

                val upiUri = call.argument<String>("upiUri") ?: ""

                if (upiUri.isBlank()) {
                    result.error(
                        "INVALID_UPI_URI",
                        "UPI URI is empty",
                        null
                    )
                    return@setMethodCallHandler
                }

                try {
                    val intent = Intent(
                        Intent.ACTION_VIEW,
                        Uri.parse(upiUri)
                    )

                    val chooser = Intent.createChooser(
                        intent,
                        "Pay with UPI"
                    )

                pendingUpiResult = result
startActivityForResult(chooser, upiRequestCode)

                } catch (e: Exception) {
                    pendingUpiResult = null

                    result.error(
                        "UPI_LAUNCH_FAILED",
                        e.message,
                        null
                    )
                }

            } else {
                result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)

        if (intent.getBooleanExtra("open_myday_assistant", false)) {
            pendingOpenMyDayAssistant = true

            flutterEngine?.dartExecutor?.binaryMessenger?.let {
                MethodChannel(it, assistantChannelName)
                    .invokeMethod("openMyDayAssistant", null)
            }
        }
    }

    override fun onActivityResult(
    requestCode: Int,
    resultCode: Int,
    data: Intent?
) {
    super.onActivityResult(requestCode, resultCode, data)

    if (requestCode != upiRequestCode) {
        return
    }

    val response =
        data?.getStringExtra("response")
            ?: data?.dataString
            ?: ""

    pendingUpiResult?.success(
        mapOf(
            "resultCode" to resultCode,
            "response" to response
        )
    )

    pendingUpiResult = null
}

    private fun launchAppByName(appName: String): Boolean {
        val query = appName.lowercase(Locale.getDefault()).trim()
        if (query.isEmpty()) return false

        val launcherIntent = Intent(Intent.ACTION_MAIN, null).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }

        val apps = packageManager.queryIntentActivities(
            launcherIntent,
            0
        )

        var matchedPackage: String? = null

        for (app in apps) {
            val label = app.loadLabel(packageManager).toString()
            val labelLower = label.lowercase(Locale.getDefault())

            if (
                labelLower == query ||
                labelLower.contains(query)
            ) {
                matchedPackage = app.activityInfo.packageName
                break
            }
        }

        if (matchedPackage == null) return false

        val launchIntent =
            packageManager.getLaunchIntentForPackage(
                matchedPackage
            ) ?: return false

        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

        startActivity(launchIntent)

        return true
    }
}

class MyDayWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("open_myday_assistant", true)
            }

            val pendingIntent = PendingIntent.getActivity(
                context,
                appWidgetId,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val views = RemoteViews(context.packageName, R.layout.myday_widget)
            views.setOnClickPendingIntent(R.id.myday_widget_button, pendingIntent)

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}