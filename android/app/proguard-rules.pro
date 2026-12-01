# 保留 kotlinx.serialization 生成的序列化器
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.AnnotationsKt
-keepclassmembers class kotlinx.serialization.json.** {
    *** Companion;
}
-keepclasseswithmembers class kotlinx.serialization.json.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep,includedescriptorclasses class dev.openmausbot.android.core.models.**$$serializer { *; }
-keepclassmembers class dev.openmausbot.android.core.models.** {
    *** Companion;
}
-keepclasseswithmembers class dev.openmausbot.android.core.models.** {
    kotlinx.serialization.KSerializer serializer(...);
}
