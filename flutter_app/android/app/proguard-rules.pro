# WorkManager (pulled in by the ads SDK) creates these by reflection. Its bundled rules keep the
# classes but not their constructors, which R8 full mode then removes: the app crashed at launch.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class * extends androidx.work.InputMerger { <init>(); }
