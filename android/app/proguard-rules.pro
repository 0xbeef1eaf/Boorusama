# Keep ML Kit (GenAI Prompt, OCR, Language ID, Translate) and AICore bridge classes
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**
-keep class com.google.android.gms.internal.mlkit_** { *; }
-dontwarn com.google.android.gms.internal.mlkit_**
-keep class com.google.android.apps.aicore.** { *; }
-dontwarn com.google.android.apps.aicore.**
-keep class com.google.android.aicore.** { *; }
-dontwarn com.google.android.aicore.**
