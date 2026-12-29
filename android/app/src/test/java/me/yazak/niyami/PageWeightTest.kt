package me.yazak.niyami

import org.junit.Assert.*
import org.junit.Test

class PageWeightTest {
    @Test
    fun picturesAndTrackersAreLeftOut() =
        listOf(
                "https://maldivian.aero/assets/images/splash/Web-banners_0000_UPGRADE.png",
                "https://maldivian.aero/themes/maldivian/assets/webfonts/fa-solid-900.woff2?v=2",
                "https://www.googletagmanager.com/gtag/js?id=X",
                "https://stats.g.doubleclick.net/g/collect",
                "https://fonts.googleapis.com/css?family=Roboto",
                "https://www.google.mv/ads/ga-audiences",
                "https://www.google.com/pagead/1p-user-list/1/",
            )
            .forEach { assertTrue(it, isDeadWeight(it)) }

    @Test
    fun theSiteItsCheckAndTheBankAreNot() =
        listOf(
                "https://maldivian.aero/",
                "https://maldivian.aero/scriptload/",
                "https://maldivian.aero/themes/maldivian/assets/js/home.js",
                "https://maldivian.aero/themes/maldivian/assets/css/main.css",
                "https://maldivian.aero/override.action",
                "https://challenges.cloudflare.com/turnstile/v0/g/1/api.js",
                "https://challenges.cloudflare.com/cdn-cgi/challenge-platform/x.png",
                "https://cdnjs.cloudflare.com/ajax/libs/jquery/3.3.1/jquery.min.js",
                "https://www.google.com/recaptcha/api.js",
                "https://book.maldivian.aero/plnext/logo.png",
                "https://pay.example.com/logo.png",
            )
            .forEach { assertFalse(it, isDeadWeight(it)) }

    @Test
    fun onlyTheInterfaceOfTheResultsIsLeftOut() {
        assertTrue(isBookingInterface("https://book.maldivian.aero/plnext/default/git_1/static/plnextv2/modules/FDCT.js"))
        assertFalse(isBookingInterface("https://book.maldivian.aero/plnext/MaldivianAero/Override.action"))
        assertFalse(isBookingInterface("https://book.maldivian.aero/some-guard-script/abc"))
        assertFalse(isBookingInterface("https://maldivian.aero/plnext/static/x.js"))
    }
}
