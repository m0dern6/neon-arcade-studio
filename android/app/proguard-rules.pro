# Preserve RoomDatabase subclasses and constructors under AGP 9 R8 full mode
# (fixes WorkManagerInitializer crash in play-services-ads -> work-runtime -> room-runtime)
-keep class * extends androidx.room.RoomDatabase {
    *;
}
-keep class androidx.work.impl.WorkDatabase_Impl {
    *;
}
-keep class androidx.work.impl.background.systemjob.SystemJobService {
    *;
}

# Preserve AdMob NativeAd factory implementation
-keep class com.neon.arcade.studio.GridNativeAdFactory {
    *;
}
-keep interface io.flutter.plugins.googlemobileads.NativeAdFactory {
    *;
}

