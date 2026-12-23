package com.winlator.core

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Command lines as seen on the phone on 2026-12-24 with a game running over the desktop. */
class ProcessHelperWineProcessTest {
    private val game = "PATH=/bin\u0000WINEPREFIX=/data/user/0/org.lodos.app/files/gn/imagefs/home/xuser/.wine\u0000HOME=/"
    private val desktop = "HOME=/home/lodos\u0000WAYLAND_DISPLAY=wayland-0\u0000"

    private fun wine(cmdline: String, environ: String) = ProcessHelper.isWineProcess(cmdline.replace(' ', '\u0000'), environ)

    @Test fun gameAndItsHelpersAreWine() {
        assertTrue(wine("/system/bin/linker64 start.exe /exec explorer", game))
        assertTrue(wine("/system/bin/linker64 /data/user/0/org.lodos.app/files/gn/wine/bin/wineserver", game))
        assertTrue(wine("/system/bin/linker64 C:\\Games\\AI.exe", "WINEPREFIX=/data/user/0/x/.wine"))
    }

    @Test fun desktopIsNotWineWhateverItsNameHolds() {
        assertFalse(wine("/usr/libexec/phosh --unlocked", desktop))
        assertFalse(wine("bash -c exec 3<>/run/lodos/cmd", desktop))
        assertFalse(wine("nano notes-about-wine.exe.txt", desktop))
    }

    @Test fun libexecIsNeverTouched() = assertFalse(wine("/usr/libexec/phosh --unlocked", game))

    @Test fun wineInsideTheLinuxDesktopIsNotOurs() =
        assertFalse(wine("/usr/lib/wine/wine64 setup.exe", "WINEPREFIX=/home/lodos/.wine"))

    @Test fun onlyAWholeVariableNameCounts() =
        assertFalse(wine("something", "OLD_WINEPREFIX=/data/user/0/x/.wine"))

    @Test fun goneProcessIsNotWine() = assertFalse(wine("", ""))
}
