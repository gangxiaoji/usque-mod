# JNI entry points are resolved by exact Java class and method names.
-keep class io.github.zhuge555.xiaozhuge.NativeEngine {
    *;
}
-keepclasseswithmembernames class * {
    native <methods>;
}

# Android instantiates these components from the manifest. Keep the service's
# @Keep callbacks as their names are also resolved by Rust through JNI.
-keep class io.github.zhuge555.xiaozhuge.MainActivity { *; }
-keep class io.github.zhuge555.xiaozhuge.UsqueVpnService { *; }
-keep @androidx.annotation.Keep class * { *; }
-keepclassmembers class * {
    @androidx.annotation.Keep <methods>;
}
