package com.repcoach.rep_coach

import java.io.ByteArrayOutputStream
import org.junit.Assert.assertTrue
import org.junit.Test

/** Builds tombstones with the field numbers of debuggerd's tombstone.proto. */
class TombstoneTest {
    private class Msg {
        val out = ByteArrayOutputStream()
        private fun varint(v: Long) {
            var x = v
            while (true) {
                if (x and 0x7fL.inv() == 0L) { out.write(x.toInt()); return }
                out.write(((x and 0x7f) or 0x80).toInt())
                x = x ushr 7
            }
        }
        fun int(field: Int, v: Long) = apply { varint((field shl 3).toLong()); varint(v) }
        fun bytes(field: Int, b: ByteArray) = apply {
            varint(((field shl 3) or 2).toLong()); varint(b.size.toLong()); out.write(b)
        }
        fun str(field: Int, s: String) = bytes(field, s.toByteArray())
        fun msg(field: Int, m: Msg) = bytes(field, m.out.toByteArray())
    }

    @Test
    fun summarizesSignalBacktraceAndLogs() {
        val frame = Msg().int(1, 0x1234).str(4, "impeller::RenderPass::Encode")
            .int(5, 16).str(6, "/data/app/lib/arm64/libflutter.so")
        val thread = Msg().int(1, 4321).str(2, "1.raster").msg(4, frame)
        val other = Msg().int(1, 1).str(2, "main")
        val log = Msg().int(4, 6).str(5, "flutter").str(6, "Vulkan device lost")
        val tombstone = Msg()
            .int(5, 4000).int(6, 4321)
            .msg(10, Msg().int(1, 11).str(2, "SIGSEGV").int(3, 1).str(4, "SEGV_MAPERR").int(9, 0x10))
            .str(14, "boom")
            .msg(15, Msg().str(1, "null pointer dereference"))
            .msg(16, Msg().int(1, 1).msg(2, other))
            .msg(16, Msg().int(1, 4321).msg(2, thread))
            .msg(18, Msg().str(1, "main").msg(2, log))
        val text = Tombstone.summarize(tombstone.out.toByteArray())
        println(text)
        assertTrue(text, text.contains("Native crash: SIGSEGV SEGV_MAPERR fault addr 0x10"))
        assertTrue(text, text.contains("Abort message: boom"))
        assertTrue(text, text.contains("Cause: null pointer dereference"))
        assertTrue(text, text.contains("Thread \"1.raster\" backtrace:"))
        assertTrue(text, text.contains("libflutter.so (impeller::RenderPass::Encode+16)"))
        assertTrue(text, text.contains("E/flutter: Vulkan device lost"))
    }

    @Test
    fun fallsBackToReadableStringsForUnknownData() {
        val junk = byteArrayOf(0xff.toByte(), 0xff.toByte(), 0x07) + "libsomething.so crashed".toByteArray()
        val text = Tombstone.summarize(junk)
        assertTrue(text, text.startsWith("Native crash (raw):"))
        assertTrue(text, text.contains("libsomething.so crashed"))
    }
}
