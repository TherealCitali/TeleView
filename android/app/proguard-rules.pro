# Flutter / Dart R8 (ProGuard) rules.
#
# Flutter's R8 configuration keeps most of its own rules in the SDK.
# These supplementary rules preserve classes that may be accessed
# reflectively by the Dart VM or plugins.

# Keep Flutter engine and embedding classes.
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Keep Dart entrypoints and generated annotation classes.
-keep class * extends io.flutter.embedding.** { *; }

# Keep classes referenced via reflection in path_provider / http.
-keep class io.flutter.plugins.pathprovider.** { *; }

# Keep annotations.
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod

# The Dart VM may reference certain classes reflectively.
-keep class com.therealcitali.teleview.** { *; }
