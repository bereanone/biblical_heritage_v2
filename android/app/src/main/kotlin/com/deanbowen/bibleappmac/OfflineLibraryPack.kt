package com.deanbowen.bibleappmac

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.InputStream
import java.security.MessageDigest
import java.util.concurrent.Executor
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipInputStream

/** Streams only the objects requested by the signed app into private storage. */
internal class OfflineLibraryPack(
    private val activity: Activity, messenger: BinaryMessenger, private val executor: Executor
) {
    private val channel = MethodChannel(messenger, "studybible/offline_library")
    private val fileName = Regex("[a-f0-9]{64}(\\.m4a)?")
    private val store = File(activity.filesDir, "PublisherContent-v1")
    private var request: MethodChannel.Result? = null
    private var needed: Map<String, Long> = emptyMap()
    private val requestCode = 4821

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "importPack") {
                result.notImplemented()
            } else if (request != null) {
                result.error("busy", "A library import is already in progress.", null)
            } else {
                try {
                    val objects = call.argument<Map<String, Number>>("objects").orEmpty()
                    require(objects.isNotEmpty() && objects.all { fileName.matches(it.key) && it.value.toLong() > 0 })
                    needed = objects.mapValues { it.value.toLong() }
                    request = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        if (Build.VERSION.SDK_INT >= 26) putExtra(DocumentsContract.EXTRA_INITIAL_URI,
                            Uri.parse("content://com.android.externalstorage.documents/document/primary%3ADownload"))
                    }
                    activity.startActivityForResult(intent, requestCode)
                } catch (e: Exception) {
                    finish { it.error("open_library", e.localizedMessage, null) }
                }
            }
        }
    }

    fun accept(code: Int, resultCode: Int, data: Intent?): Boolean {
        if (code != requestCode) return false
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            finish { it.success(false) }
            return true
        }
        val objects = needed
        executor.execute {
            try {
                install(uri, objects)
                activity.runOnUiThread { finish { it.success(true) } }
            } catch (e: Exception) {
                activity.runOnUiThread { finish { it.error("import_library",
                    e.localizedMessage ?: "Could not read the selected library ZIP.", null) } }
            }
        }
        return true
    }

    private fun install(uri: Uri, objects: Map<String, Long>) {
        check(store.isDirectory || store.mkdirs()) { "Private library storage is unavailable." }
        val remaining = objects.keys.groupBy { it.substringBefore('.') }.toMutableMap()
        val buffer = ByteArray(256 * 1024)
        var done = 0
        fun extract(entry: ZipEntry, stream: InputStream, names: List<String>) {
            check(entry.method == ZipEntry.STORED) { "Choose the Biblical Heritage offline library ZIP." }
            val name = names.first()
            val size = objects.getValue(name)
            require(entry.size == -1L || entry.size == size) { "The ZIP contains a different library edition." }
            val temp = File.createTempFile(".import-", ".part", store)
            try {
                val md = MessageDigest.getInstance("SHA-256")
                var total = 0L
                temp.outputStream().use { out ->
                    while (true) {
                        val n = stream.read(buffer)
                        if (n < 0) break
                        total += n
                        check(total <= size) { "Library file exceeds its signed size." }
                        md.update(buffer, 0, n)
                        out.write(buffer, 0, n)
                    }
                }
                check(total == size && md.digest().joinToString("") { "%02x".format(it) } == name.substringBefore('.')) {
                    "The library ZIP failed its integrity check. Choose a complete copy."
                }
                val first = File(store, name)
                android.system.Os.rename(temp.path, first.path)
                for (other in names.drop(1)) {
                    check(objects.getValue(other) == size)
                    val target = File(store, other)
                    val duplicate = File.createTempFile(".import-", ".part", store)
                    try {
                        first.copyTo(duplicate, overwrite = true)
                        android.system.Os.rename(duplicate.path, target.path)
                    } finally { duplicate.delete() }
                }
            } finally { temp.delete() }
            done += names.size
            if (done == 1 || done % 10 == 0 || done == objects.size) {
                val progress = listOf(done, objects.size)
                activity.runOnUiThread { if (request != null) channel.invokeMethod("progress", progress) }
            }
        }
        activity.contentResolver.openFileDescriptor(uri, "r")?.use { descriptor ->
            // A local Downloads document supports ZIP64 random access. Streaming-only providers fall back below.
            val zip = try { ZipFile("/proc/self/fd/${descriptor.fd}") } catch (_: java.io.IOException) { null }
            if (zip != null) {
                zip.use {
                    val entries = remaining.mapValues { (sha, _) ->
                        it.getEntry("objects/$sha") ?: error("The selected ZIP does not contain this edition of the offline library.")
                    }
                    for ((sha, names) in remaining) {
                        val entry = entries.getValue(sha)
                        it.getInputStream(entry).use { stream -> extract(entry, stream, names) }
                    }
                }
                return
            }
        }
        val source = activity.contentResolver.openInputStream(uri) ?: error("The selected library ZIP is unavailable.")
        ZipInputStream(source.buffered(256 * 1024)).use { zip ->
            while (remaining.isNotEmpty()) {
                val entry = zip.nextEntry ?: break
                val key = entry.name.removePrefix("objects/")
                val names = if (entry.name == "objects/$key") remaining.remove(key) else null
                if (names != null) extract(entry, zip, names)
                zip.closeEntry()
            }
        }
        check(remaining.isEmpty()) { "The selected ZIP does not contain this edition of the offline library." }
    }

    private fun finish(action: (MethodChannel.Result) -> Unit) {
        val result = request
        request = null
        needed = emptyMap()
        if (result != null) action(result)
    }

    fun close() {
        channel.setMethodCallHandler(null)
        finish { it.success(false) }
    }
}
