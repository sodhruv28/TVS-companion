-keep class com.iqube.iqube_companion.** { *; }
-keepclassmembers class android.bluetooth.BluetoothDevice {
    public boolean isConnected();
}
-keep class io.flutter.plugins.** { *; }
-keep class com.baseflow.geolocator.** { *; }
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keep class eu.simonbinder.sqlite3_flutter_libs.** { *; }
-dontwarn java.lang.invoke.StringConcatFactory
