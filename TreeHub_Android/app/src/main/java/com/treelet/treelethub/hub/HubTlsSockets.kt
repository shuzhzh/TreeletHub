package com.treelet.treelethub.hub

import android.content.Context
import java.net.InetSocketAddress
import java.security.KeyStore
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocket
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509TrustManager

object HubTlsSockets {
    private const val PREFS = "treelethub.tls"

    fun connect(
        context: Context,
        host: String,
        port: Int,
        serviceName: String,
        timeoutMs: Int,
    ): Pair<SSLSocket, String> {
        val trust = TofuTrustManager(context, serviceName)
        val ssl = SSLContext.getInstance("TLS")
        ssl.init(null, arrayOf(trust), null)
        val raw = ssl.socketFactory.createSocket() as SSLSocket
        raw.tcpNoDelay = true
        raw.connect(InetSocketAddress(host, port), timeoutMs)
        raw.startHandshake()
        val cert = raw.session.peerCertificates.first() as X509Certificate
        return raw to HubSecurePairing.sha256Hex(cert.encoded)
    }

    private class TofuTrustManager(
        context: Context,
        private val serviceName: String,
    ) : X509TrustManager {
        private val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        private val system: X509TrustManager = run {
            val factory = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm())
            factory.init(null as KeyStore?)
            factory.trustManagers.filterIsInstance<X509TrustManager>().first()
        }

        override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {
            system.checkClientTrusted(chain, authType)
        }

        override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {
            if (chain.isEmpty()) throw CertificateException("empty chain")
            val hex = HubSecurePairing.sha256Hex(chain[0].encoded)
            val key = "fp.$serviceName"
            val pinned = prefs.getString(key, null)
            if (pinned == null) {
                prefs.edit().putString(key, hex).apply()
                return
            }
            if (pinned != hex) {
                throw CertificateException("Mac TLS fingerprint changed")
            }
        }

        override fun getAcceptedIssuers(): Array<X509Certificate> = system.acceptedIssuers
    }

    fun clearFingerprints(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().apply()
    }
}
