package edu.sdpei.JWSystem

import android.Manifest
import android.app.AlarmManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "edu.sdpei.JWSystem/widget_permission",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getWidgetPermissionStatus" -> result.success(readWidgetPermissionStatus())
                "openAutostartSettings" -> result.success(openAutostartSettings())
                "openBatteryOptimizationSettings" -> result.success(openBatteryOptimizationSettings())
                "openNotificationSettings" -> result.success(openNotificationSettings())
                "openExactAlarmSettings" -> result.success(openExactAlarmSettings())
                else -> result.notImplemented()
            }
        }
    }

    private fun detectOemFamily(): Pair<String, String> {
        val m = Build.MANUFACTURER.lowercase()
        val b = Build.BRAND.lowercase()
        val combined = "$m $b"
        return when {
            combined.contains("xiaomi") || combined.contains("redmi") || combined.contains("poco") ->
                "xiaomi" to "小米 / 红米 (HyperOS / MIUI)"
            combined.contains("honor") ->
                "honor" to "荣耀 (MagicOS)"
            combined.contains("huawei") ->
                "huawei" to "华为 (HarmonyOS / EMUI)"
            combined.contains("oppo") || combined.contains("oneplus") || combined.contains("realme") ->
                "oppo" to "OPPO / 一加 / 真我 (ColorOS)"
            combined.contains("vivo") || combined.contains("iqoo") ->
                "vivo" to "vivo / iQOO (OriginOS)"
            combined.contains("samsung") ->
                "samsung" to "三星 (One UI)"
            combined.contains("meizu") ->
                "meizu" to "魅族 (Flyme)"
            else ->
                "generic" to (Build.BRAND.ifBlank { "Android" })
        }
    }

    private fun readWidgetPermissionStatus(): Map<String, Any> {
        val sdkInt = Build.VERSION.SDK_INT
        val exactAlarmRequired = sdkInt >= Build.VERSION_CODES.S
        val canScheduleExactAlarms = if (exactAlarmRequired) {
            val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
            alarmManager.canScheduleExactAlarms()
        } else {
            true
        }

        val notificationRequired = sdkInt >= Build.VERSION_CODES.TIRAMISU
        val runtimeNotifGranted = if (notificationRequired) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
        val systemNotifEnabled = NotificationManagerCompat.from(this).areNotificationsEnabled()
        val notificationGranted = runtimeNotifGranted && systemNotifEnabled

        val batteryOptimizationRequired = sdkInt >= Build.VERSION_CODES.M
        val isIgnoringBatteryOptimizations = if (batteryOptimizationRequired) {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            pm?.isIgnoringBatteryOptimizations(packageName) == true
        } else {
            true
        }

        val (oemFamily, oemDisplayName) = detectOemFamily()
        val isXiaomiFamily = oemFamily == "xiaomi"

        return mapOf(
            "canScheduleExactAlarms" to canScheduleExactAlarms,
            "exactAlarmRequired" to exactAlarmRequired,
            "notificationGranted" to notificationGranted,
            "notificationRequired" to notificationRequired,
            "isXiaomiFamily" to isXiaomiFamily,
            "oemFamily" to oemFamily,
            "oemDisplayName" to oemDisplayName,
            "isIgnoringBatteryOptimizations" to isIgnoringBatteryOptimizations,
            "batteryOptimizationRequired" to batteryOptimizationRequired,
            "sdkInt" to sdkInt,
        )
    }

    private fun openAutostartSettings(): Boolean {
        val (oemFamily, _) = detectOemFamily()
        val oemIntents = when (oemFamily) {
            "xiaomi" -> listOf(
                componentIntent(
                    "com.miui.securitycenter",
                    "com.miui.permcenter.autostart.AutoStartManagementActivity",
                ),
                componentIntent(
                    "com.miui.securitycenter",
                    "com.miui.permcenter.permissions.PermissionsEditorActivity",
                ).putExtra("extra_pkgname", packageName),
            )
            "huawei" -> listOf(
                componentIntent(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
                ),
                componentIntent(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.appcontrol.activity.StartupAppControlActivity",
                ),
                componentIntent(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.optimize.process.ProtectActivity",
                ),
            )
            "honor" -> listOf(
                componentIntent(
                    "com.hihonor.systemmanager",
                    "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
                ),
                componentIntent(
                    "com.hihonor.systemmanager",
                    "com.hihonor.systemmanager.appcontrol.activity.StartupAppControlActivity",
                ),
                componentIntent(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
                ),
            )
            "oppo" -> listOf(
                componentIntent(
                    "com.coloros.safecenter",
                    "com.coloros.safecenter.permission.startup.StartupAppListActivity",
                ),
                componentIntent(
                    "com.coloros.safecenter",
                    "com.coloros.safecenter.startupapp.StartupAppListActivity",
                ),
                componentIntent(
                    "com.oplus.safecenter",
                    "com.oplus.safecenter.permission.startup.StartupAppListActivity",
                ),
                componentIntent(
                    "com.oppo.safe",
                    "com.oppo.safe.permission.startup.StartupAppListActivity",
                ),
            )
            "vivo" -> listOf(
                componentIntent(
                    "com.iqoo.secure",
                    "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager",
                ),
                componentIntent(
                    "com.vivo.permissionmanager",
                    "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
                ),
                componentIntent(
                    "com.iqoo.secure",
                    "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity",
                ),
            )
            "samsung" -> listOf(
                componentIntent(
                    "com.samsung.android.lool",
                    "com.samsung.android.sm.battery.ui.BatteryActivity",
                ),
                componentIntent(
                    "com.samsung.android.sm_cn",
                    "com.samsung.android.sm.ui.battery.BatteryActivity",
                ),
            )
            "meizu" -> listOf(
                componentIntent(
                    "com.meizu.safe",
                    "com.meizu.safe.permission.SmartBGActivity",
                ),
                componentIntent(
                    "com.meizu.safe",
                    "com.meizu.safe.security.SHOW_APPSEC",
                ).putExtra("packageName", packageName),
            )
            else -> emptyList()
        }

        val fallbacks = listOf(appDetailsIntent())
        return tryLaunchFirst(oemIntents + fallbacks)
    }

    private fun openBatteryOptimizationSettings(): Boolean {
        val (oemFamily, _) = detectOemFamily()
        val intents = mutableListOf<Intent>()

        when (oemFamily) {
            "xiaomi" -> intents.add(
                componentIntent(
                    "com.miui.powerkeeper",
                    "com.miui.powerkeeper.ui.HiddenAppsConfigActivity",
                ).apply {
                    putExtra("package_name", packageName)
                    putExtra("package_label", "教务小助手")
                },
            )
            "huawei" -> intents.add(
                componentIntent(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.power.ui.HwPowerManagerActivity",
                ),
            )
            "honor" -> intents.add(
                componentIntent(
                    "com.hihonor.systemmanager",
                    "com.hihonor.systemmanager.power.ui.HwPowerManagerActivity",
                ),
            )
            "oppo" -> intents.add(
                componentIntent(
                    "com.oplus.battery",
                    "com.oplus.powermanager.fuelgaue.PowerUsageModelActivity",
                ),
            )
            "vivo" -> intents.add(
                componentIntent(
                    "com.vivo.abe",
                    "com.vivo.applicationbehaviorengine.ui.ExcessivePowerManagerActivity",
                ),
            )
            "samsung" -> intents.add(
                componentIntent(
                    "com.samsung.android.lool",
                    "com.samsung.android.sm.battery.ui.BatteryActivity",
                ),
            )
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            intents.add(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
        }
        intents.add(appDetailsIntent())
        return tryLaunchFirst(intents)
    }

    private fun openNotificationSettings(): Boolean {
        val intents = mutableListOf<Intent>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            intents.add(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                },
            )
        }
        intents.add(appDetailsIntent())
        return tryLaunchFirst(intents)
    }

    private fun openExactAlarmSettings(): Boolean {
        val intents = mutableListOf<Intent>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            intents.add(
                Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                    data = Uri.fromParts("package", packageName, null)
                },
            )
        }
        intents.add(appDetailsIntent())
        return tryLaunchFirst(intents)
    }

    private fun componentIntent(pkg: String, cls: String): Intent =
        Intent().apply { component = ComponentName(pkg, cls) }

    private fun appDetailsIntent(): Intent =
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = Uri.fromParts("package", packageName, null)
        }

    private fun tryLaunchFirst(intents: List<Intent>): Boolean {
        for (intent in intents) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return true
            } catch (_: Exception) {
                // Try next OEM/standard fallback.
            }
        }
        return false
    }
}
