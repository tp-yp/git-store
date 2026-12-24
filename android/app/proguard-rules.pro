# ML Kit creates its parts by name, and its native library looks classes up by
# name, so shrinking must leave them alone.
-keep class com.google.mlkit.** { *; }
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
