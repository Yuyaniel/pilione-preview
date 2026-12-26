-keep class com.example.pilinara.AndroidHelper { public *; }
-keep class com.example.pilinara.AndroidHelper$ToDart { public *; }

# VideoFrameProbe reads only these three media_kit_video fields by name.
-keepclassmembers class com.alexmercerind.media_kit_video.MediaKitVideoPlugin { *** videoOutputManager; }
-keepclassmembers class com.alexmercerind.media_kit_video.VideoOutputManager { *** videoOutputs; }
-keepclassmembers class com.alexmercerind.media_kit_video.VideoOutput { *** surfaceTextureEntry; }
