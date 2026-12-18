# youtubedl-android unpacks Python/FFmpeg with commons-compress 1.12, which
# creates its zip extra-field classes by reflection (Class.newInstance()).
# R8 full mode removed those constructors, so a fresh install crashed on the
# first music-engine check (ExceptionInInitializerError while unpacking).
-keep class com.yausername.** { *; }
-keep class org.apache.commons.compress.archivers.zip.** { *; }
