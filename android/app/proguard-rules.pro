# Fixes immediate Android release startup crash in google_mobile_ads + R8 full mode
# (https://github.com/googleads/googleads-mobile-flutter/issues/1532):
# play-services-ads pulls WorkManager 2.7.0, whose InitializationProvider instantiates
# WorkDatabase_Impl via reflection before MainActivity or Flutter starts.
-keep class androidx.work.impl.WorkDatabase_Impl { <init>(); }
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase { *; }
-keep class androidx.work.WorkerParameters
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}

# Keep Google Mobile Ads & UMP reflection entrypoints intact under R8
-keep class com.google.android.gms.ads.MobileAdsInitProvider { *; }
-keep class io.flutter.plugins.googlemobileads.** { *; }
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod

# Keep ML Kit Selfie & Subject Segmentation reflection/JNI entrypoints under R8 full mode
-keep class com.google.mlkit.vision.segmentation.** { *; }
-keep class com.google.mlkit.vision.common.** { *; }
-keep class com.google.mlkit.common.** { *; }
-keep class com.google_mlkit_selfie_segmentation.** { *; }
-keep class com.google_mlkit_subject_segmentation.** { *; }
-keep class com.google.android.gms.common.moduleinstall.** { *; }
