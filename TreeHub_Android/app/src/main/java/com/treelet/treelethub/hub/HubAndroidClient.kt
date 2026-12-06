package com.treelet.treelethub.hub

import android.content.Context
import androidx.annotation.StringRes
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.provider.Settings
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.BufferedReader
import java.io.BufferedWriter
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import javax.net.ssl.SSLSocket
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import com.treelet.treelethub.R
import com.treelet.treelethub.locale.HubAndroidUILanguage

enum class HubClientPhase {
    Idle,
    Browsing,
    Connecting,
    Paired,
}

data class HubAndroidUiState(
    val phase: HubClientPhase = HubClientPhase.Idle,
    val pages: List<HubPageConfig> = listOf(HubPageConfig(id = 0, title = "Apps").normalized()),
    val layoutApplyEpoch: Long = 0L,
    val serverReportsSubscriptionActive: Boolean = false,
    val remoteInputAvailable: Boolean = false,
    val pinInput: String = "",
    val lastError: String? = null,
    val serverDisconnectAlertMessage: String? = null,
    val didLoadCachedPairing: Boolean = false,
    val discoveredServiceNames: List<String> = emptyList(),
)

class HubAndroidClient(
    private val appContext: Context,
    private val scope: CoroutineScope,
) {
    private val nsdManager = appContext.getSystemService(Context.NSD_SERVICE) as NsdManager
    private var browser: NsdManager.DiscoveryListener? = null
    private var resolveListener: NsdManager.ResolveListener? = null

    private var socket: SSLSocket? = null
    private var pendingHelloNonce: String? = null
    private var pendingCertSHA256: String? = null
    private var pendingPairPin: String? = null
    private var reader: BufferedReader? = null
    private var writer: BufferedWriter? = null
    private val writeMutex = Mutex()

    private var readJob: Job? = null
    private var heartbeatJob: Job? = null

    private var pendingBonjourName: String? = null
    private var cachedBonjourNameForRestore: String? = null
    private var wantsAutoConnectAfterBrowse = false
    private var isSilentReconnect = false
    private val lastSilentReceiveReconnectAt = AtomicLong(0L)

    private val discoveredByName = ConcurrentHashMap<String, NsdServiceInfo>()

    private val _state = MutableStateFlow(HubAndroidUiState())
    val state: StateFlow<HubAndroidUiState> = _state.asStateFlow()

    private fun update(transform: (HubAndroidUiState) -> HubAndroidUiState) {
        _state.value = transform(_state.value)
    }

    private fun localizedContext(): Context = HubAndroidUILanguage.wrapContext(appContext)

    private fun str(@StringRes id: Int): String = localizedContext().getString(id)

    private fun str(@StringRes id: Int, vararg args: Any): String = localizedContext().getString(id, *args)

    companion object {
        const val customDeviceNameKey = "treelethub.device.displayName"
    }

    fun restorePairingFromDiskOnLaunch() {
        val cache = HubPairingStore.load(appContext) ?: return
        update {
            it.copy(
                pinInput = cache.pin,
                didLoadCachedPairing = true,
            )
        }
        cachedBonjourNameForRestore = cache.bonjourServiceName
        isSilentReconnect = true
        wantsAutoConnectAfterBrowse = true
        startBrowsing()
    }

    fun reconnectFromCacheIfNeededOnForeground() {
        if (_state.value.phase == HubClientPhase.Paired) {
            sendRequestLayoutToMac()
            return
        }
        if (_state.value.phase == HubClientPhase.Browsing || _state.value.phase == HubClientPhase.Connecting) {
            return
        }
        val cache = HubPairingStore.load(appContext) ?: return
        update { it.copy(pinInput = cache.pin) }
        cachedBonjourNameForRestore = cache.bonjourServiceName
        isSilentReconnect = true
        wantsAutoConnectAfterBrowse = true
        startBrowsing()
    }

    fun startBrowsing() {
        tearDownBrowserOnly()
        if (!isSilentReconnect) {
            update { it.copy(lastError = null) }
        }
        discoveredByName.clear()
        update { it.copy(phase = HubClientPhase.Browsing, discoveredServiceNames = emptyList()) }

        val listener =
            object : NsdManager.DiscoveryListener {
                override fun onDiscoveryStarted(regType: String) {}

                override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                    if (!isSilentReconnect) {
                        update { it.copy(lastError = str(R.string.error_discovery_failed, errorCode)) }
                    }
                }

                override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}

                override fun onDiscoveryStopped(serviceType: String) {}

                override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                    if (!serviceTypeMatches(serviceInfo)) return
                    discoveredByName[serviceInfo.serviceName] = serviceInfo
                    scope.launch(Dispatchers.Main) {
                        val names = discoveredByName.keys.sorted()
                        update { it.copy(discoveredServiceNames = names) }
                        tryAutoConnectIfNeeded()
                    }
                }

                override fun onServiceLost(serviceInfo: NsdServiceInfo) {
                    discoveredByName.remove(serviceInfo.serviceName)
                    scope.launch(Dispatchers.Main) {
                        val names = discoveredByName.keys.sorted()
                        update { it.copy(discoveredServiceNames = names) }
                    }
                }
            }
        browser = listener
        nsdManager.discoverServices(HubService.bonjourType, NsdManager.PROTOCOL_DNS_SD, listener)
    }

    fun connectUsingEnteredPin() {
        val pin = _state.value.pinInput.trim()
        if (pin.length != 6 || !pin.all { it.isDigit() }) {
            update { it.copy(lastError = str(R.string.error_pin_format)) }
            return
        }
        isSilentReconnect = false
        wantsAutoConnectAfterBrowse = true
        cachedBonjourNameForRestore = null
        startBrowsing()
    }

    fun userStopScanning() {
        tearDownBrowserOnly()
        wantsAutoConnectAfterBrowse = false
        isSilentReconnect = false
        if (_state.value.phase == HubClientPhase.Browsing || _state.value.phase == HubClientPhase.Connecting) {
            update { it.copy(phase = HubClientPhase.Idle) }
        }
    }

    fun disconnect() {
        cancelHeartbeat()
        tearDownBrowserOnly()
        closeSocket()
        update {
            it.copy(
                phase = HubClientPhase.Idle,
                serverDisconnectAlertMessage = null,
                serverReportsSubscriptionActive = false,
            )
        }
        pendingBonjourName = null
        wantsAutoConnectAfterBrowse = false
        isSilentReconnect = false
        HubPairingStore.clear(appContext)
        HubTlsSockets.clearFingerprints(appContext)
        cachedBonjourNameForRestore = null
    }

    fun returnToPairingAfterServerDisconnect() {
        cancelHeartbeat()
        tearDownBrowserOnly()
        closeSocket()
        update {
            it.copy(
                phase = HubClientPhase.Idle,
                serverDisconnectAlertMessage = null,
                serverReportsSubscriptionActive = false,
            )
        }
        pendingBonjourName = null
        wantsAutoConnectAfterBrowse = false
        isSilentReconnect = false
    }

    fun setPinInput(raw: String) {
        val digits = raw.filter { it.isDigit() }.take(6)
        update { it.copy(pinInput = digits) }
    }

    fun tap(page: Int, slot: Int) {
        if (_state.value.phase != HubClientPhase.Paired) return
        sendEnvelope(
            HubWireEnvelope(
                op = HubWireOps.tap,
                page = page,
                slot = slot,
            ),
        )
    }

    /** 与另一格交换位置；可跨页。乐观本地交换后发 wire。 */
    fun reorder(
        page: Int,
        from: Int,
        toPage: Int? = null,
        to: Int,
    ) {
        if (_state.value.phase != HubClientPhase.Paired) return
        val pageTo = toPage ?: page
        if (from !in 0..8 || to !in 0..8) return
        if (page == pageTo && from == to) return

        applyLocalSwap(pageA = page, from = from, pageB = pageTo, to = to)

        sendEnvelope(
            HubWireEnvelope(
                op = HubWireOps.reorder,
                page = page,
                from = from,
                to = to,
                pageTo = if (pageTo == page) null else pageTo,
            ),
        )
    }

    private fun applyLocalSwap(
        pageA: Int,
        from: Int,
        pageB: Int,
        to: Int,
    ) {
        val pages = _state.value.pages.toMutableList()
        val indexA = pages.indexOfFirst { it.id == pageA }
        val indexB = pages.indexOfFirst { it.id == pageB }
        if (indexA < 0 || indexB < 0) return

        fun remapped(source: HubSlotConfig, id: Int): HubSlotConfig =
            source.copy(id = id)

        if (indexA == indexB) {
            val slots = pages[indexA].slots.orEmpty().toMutableList()
            if (from !in slots.indices || to !in slots.indices) return
            val a = slots[from]
            val b = slots[to]
            slots[from] = remapped(b, from)
            slots[to] = remapped(a, to)
            pages[indexA] = pages[indexA].copy(slots = slots)
        } else {
            val slotsA = pages[indexA].slots.orEmpty().toMutableList()
            val slotsB = pages[indexB].slots.orEmpty().toMutableList()
            if (from !in slotsA.indices || to !in slotsB.indices) return
            val a = slotsA[from]
            val b = slotsB[to]
            slotsA[from] = remapped(b, from)
            slotsB[to] = remapped(a, to)
            pages[indexA] = pages[indexA].copy(slots = slotsA)
            pages[indexB] = pages[indexB].copy(slots = slotsB)
        }
        update {
            it.copy(
                pages = pages,
                layoutApplyEpoch = it.layoutApplyEpoch + 1,
            )
        }
    }

    fun control(page: Int, slot: Int, command: String? = null, value: Double? = null) {
        if (_state.value.phase != HubClientPhase.Paired) return
        sendEnvelope(
            HubWireEnvelope(
                op = HubWireOps.control,
                page = page,
                slot = slot,
                command = command,
                value = value,
            ),
        )
    }

    fun sendRemoteInput(
        command: String,
        dx: Double? = null,
        dy: Double? = null,
        button: String? = null,
        key: String? = null,
        message: String? = null,
    ) {
        if (_state.value.phase != HubClientPhase.Paired) return
        sendEnvelope(
            HubWireEnvelope(
                op = HubWireOps.input,
                message = message,
                command = command,
                dx = dx,
                dy = dy,
                button = button,
                key = key,
            ),
        )
    }

    fun gesture(command: HubGestureCommand) {
        if (_state.value.phase != HubClientPhase.Paired) return
        sendEnvelope(
            HubWireEnvelope(
                op = HubWireOps.gesture,
                command = command.rawValue,
            ),
        )
    }

    fun onDestroy() {
        cancelHeartbeat()
        tearDownBrowserOnly()
        closeSocket()
    }

    private fun tearDownBrowserOnly() {
        val b = browser ?: return
        try {
            nsdManager.stopServiceDiscovery(b)
        } catch (_: Exception) {
        }
        browser = null
    }

    private fun closeSocket() {
        readJob?.cancel()
        readJob = null
        try {
            reader?.close()
        } catch (_: Exception) {
        }
        try {
            writer?.close()
        } catch (_: Exception) {
        }
        try {
            socket?.close()
        } catch (_: Exception) {
        }
        reader = null
        writer = null
        socket = null
    }

    private fun serviceTypeMatches(info: NsdServiceInfo): Boolean {
        val t = info.serviceType.trimEnd('.').lowercase()
        return t == "_treelethub._tcp"
    }

    private fun tryAutoConnectIfNeeded() {
        if (!wantsAutoConnectAfterBrowse || _state.value.phase != HubClientPhase.Browsing) return
        val pin = _state.value.pinInput.trim()
        if (pin.length != 6 || !pin.all { it.isDigit() }) return
        if (discoveredByName.isEmpty()) return

        val sorted = discoveredByName.keys.sorted()
        val cached = cachedBonjourNameForRestore
        val pickName: String =
            when {
                cached != null && sorted.contains(cached) -> cached
                cached != null -> return
                else -> sorted.first()
            }

        val info = discoveredByName[pickName] ?: return
        wantsAutoConnectAfterBrowse = false
        resolveAndConnect(info, pin)
    }

    private fun resolveAndConnect(serviceInfo: NsdServiceInfo, pin: String) {
        tearDownBrowserOnly()
        update { it.copy(phase = HubClientPhase.Connecting, lastError = null) }
        pendingBonjourName = serviceInfo.serviceName

        val listener =
            object : NsdManager.ResolveListener {
                override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {
                    scope.launch(Dispatchers.Main) {
                        if (!isSilentReconnect) {
                            update { it.copy(lastError = str(R.string.error_resolve_mac_failed, errorCode), phase = HubClientPhase.Idle) }
                        } else {
                            update { it.copy(phase = HubClientPhase.Idle) }
                        }
                        endSilentIfNeeded()
                    }
                }

                override fun onServiceResolved(resolved: NsdServiceInfo) {
                    scope.launch(Dispatchers.IO) {
                        openTcpAndPair(resolved, pin)
                    }
                }
            }
        resolveListener = listener
        try {
            nsdManager.resolveService(serviceInfo, listener)
        } catch (e: Exception) {
            scope.launch(Dispatchers.Main) {
                if (!isSilentReconnect) {
                    update { it.copy(lastError = e.message ?: str(R.string.error_resolve_failed), phase = HubClientPhase.Idle) }
                } else {
                    update { it.copy(phase = HubClientPhase.Idle) }
                }
                endSilentIfNeeded()
            }
        }
    }

    private suspend fun openTcpAndPair(resolved: NsdServiceInfo, pin: String) {
        val host = resolved.host
        val port = resolved.port
        if (host == null || port <= 0) {
            withContext(Dispatchers.Main) {
                if (!isSilentReconnect) {
                    update { it.copy(lastError = str(R.string.error_invalid_port), phase = HubClientPhase.Idle) }
                } else {
                    update { it.copy(phase = HubClientPhase.Idle) }
                }
                endSilentIfNeeded()
            }
            return
        }

        try {
            val serviceName = pendingBonjourName ?: resolved.serviceName ?: "TreeletHub"
            val (s, certHex) = HubTlsSockets.connect(
                context = appContext,
                host = host.hostAddress ?: host.hostName,
                port = port,
                serviceName = serviceName,
                timeoutMs = 12_000,
            )
            val r = BufferedReader(InputStreamReader(s.getInputStream(), Charsets.UTF_8))
            val w = BufferedWriter(OutputStreamWriter(s.getOutputStream(), Charsets.UTF_8))
            socket = s
            reader = r
            writer = w
            pendingHelloNonce = null
            pendingCertSHA256 = certHex
            pendingPairPin = pin
            startReadLoop()
        } catch (e: Exception) {
            val tlsChanged = generateSequence(e as Throwable?) { it.cause }
                .any { it is java.security.cert.CertificateException && (it.message?.contains("fingerprint") == true) }
            withContext(Dispatchers.Main) {
                if (tlsChanged) {
                    HubTlsSockets.clearFingerprints(appContext)
                    HubPairingStore.clear(appContext)
                    update {
                        it.copy(
                            lastError = str(R.string.error_tls_identity_changed),
                            phase = HubClientPhase.Idle,
                        )
                    }
                } else if (!isSilentReconnect) {
                    update { it.copy(lastError = e.message ?: str(R.string.error_connect_failed), phase = HubClientPhase.Idle) }
                } else {
                    update { it.copy(phase = HubClientPhase.Idle) }
                }
                endSilentIfNeeded()
            }
            closeSocket()
        }
    }

    private fun sendPair(pin: String) {
        val prefs = appContext.getSharedPreferences("treelethub.prefs", Context.MODE_PRIVATE)
        val customName = prefs.getString(customDeviceNameKey, null)?.trim().orEmpty()
        val deviceName =
            if (customName.isNotEmpty()) {
                customName.take(40)
            } else {
                Build.MODEL ?: "Android"
            }
        val deviceId =
            Settings.Secure.getString(appContext.contentResolver, Settings.Secure.ANDROID_ID)
                ?: "${Build.MANUFACTURER}-${Build.MODEL}"
        val serverNonce = pendingHelloNonce ?: return
        val cert = pendingCertSHA256 ?: return
        val clientNonce = HubSecurePairing.makeNonce()
        sendEnvelope(
            HubWireEnvelope(
                op = HubWireOps.pair,
                deviceName = deviceName,
                deviceId = deviceId,
                proto = HubSecurePairing.protocolVersion,
                clientNonce = clientNonce,
                proof = HubSecurePairing.proof(pin, serverNonce, clientNonce, cert),
                certSHA256 = cert,
            ),
        )
    }

    private fun sendEnvelope(env: HubWireEnvelope) {
        val w = writer ?: return
        scope.launch(Dispatchers.IO) {
            writeMutex.withLock {
                try {
                    w.write(HubWireCodec.encodeLine(env))
                    w.flush()
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun startReadLoop() {
        readJob?.cancel()
        val r = reader ?: return
        readJob =
            scope.launch(Dispatchers.IO) {
                while (isActive) {
                    val line =
                        try {
                            r.readLine()
                        } catch (_: Exception) {
                            null
                        }
                    if (line == null) {
                        withContext(Dispatchers.Main) {
                            if (_state.value.phase == HubClientPhase.Paired) {
                                scheduleSilentReconnectAfterReceiveLoss()
                            } else {
                                update { it.copy(phase = HubClientPhase.Idle) }
                                endSilentIfNeeded()
                            }
                        }
                        break
                    }
                    if (line.isBlank()) continue
                    withContext(Dispatchers.Main) {
                        handleLine(line)
                    }
                }
            }
    }

    private fun scheduleSilentReconnectAfterReceiveLoss() {
        val now = System.currentTimeMillis()
        if (now - lastSilentReceiveReconnectAt.get() < 1200) return
        lastSilentReceiveReconnectAt.set(now)

        cancelHeartbeat()
        update { it.copy(lastError = null) }
        tearDownBrowserOnly()
        closeSocket()
        pendingBonjourName = null
        update { it.copy(phase = HubClientPhase.Idle) }
        isSilentReconnect = true
        wantsAutoConnectAfterBrowse = true
        cachedBonjourNameForRestore = HubPairingStore.load(appContext)?.bonjourServiceName
        startBrowsing()
    }

    private fun cancelHeartbeat() {
        heartbeatJob?.cancel()
        heartbeatJob = null
    }

    private fun startLayoutPullHeartbeat() {
        cancelHeartbeat()
        heartbeatJob =
            scope.launch {
                while (isActive) {
                    delay(8_000)
                    if (_state.value.phase != HubClientPhase.Paired) break
                    sendRequestLayoutToMac()
                }
            }
    }

    private fun sendRequestLayoutToMac() {
        if (_state.value.phase != HubClientPhase.Paired) return
        sendEnvelope(HubWireEnvelope(op = HubWireOps.requestLayout))
    }

    private fun handleLine(line: String) {
        val env =
            try {
                HubWireCodec.decodeLine(line)
            } catch (_: Exception) {
                if (!isSilentReconnect) {
                    update { it.copy(lastError = str(R.string.error_parse_message)) }
                }
                return
            }
        when (env.op) {
            HubWireOps.hello -> {
                val nonce = env.nonce
                val cert = env.certSHA256 ?: pendingCertSHA256
                if (env.proto != HubSecurePairing.protocolVersion || nonce.isNullOrBlank() || cert.isNullOrBlank()) {
                    if (!isSilentReconnect) {
                        update { it.copy(lastError = str(R.string.error_parse_message), phase = HubClientPhase.Idle) }
                    } else {
                        update { it.copy(phase = HubClientPhase.Idle) }
                    }
                    closeSocket()
                    return
                }
                val handshake = pendingCertSHA256
                if (!handshake.isNullOrBlank() && handshake != cert.lowercase()) {
                    HubTlsSockets.clearFingerprints(appContext)
                    HubPairingStore.clear(appContext)
                    if (!isSilentReconnect) {
                        update { it.copy(lastError = str(R.string.error_tls_identity_changed), phase = HubClientPhase.Idle) }
                    } else {
                        update { it.copy(phase = HubClientPhase.Idle) }
                    }
                    closeSocket()
                    return
                }
                pendingHelloNonce = nonce
                pendingCertSHA256 = cert.lowercase()
                pendingPairPin?.let { sendPair(it) }
            }
            HubWireOps.pairResult -> {
                if (env.ok == true) {
                    update { it.copy(phase = HubClientPhase.Paired) }
                    savePairingToDisk()
                    pendingBonjourName = null
                    endSilentIfNeeded()
                    startLayoutPullHeartbeat()
                } else {
                    if (!isSilentReconnect) {
                        update { it.copy(lastError = str(R.string.error_wrong_pin)) }
                    }
                    update { it.copy(phase = HubClientPhase.Idle) }
                    closeSocket()
                    cancelHeartbeat()
                    endSilentIfNeeded()
                }
            }
            HubWireOps.layout -> {
                val sub = env.subscriptionActive ?: false
                val remoteInput = env.remoteInputAvailable ?: false
                val pages =
                    when {
                        !env.pages.isNullOrEmpty() -> env.pages.normalizedPages()
                        env.slots != null && env.slots.size == 9 ->
                            listOf(
                                HubPageConfig(id = 0, title = "Apps", slots = env.slots).normalized(),
                            )
                        else -> _state.value.pages
                    }
                update {
                    it.copy(
                        serverReportsSubscriptionActive = sub,
                        remoteInputAvailable = remoteInput,
                        pages = pages,
                        layoutApplyEpoch = it.layoutApplyEpoch + 1,
                    )
                }
            }
            HubWireOps.error -> {
                val m = env.message.orEmpty()
                if (_state.value.phase == HubClientPhase.Paired &&
                    (m == "未知操作" || m.startsWith("unsupportedOp:"))
                ) {
                    return
                }
                if (!isSilentReconnect) {
                    update { it.copy(lastError = env.message ?: str(R.string.error_unknown)) }
                }
            }
            HubWireOps.disconnect -> {
                update {
                    it.copy(
                        serverDisconnectAlertMessage = env.message,
                    )
                }
                cancelHeartbeat()
                tearDownBrowserOnly()
                closeSocket()
                update {
                    it.copy(
                        phase = HubClientPhase.Idle,
                        serverReportsSubscriptionActive = false,
                        remoteInputAvailable = false,
                    )
                }
                pendingBonjourName = null
                wantsAutoConnectAfterBrowse = false
                isSilentReconnect = false
            }
        }
    }

    private fun savePairingToDisk() {
        val pin = _state.value.pinInput.trim()
        if (pin.length != 6) return
        val cache = HubPairingCache(pin = pin, bonjourServiceName = pendingBonjourName)
        HubPairingStore.save(appContext, cache)
    }

    private fun endSilentIfNeeded() {
        if (isSilentReconnect) {
            isSilentReconnect = false
        }
    }
}
