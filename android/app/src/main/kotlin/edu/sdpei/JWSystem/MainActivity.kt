package edu.sdpei.JWSystem

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.KeyguardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQUEST_DEVICE_CREDENTIAL = 9201
    }

    private var pendingCredentialResult: MethodChannel.Result? = null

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
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "edu.sdpei.JWSystem/biometric_auth",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "checkAvailability" -> result.success(checkBiometricAvailability())
                "authenticate" -> {
                    val reason = (call.argument<String>("reason") ?: "请验证您的身份").trim()
                    authenticateWithBiometrics(reason, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun checkBiometricAvailability(): Map<String, Any> {
        val pm = packageManager
        val hasHardwareBio =
            pm.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT) ||
                (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                    pm.hasSystemFeature(PackageManager.FEATURE_FACE)) ||
                (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                    pm.hasSystemFeature(PackageManager.FEATURE_IRIS))

        val keyguardManager = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        val hasDeviceCredential = keyguardManager?.isDeviceSecure == true

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bm = getSystemService(BiometricManager::class.java)
            val bioAllowed = bm?.canAuthenticate(
                BiometricManager.Authenticators.BIOMETRIC_STRONG or
                    BiometricManager.Authenticators.BIOMETRIC_WEAK,
            ) == BiometricManager.BIOMETRIC_SUCCESS
            val anyAllowed = bm?.canAuthenticate(
                BiometricManager.Authenticators.BIOMETRIC_STRONG or
                    BiometricManager.Authenticators.BIOMETRIC_WEAK or
                    BiometricManager.Authenticators.DEVICE_CREDENTIAL,
            ) == BiometricManager.BIOMETRIC_SUCCESS
            val label = when {
                bioAllowed -> "指纹 / 人脸"
                anyAllowed || hasDeviceCredential -> "锁屏密码"
                else -> "不可用"
            }
            return mapOf(
                "available" to (anyAllowed || hasDeviceCredential),
                "hasBiometric" to bioAllowed,
                "label" to label,
            )
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val available = hasHardwareBio || hasDeviceCredential
            val label = when {
                hasHardwareBio -> "指纹 / 人脸"
                hasDeviceCredential -> "锁屏密码"
                else -> "不可用"
            }
            return mapOf(
                "available" to available,
                "hasBiometric" to hasHardwareBio,
                "label" to label,
            )
        }

        return mapOf(
            "available" to hasDeviceCredential,
            "hasBiometric" to false,
            "label" to if (hasDeviceCredential) "锁屏密码" else "不可用",
        )
    }

    @Suppress("DEPRECATION")
    private fun authenticateWithBiometrics(reason: String, result: MethodChannel.Result) {
        val responded = AtomicBoolean(false)
        fun reply(success: Boolean, cancelled: Boolean = false, message: String = "") {
            if (responded.compareAndSet(false, true)) {
                runOnUiThread {
                    result.success(
                        mapOf(
                            "success" to success,
                            "cancelled" to cancelled,
                            "message" to message,
                        ),
                    )
                }
            }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                val builder = BiometricPrompt.Builder(this)
                    .setTitle("身份验证")
                    .setDescription(reason.ifEmpty { "请验证您的身份以继续" })

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    builder.setAllowedAuthenticators(
                        BiometricManager.Authenticators.BIOMETRIC_STRONG or
                            BiometricManager.Authenticators.BIOMETRIC_WEAK or
                            BiometricManager.Authenticators.DEVICE_CREDENTIAL,
                    )
                } else if (Build.VERSION.SDK_INT == Build.VERSION_CODES.Q) {
                    builder.setDeviceCredentialAllowed(true)
                } else {
                    builder.setNegativeButton("取消", mainExecutor) { _, _ ->
                        reply(success = false, cancelled = true, message = "已取消验证")
                    }
                }

                val cancellationSignal = CancellationSignal()
                builder.build().authenticate(
                    cancellationSignal,
                    mainExecutor,
                    object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(
                            authResult: BiometricPrompt.AuthenticationResult?,
                        ) {
                            reply(success = true)
                        }

                        override fun onAuthenticationError(
                            errorCode: Int,
                            errString: CharSequence?,
                        ) {
                            val isCancelled = errorCode == BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED ||
                                errorCode == BiometricPrompt.BIOMETRIC_ERROR_CANCELED
                            reply(
                                success = false,
                                cancelled = isCancelled,
                                message = errString?.toString() ?: "验证未完成",
                            )
                        }

                        override fun onAuthenticationFailed() {
                            // 单次识别失败由系统弹窗提示重试，不立即结束会话。
                        }
                    },
                )
                return
            } catch (e: Exception) {
                reply(success = false, message = e.message ?: "无法调起身份验证")
                return
            }
        }

        // Android 8.1 及以下回退到系统锁屏凭据确认页
        try {
            val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            val intent = km?.createConfirmDeviceCredentialIntent("身份验证", reason)
            if (intent == null) {
                reply(success = false, message = "当前设备未启用锁屏密码")
                return
            }
            pendingCredentialResult?.success(
                mapOf("success" to false, "cancelled" to true, "message" to "验证已被新请求替代"),
            )
            pendingCredentialResult = result
            startActivityForResult(intent, REQUEST_DEVICE_CREDENTIAL)
        } catch (e: Exception) {
            pendingCredentialResult = null
            reply(success = false, message = e.message ?: "无法调起身份验证")
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_DEVICE_CREDENTIAL) {
            val pending = pendingCredentialResult
            pendingCredentialResult = null
            if (pending != null) {
                val ok = resultCode == Activity.RESULT_OK
                pending.success(
                    mapOf(
                        "success" to ok,
                        "cancelled" to !ok,
                        "message" to if (ok) "" else "已取消验证",
                    ),
                )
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
