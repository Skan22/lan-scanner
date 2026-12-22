package tn.supcom.lan_scanner

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address

/** The few Android calls Dart cannot make itself. Dart side: lib/engine/android_net.dart. */
class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null
    private var pendingPermissions: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lan_scanner/android")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "wifi" -> result.success(wifiAddress())
                    "deviceName" -> result.success("${Build.MANUFACTURER} ${Build.MODEL}")
                    "multicastLock" -> {
                        setMulticastLock(call.arguments as Boolean)
                        result.success(null)
                    }
                    "requestPermissions" -> askPermissions(result)
                    else -> result.notImplemented()
                }
            }
    }

    /** IPv4 address, prefix and router (gateway) of the Wi-Fi network, even when mobile data is the default network. */
    private fun wifiAddress(): Map<String, Any?>? {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        @Suppress("DEPRECATION")
        val wifi = cm.allNetworks.firstOrNull {
            cm.getNetworkCapabilities(it)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
        }
        // Route our sockets through Wi-Fi: on a Wi-Fi without internet, Android would use mobile data.
        cm.bindProcessToNetwork(wifi)
        val properties = wifi?.let { cm.getLinkProperties(it) } ?: return null
        val link = properties.linkAddresses.firstOrNull { it.address is Inet4Address } ?: return null
        val gateway = properties.routes.firstOrNull { it.isDefaultRoute && it.gateway is Inet4Address }?.gateway
        return mapOf(
            "ip" to link.address.hostAddress!!,
            "prefix" to link.prefixLength,
            "gateway" to gateway?.hostAddress,
        )
    }

    /** Without this lock many Wi-Fi chips drop multicast packets, so mDNS/SSDP get no answers. */
    private fun setMulticastLock(on: Boolean) {
        if (on && multicastLock == null) {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            multicastLock = wm.createMulticastLock("lan_scanner").apply {
                setReferenceCounted(false)
                acquire()
            }
        } else if (!on) {
            multicastLock?.release()
            multicastLock = null
        }
    }

    /** Location = read the Wi-Fi name (SSID) only. Answers when the user has chosen; denying is fine. */
    private fun askPermissions(result: MethodChannel.Result) {
        val wanted = mutableListOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        )
        if (Build.VERSION.SDK_INT >= 33) wanted += Manifest.permission.POST_NOTIFICATIONS
        if (Build.VERSION.SDK_INT >= 37) wanted += "android.permission.ACCESS_LOCAL_NETWORK"
        val missing = wanted.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (missing.isEmpty() || pendingPermissions != null) {
            result.success(null)
            return
        }
        pendingPermissions = result
        requestPermissions(missing.toTypedArray(), 1)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != 1) return
        pendingPermissions?.success(null)
        pendingPermissions = null
    }
}
