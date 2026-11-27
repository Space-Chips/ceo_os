package com.wakeapp.ceoos

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class BrowserBlockCoordinatorTest {

    // --- normalizeDomainToken ---

    @Test
    fun `normalizeDomainToken strips scheme`() {
        assertEquals("example.com", BrowserBlockCoordinator.normalizeDomainToken("https://example.com"))
        assertEquals("example.com", BrowserBlockCoordinator.normalizeDomainToken("http://example.com"))
    }

    @Test
    fun `normalizeDomainToken strips www and mobile prefixes`() {
        assertEquals("example.com", BrowserBlockCoordinator.normalizeDomainToken("www.example.com"))
        assertEquals("example.com", BrowserBlockCoordinator.normalizeDomainToken("www2.example.com"))
        assertEquals("example.com", BrowserBlockCoordinator.normalizeDomainToken("m.example.com"))
    }

    @Test
    fun `normalizeDomainToken strips path query fragment and port`() {
        assertEquals("example.com", BrowserBlockCoordinator.normalizeDomainToken("example.com/some/path"))
        assertEquals("example.com", BrowserBlockCoordinator.normalizeDomainToken("example.com?query=1"))
        assertEquals("example.com", BrowserBlockCoordinator.normalizeDomainToken("example.com#section"))
        assertEquals("example.com", BrowserBlockCoordinator.normalizeDomainToken("example.com:8080"))
    }

    @Test
    fun `normalizeDomainToken combines scheme, www, path and port`() {
        assertEquals(
            "example.com",
            BrowserBlockCoordinator.normalizeDomainToken("https://www.example.com:443/login?x=1#top"),
        )
    }

    @Test
    fun `normalizeDomainToken lowercases and trims trailing dot`() {
        assertEquals("example.com", BrowserBlockCoordinator.normalizeDomainToken("EXAMPLE.COM."))
    }

    @Test
    fun `normalizeDomainToken strips userinfo before at sign`() {
        assertEquals("example.com", BrowserBlockCoordinator.normalizeDomainToken("user:pass@example.com"))
    }

    @Test
    fun `normalizeDomainToken rejects blank input`() {
        assertNull(BrowserBlockCoordinator.normalizeDomainToken(null))
        assertNull(BrowserBlockCoordinator.normalizeDomainToken(""))
        assertNull(BrowserBlockCoordinator.normalizeDomainToken("   "))
    }

    @Test
    fun `normalizeDomainToken rejects the adult-content sentinel`() {
        assertNull(BrowserBlockCoordinator.normalizeDomainToken("__adult_content__"))
    }

    @Test
    fun `normalizeDomainToken rejects values without a dot`() {
        assertNull(BrowserBlockCoordinator.normalizeDomainToken("localhost"))
        assertNull(BrowserBlockCoordinator.normalizeDomainToken("chrome"))
    }

    @Test
    fun `normalizeDomainToken rejects values containing spaces`() {
        assertNull(BrowserBlockCoordinator.normalizeDomainToken("search results page.com"))
    }

    @Test
    fun `normalizeDomainToken rejects a value that becomes empty after stripping`() {
        assertNull(BrowserBlockCoordinator.normalizeDomainToken("https://www."))
    }

    // --- matchDomain ---

    @Test
    fun `matchDomain matches exact domain`() {
        val coordinator = BrowserBlockCoordinator()
        val match = coordinator.matchDomain("example.com", setOf("example.com"))
        assertEquals("example.com", match)
    }

    @Test
    fun `matchDomain matches a subdomain against the configured root domain`() {
        val coordinator = BrowserBlockCoordinator()
        val match = coordinator.matchDomain("mail.google.com", setOf("google.com"))
        assertEquals("google.com", match)
    }

    @Test
    fun `matchDomain does not match a domain that merely shares a suffix string`() {
        val coordinator = BrowserBlockCoordinator()
        // "notexample.com" must NOT match a configured "example.com" (it doesn't end with ".example.com").
        val match = coordinator.matchDomain("notexample.com", setOf("example.com"))
        assertNull(match)
    }

    @Test
    fun `matchDomain returns null when nothing configured matches`() {
        val coordinator = BrowserBlockCoordinator()
        val match = coordinator.matchDomain("example.com", setOf("other.com", "another.org"))
        assertNull(match)
    }

    @Test
    fun `matchDomain normalizes both sides before comparing`() {
        val coordinator = BrowserBlockCoordinator()
        val match = coordinator.matchDomain("https://www.example.com/path", setOf("EXAMPLE.COM"))
        assertEquals("EXAMPLE.COM", match)
    }

    @Test
    fun `matchDomain skips configured entries that fail to normalize`() {
        val coordinator = BrowserBlockCoordinator()
        val match = coordinator.matchDomain("example.com", setOf("localhost", "example.com"))
        assertEquals("example.com", match)
    }
}
