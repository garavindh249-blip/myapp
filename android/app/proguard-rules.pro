# ProGuard / R8 rules for the RELEASE build (Step 9).
#
# Flutter's Gradle plugin already enables R8 for release builds and the Firebase,
# Firestore and FCM SDKs all ship their own consumer rules, so this file only
# covers what THIS app's plugins need in order to survive minification.
#
# Verify any change here by installing the RELEASE apk on a real device and
# exercising: voice notes (record), the camera (image_picker), file picking,
# audio/video playback, push notifications and sign-in. A missing keep rule
# fails silently in debug and throws at runtime in release.

# ---- record (voice notes) -----------------------------------------------
# The recorder talks to the platform through a JS interop observer looked up
# reflectively; R8 cannot see the reference and strips it.
-keep class com.arthenica.record.** { *; }
-keep class com.arthenica.smoothrecord.** { *; }
-keep class io.flutter.plugins.record.** { *; }
-keepclassmembers class com.arthenica.record.** {
    com.arthenica.record.RecordManagerJsInteropObserver impl.*;
}

# ---- image_picker (gallery + camera) ------------------------------------
-keep class io.flutter.plugins.imagepicker.** { *; }

# ---- file_picker --------------------------------------------------------
-keep class com.mr.flutter.plugin.filepicker.** { *; }

# ---- open_filex ---------------------------------------------------------
# Resolves the platform file-association class by name.
-keep class com.pichillilorenzo.flutter_file_openx.** { *; }

# ---- audioplayers / video_player ----------------------------------------
-keep class xyz.luan.audioplayers.** { *; }
-keep class com.unity3d.player.** { *; }

# ---- flutter_local_notifications ----------------------------------------
# Reflection over the notification action classes used by the tap handling.
-keep class com.dexterous.** { *; }
-keep class com.iteam05.** { *; }
-dontwarn com.dexterous.**
-dontwarn com.iteam05.**

# ---- firebase_messaging --------------------------------------------------
# CHANGED (Step 10). firebase_messaging ships consumer rules for its internals,
# but the DESERIALISED `RemoteMessage.data` map is built from keys the app
# supplies at runtime, and the channel/notification classes are resolved
# reflectively by the plugin. Keep the service and receiver classes whole:
# losing them produces a release-only failure where the app launches fine but
# no notification is ever displayed or tapped.
-keep class io.flutter.plugins.firebase.messaging.** { *; }
-keep class com.google.firebase.messaging.** { *; }
-dontwarn com.google.firebase.messaging.**

# ---- Kotlin reflection used by several plugins --------------------------
-keepattributes *Annotation*, InnerClasses, Signature, Exceptions

# Flutter's own rules keep the entry points; these silence the warnings the
# Flutter embedding produces for optional Play Core classes that are absent
# from a plain build.
-dontwarn com.google.android.play.core.**

# ---- Razorpay -----------------------------------------------------------
-keep class com.razorpay.** { *; }
-dontwarn com.razorpay.**
-keepclasseswithmembers class * {
    public <init>(android.content.Context, android.util.AttributeSet, int);
}