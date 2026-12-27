# Room 在运行时通过反射调用 *_Impl 的无参构造器来实例化数据库,
# R8 看不到反射调用点,会把这个构造器当死代码删除,
# 导致 WorkManager 在应用启动时(androidx.startup 阶段)初始化崩溃闪退。
# room-runtime 2.5.0 自带的 consumer 规则只保类名不保构造器,这里显式补上。
-keep class * extends androidx.room.RoomDatabase {
    <init>();
}

# 保留宿主 Activity 与原生 MethodChannel 入口（小组件权限、指纹/人脸验证）
-keep class edu.sdpei.JWSystem.MainActivity { *; }

# Release 包移除冗余的 Android 调试级日志调用（保留 w/e 以便排查线上异常）
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int i(...);
}
