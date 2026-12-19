# Kept for release builds (R8). The native engine libraries look up these
# Java classes, methods and fields by name through JNI, so R8 must not
# remove or rename them. Without these rules the engine aborts at start with
# "no static method SDLActivity.clipboardGetText()".
-keep class org.libsdl.app.** { *; }
-keep class com.mkxpz.** { *; }
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}
# LibretroDroid (GBA/DS emulators): its native library builds these classes
# and reads their fields through JNI.
-keep class com.swordfish.libretrodroid.** { *; }
# Commons Compress refers to optional libraries Retrodex doesn't ship
# (zstd, brotli, asm, OSGi...): only the zip and xz parts are used.
-dontwarn org.apache.commons.compress.**
-dontwarn org.tukaani.xz.**
# ExtraFieldUtils creates the zip extra fields by reflection (Class ->
# no-argument constructor) in its static initializer: without their
# constructors every zip fails with ExceptionInInitializerError.
-keep class * implements org.apache.commons.compress.archivers.zip.ZipExtraField { <init>(); }
