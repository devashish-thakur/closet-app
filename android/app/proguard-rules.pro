# ONNX Runtime is called from native code through JNI: keep its Java API intact in release builds.
-keep class ai.onnxruntime.** { *; }
-keep class com.masicai.flutteronnxruntime.** { *; }
-dontwarn ai.onnxruntime.**
