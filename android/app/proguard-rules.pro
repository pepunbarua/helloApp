# Notification cancellation reads a Gson TypeToken<ArrayList<NotificationDetails>>.
# R8 full mode requires both ends of the generic signature to be kept.
-keepattributes Signature,InnerClasses,EnclosingMethod
-keep,allowobfuscation class com.google.gson.reflect.TypeToken
-keep,allowobfuscation class * extends com.google.gson.reflect.TypeToken
-keep class com.dexterous.flutterlocalnotifications.models.** { *; }
