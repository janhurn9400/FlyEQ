# Room databases are created by reflection (`<Name>_Impl`). WorkManager, which Glance uses for widget updates,
# brings one: without this the release build crashes at start ("Failed to create an instance of WorkDatabase").
-keep class * extends androidx.room.RoomDatabase { <init>(); }
