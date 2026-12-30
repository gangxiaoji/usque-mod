package io.github.zhuge555.xiaozhuge

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.system.OsConstants
import android.util.Log
import io.nekohasekai.libbox.BoxService
import io.nekohasekai.libbox.ExchangeContext
import io.nekohasekai.libbox.InterfaceUpdateListener
import io.nekohasekai.libbox.Libbox
import io.nekohasekai.libbox.LocalDNSTransport
import io.nekohasekai.libbox.NetworkInterface
import io.nekohasekai.libbox.NetworkInterfaceIterator
import io.nekohasekai.libbox.Notification as LibboxNotification
import io.nekohasekai.libbox.PlatformInterface
import io.nekohasekai.libbox.RoutePrefixIterator
import io.nekohasekai.libbox.SetupOptions
import io.nekohasekai.libbox.StringIterator
import io.nekohasekai.libbox.TunOptions
import io.nekohasekai.libbox.WIFIState
import java.io.File
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress
import java.net.NetworkInterface as JavaNetworkInterface

/**
 * sing-box (libbox v1.12.12) VPN service for subscription nodes.
 * Implements libbox PlatformInterface directly; TUN is established here
 * via VpnService.Builder and the fd handed to libbox in openTun().
 * Separate from UsqueVpnService (WARP/MASQUE, :vpn process); Android
 * allows only one active VPN, so starting this revokes the other.
 */
class SingBoxVpnService : VpnService(), PlatformInterface {
    private var boxService: BoxService? = null
    private var tunFd: ParcelFileDescriptor? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopBox()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
            else -> {
                val config = intent?.getStringExtra(EXTRA_CONFIG).orEmpty()
                startForeground(NOTIFICATION_ID, buildNotification())
                Thread({ startBox(config) }, "singbox-start").start()
            }
        }
        return START_STICKY
    }

    override fun onRevoke() {
        stopBox()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
        super.onRevoke()
    }

    override fun onDestroy() {
        stopBox()
        super.onDestroy()
    }

    private fun startBox(config: String) {
        try {
            stopBox()
            val base = File(filesDir, "singbox").apply { mkdirs() }
            File(base, "config.json").writeText(config)
            val options = SetupOptions()
            options.basePath = base.absolutePath
            options.workingPath = File(base, "working").apply { mkdirs() }.absolutePath
            options.tempPath = cacheDir.absolutePath
            options.fixAndroidStack = true
            Libbox.setup(options)
            val service = Libbox.newService(config, this)
            service.start()
            boxService = service
            running = true
            lastError = null
            Log.i(TAG, "sing-box started, core ${Libbox.version()}")
        } catch (e: Throwable) {
            Log.e(TAG, "sing-box start failed", e)
            lastError = e.message ?: e.toString()
            running = false
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
    }

    @Synchronized
    private fun stopBox() {
        try {
            boxService?.close()
        } catch (e: Throwable) {
            Log.w(TAG, "box close failed", e)
        }
        boxService = null
        try {
            tunFd?.close()
        } catch (_: Throwable) {
        }
        tunFd = null
        running = false
    }

    private fun buildNotification(): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "sing-box 节点", NotificationManager.IMPORTANCE_LOW),
        )
        return Notification.Builder(this, CHANNEL_ID)
            .setContentTitle("Usque 节点已连接")
            .setContentText("sing-box 隧道运行中")
            .setSmallIcon(android.R.drawable.stat_sys_warning)
            .setOngoing(true)
            .build()
    }

    // ---- libbox PlatformInterface ----

    override fun localDNSTransport(): LocalDNSTransport = object : LocalDNSTransport {
        override fun raw(): Boolean = false

        override fun lookup(ctx: ExchangeContext, network: String, domain: String) {
            try {
                val addresses = InetAddress.getAllByName(domain)
                    .filter {
                        when (network) {
                            "ip4" -> it is Inet4Address
                            "ip6" -> it is Inet6Address
                            else -> true
                        }
                    }
                    .joinToString("\n") { it.hostAddress ?: "" }
                if (addresses.isEmpty()) ctx.errorCode(3) else ctx.success(addresses)
            } catch (e: Throwable) {
                ctx.errorCode(2)
            }
        }

        override fun exchange(ctx: ExchangeContext, message: ByteArray) {
            ctx.errorCode(2) // raw exchange unsupported; lookup path is used
        }
    }

    override fun usePlatformAutoDetectInterfaceControl(): Boolean = true

    override fun autoDetectInterfaceControl(fd: Int) {
        if (!protect(fd)) throw Exception("protect($fd) failed")
    }

    override fun openTun(options: TunOptions): Int {
        val builder = Builder()
            .setSession("Usque sing-box")
            .setMtu(options.mtu)
            .setBlocking(false)
        var hasAddress = false
        forEachPrefix(options.inet4Address) {
            builder.addAddress(it.first, it.second)
            hasAddress = true
        }
        forEachPrefix(options.inet6Address) {
            builder.addAddress(it.first, it.second)
            hasAddress = true
        }
        if (!hasAddress) builder.addAddress("172.19.0.1", 30)
        try {
            options.dnsServerAddress?.value?.takeIf { it.isNotEmpty() }
                ?.let { builder.addDnsServer(it) }
        } catch (_: Throwable) {
        }
        if (options.autoRoute) {
            var routed = false
            forEachPrefix(options.inet4RouteAddress) {
                builder.addRoute(it.first, it.second)
                routed = true
            }
            forEachPrefix(options.inet6RouteAddress) {
                builder.addRoute(it.first, it.second)
                routed = true
            }
            if (!routed) {
                builder.addRoute("0.0.0.0", 0)
                builder.addRoute("::", 0)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                forEachPrefix(options.inet4RouteExcludeAddress) {
                    builder.excludeRoute(
                        android.net.IpPrefix(InetAddress.getByName(it.first), it.second),
                    )
                }
                forEachPrefix(options.inet6RouteExcludeAddress) {
                    builder.excludeRoute(
                        android.net.IpPrefix(InetAddress.getByName(it.first), it.second),
                    )
                }
            }
        }
        val include = stringList(options.includePackage)
        val exclude = stringList(options.excludePackage)
        if (include.isNotEmpty()) {
            include.forEach { pkg ->
                try {
                    builder.addAllowedApplication(pkg)
                } catch (_: PackageManager.NameNotFoundException) {
                }
            }
        } else {
            (exclude + packageName).distinct().forEach { pkg ->
                try {
                    builder.addDisallowedApplication(pkg)
                } catch (_: PackageManager.NameNotFoundException) {
                }
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setMetered(false)
        }
        val pfd = builder.establish() ?: throw Exception("VpnService.Builder.establish() returned null")
        tunFd = pfd
        return pfd.detachFd()
    }

    override fun writeLog(message: String) {
        Log.i("sing-box", message)
    }

    override fun useProcFS(): Boolean = false

    override fun findConnectionOwner(
        ipProtocol: Int,
        sourceAddress: String,
        sourcePort: Int,
        destinationAddress: String,
        destinationPort: Int,
    ): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return -1
        val cm = getSystemService(ConnectivityManager::class.java)
        val local = java.net.InetSocketAddress(sourceAddress, sourcePort)
        val remote = java.net.InetSocketAddress(destinationAddress, destinationPort)
        return cm.getConnectionOwnerUid(ipProtocol, local, remote)
    }

    override fun packageNameByUid(uid: Int): String =
        packageManager.getPackagesForUid(uid)?.firstOrNull() ?: ""

    override fun uidByPackageName(packageName: String): Int = try {
        packageManager.getPackageUid(packageName, 0)
    } catch (_: PackageManager.NameNotFoundException) {
        -1
    }

    override fun startDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {
        val cm = getSystemService(ConnectivityManager::class.java)
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onLinkPropertiesChanged(network: Network, props: LinkProperties) {
                reportInterface(cm, network, props, listener)
            }

            override fun onAvailable(network: Network) {
                cm.getLinkProperties(network)?.let { reportInterface(cm, network, it, listener) }
            }
        }
        networkCallback = callback
        cm.registerNetworkCallback(
            NetworkRequest.Builder()
                .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
                .build(),
            callback,
        )
        cm.activeNetwork?.let { network ->
            cm.getLinkProperties(network)?.let { reportInterface(cm, network, it, listener) }
        }
    }

    private fun reportInterface(
        cm: ConnectivityManager,
        network: Network,
        props: LinkProperties,
        listener: InterfaceUpdateListener,
    ) {
        val name = props.interfaceName ?: return
        val index = try {
            JavaNetworkInterface.getByName(name)?.index ?: 0
        } catch (_: Throwable) {
            0
        }
        val caps = cm.getNetworkCapabilities(network)
        val expensive = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) != true
        listener.updateDefaultInterface(name, index, expensive, false)
    }

    override fun closeDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {
        networkCallback?.let {
            try {
                getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(it)
            } catch (_: Throwable) {
            }
        }
        networkCallback = null
    }

    @Suppress("DEPRECATION")
    override fun getInterfaces(): NetworkInterfaceIterator {
        val result = mutableListOf<NetworkInterface>()
        val cm = getSystemService(ConnectivityManager::class.java)
        val dnsByInterface = mutableMapOf<String, List<String>>()
        for (network in cm.allNetworks) {
            val props = cm.getLinkProperties(network) ?: continue
            val name = props.interfaceName ?: continue
            dnsByInterface[name] = props.dnsServers.mapNotNull { it.hostAddress }
        }
        val interfaces = JavaNetworkInterface.getNetworkInterfaces()
        while (interfaces.hasMoreElements()) {
            val iface = interfaces.nextElement()
            if (!iface.isUp || iface.isLoopback) continue
            val item = NetworkInterface()
            item.index = iface.index
            item.mtu = iface.mtu
            item.name = iface.name
            item.addresses = StringListIterator(
                iface.interfaceAddresses.map { "${it.address.hostAddress}/${it.networkPrefixLength}" },
            )
            var flags = 0
            if (iface.isUp) flags = flags or OsConstants.IFF_UP
            if (iface.supportsMulticast()) flags = flags or OsConstants.IFF_MULTICAST
            item.flags = flags
            item.type = when {
                iface.name.startsWith("wlan") -> Libbox.InterfaceTypeWIFI
                iface.name.startsWith("rmnet") || iface.name.startsWith("ccmni") ->
                    Libbox.InterfaceTypeCellular
                iface.name.startsWith("eth") -> Libbox.InterfaceTypeEthernet
                else -> Libbox.InterfaceTypeOther
            }
            item.dnsServer = StringListIterator(dnsByInterface[iface.name] ?: emptyList())
            item.metered = false
            result.add(item)
        }
        return NetworkInterfaceListIterator(result)
    }

    override fun underNetworkExtension(): Boolean = false

    override fun includeAllNetworks(): Boolean = false

    override fun readWIFIState(): WIFIState {
        return WIFIState("", "")
    }

    override fun systemCertificates(): StringIterator = StringListIterator(emptyList())

    override fun clearDNSCache() {}

    override fun sendNotification(notification: LibboxNotification) {}

    private fun forEachPrefix(iterator: RoutePrefixIterator?, block: (Pair<String, Int>) -> Unit) {
        if (iterator == null) return
        while (iterator.hasNext()) {
            val prefix = iterator.next() ?: continue
            block(prefix.address() to prefix.prefix())
        }
    }

    private fun stringList(iterator: StringIterator?): List<String> {
        if (iterator == null) return emptyList()
        val values = mutableListOf<String>()
        while (iterator.hasNext()) values.add(iterator.next())
        return values
    }

    companion object {
        private const val TAG = "SingBoxVpnService"
        private const val CHANNEL_ID = "singbox_nodes"
        private const val NOTIFICATION_ID = 4201
        const val ACTION_START = "io.github.zhuge555.xiaozhuge.SINGBOX_START"
        const val ACTION_STOP = "io.github.zhuge555.xiaozhuge.SINGBOX_STOP"
        const val EXTRA_CONFIG = "config"

        @Volatile var running: Boolean = false
        @Volatile var lastError: String? = null
    }
}

class StringListIterator(private val values: List<String>) : StringIterator {
    private var index = 0
    override fun len(): Int = values.size
    override fun hasNext(): Boolean = index < values.size
    override fun next(): String = values[index++]
}

class NetworkInterfaceListIterator(
    private val values: List<NetworkInterface>,
) : NetworkInterfaceIterator {
    private var index = 0
    override fun hasNext(): Boolean = index < values.size
    override fun next(): NetworkInterface = values[index++]
}
