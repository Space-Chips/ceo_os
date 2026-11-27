package com.wakeapp.ceoos

import android.content.Context
import java.util.Locale

/**
 * The adult domains the porn blocker covers. The list ships inside the app and is
 * read once, so the blocker works offline and never fetches anything at runtime.
 */
object AdultDomainList {
    private const val assetName = "adult_domains.txt"

    // Terms that do not occur in ordinary domain names. Common words are left out on
    // purpose: matching them would block legitimate sites.
    private val terms = listOf("porn", "xvideos", "xnxx", "xhamster")

    @Volatile
    private var domains: Set<String>? = null

    fun load(context: Context) {
        if (domains != null) return
        domains = try {
            context.assets.open(assetName).bufferedReader().useLines { lines ->
                lines
                    .map { it.trim().lowercase(Locale.ROOT) }
                    .filter { it.isNotEmpty() && !it.startsWith("#") }
                    .toHashSet()
            }
        } catch (_: Exception) {
            emptySet()
        }
    }

    /**
     * True for a listed domain, any subdomain of one, a host with one of the [terms],
     * or a host with an `xxx` label (the adult top-level domain, or a whole label).
     */
    fun matches(host: String): Boolean {
        val listed = domains ?: return false
        if (terms.any { host.contains(it) }) return true
        if (host.split('.').contains("xxx")) return true
        var start = 0
        while (start < host.length) {
            if (host.substring(start) in listed) return true
            val dot = host.indexOf('.', start)
            if (dot < 0) break
            start = dot + 1
        }
        return false
    }
}
