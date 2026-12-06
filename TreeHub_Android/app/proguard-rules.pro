# kotlinx.serialization
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.**
-keepclassmembers class com.treelet.treelethub.hub.** {
    *** Companion;
}
-keepclasseswithmembers class com.treelet.treelethub.hub.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep,includedescriptorclasses class com.treelet.treelethub.hub.**$$serializer { *; }

# EncryptedSharedPreferences / Tink optional annotations
-dontwarn com.google.errorprone.annotations.**
-dontwarn com.google.crypto.tink.**
-keep class com.google.crypto.tink.** { *; }
