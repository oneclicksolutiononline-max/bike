# Called by name from Android or from Flutter.
-keep class com.mybike.my_bike.** { *; }

# Text recognition: only the Latin model is in the app; the plugin names the others too.
# Its parts are found by the names in the manifest when the app starts; without one of them
# the app does not open at all.
-keep class * implements com.google.firebase.components.ComponentRegistrar { *; }
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text** { *; }
# The same for taking the background off a photo.
-keep class com.google.android.gms.internal.mlkit_vision_subject_segmentation** { *; }
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# Notifications are kept as JSON by Gson, which needs names and generic types.
-keepattributes Signature,*Annotation*,InnerClasses,EnclosingMethod
-keep class com.dexterous.** { *; }
-keep class * extends com.google.gson.TypeAdapter
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer
-keepclassmembers,allowobfuscation class * {
  @com.google.gson.annotations.SerializedName <fields>;
}
-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken
-keep,allowobfuscation,allowshrinking class * extends com.google.gson.reflect.TypeToken

# Maps with directions talks to its native half by name.
-keep class com.google.android.libraries.navigation.** { *; }
-keep class com.google.android.libraries.mapsplatform.** { *; }
-keep class com.google.maps.flutter.navigation.** { *; }

-dontwarn com.google.android.gms.**
-dontwarn org.apache.**
-dontwarn javax.annotation.**
