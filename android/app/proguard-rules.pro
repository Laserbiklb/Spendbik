# Spendbik: правила для релизной сборки (оптимизатор R8).
# WorkManager хранит задачи в базе Room; без этих правил R8 переименовывает
# сгенерированный класс базы, и приложение падает при запуске.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
-keep class androidx.work.** { *; }
-dontwarn androidx.work.**
