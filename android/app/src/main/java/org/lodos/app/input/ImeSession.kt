// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.input

/**
 * Pure (no android.* deps) app-side end of the guest IME bridge (docs/design/ime-bridge.md).
 * [out] receives one encoded protocol line per call (without newline); [onShow]/[onHide] are guest requests.
 */
class ImeSession(
    private val out: (String) -> Unit,
    private val onShow: (String) -> Unit,
    private val onHide: () -> Unit,
) {
    private var helloReplied = false
    private var surroundingText: String? = null
    private var surroundingCursor: Int? = null
    private var _rejected = 0

    /** Count of guest lines that were malformed or not valid guest->app commands. */
    val rejected: Int get() = _rejected

    fun send(msg: ImeMsg) = out(ImeProtocol.encode(msg))

    fun onLine(line: String) {
        val msg = try {
            ImeProtocol.decode(line)
        } catch (e: Exception) {
            _rejected++; return
        }
        when (msg) {
            ImeMsg.Hello -> if (!helloReplied) {
                helloReplied = true
                out(ImeProtocol.encode(ImeMsg.Hello))
            }
            is ImeMsg.Show -> onShow(msg.purpose)
            ImeMsg.Hide -> onHide()
            is ImeMsg.Surrounding -> {
                if (msg.cursor < 0 || msg.anchor < 0) { _rejected++; return }
                surroundingText = msg.text
                surroundingCursor = msg.cursor
            }
            else -> _rejected++
        }
    }

    /**
     * Android reports deleteSurroundingText counts in UTF-16 units; the protocol uses code points.
     * With surrounding text known, converts the UTF-16 span around the cursor to code point counts
     * (a surrogate pair split at the span edge is taken whole). Without it, counts pass through as-is.
     */
    fun deleteUtf16(before: Int, after: Int) {
        val b = before.coerceAtLeast(0)
        val a = after.coerceAtLeast(0)
        val text = surroundingText
        val cur = surroundingCursor
        if (text == null || cur == null || cur > text.codePointCount(0, text.length)) {
            send(ImeMsg.Delete(b, a)); return
        }
        val cursor = text.offsetByCodePoints(0, cur)
        var start = (cursor - b).coerceAtLeast(0)
        var end = (cursor + a).coerceAtMost(text.length)
        if (start in 1 until text.length && text[start].isLowSurrogate() && text[start - 1].isHighSurrogate()) start--
        if (end in 1 until text.length && text[end - 1].isHighSurrogate() && text[end].isLowSurrogate()) end++
        send(ImeMsg.Delete(text.codePointCount(start, cursor), text.codePointCount(cursor, end)))
    }
}
