package com.byhadong.tday

import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.net.Uri
import android.provider.OpenableColumns
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val storageHelper = TdayVaultDbHelper(applicationContext)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            STORAGE_CHANNEL_NAME
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "readJson" -> {
                    val key = call.argument<String>("key") ?: ""
                    result.success(storageHelper.readJson(key))
                }

                "writeJson" -> {
                    val key = call.argument<String>("key") ?: ""
                    val value = call.argument<String>("value") ?: ""
                    storageHelper.writeJson(key, value)
                    result.success(null)
                }

                "deleteKey" -> {
                    val key = call.argument<String>("key") ?: ""
                    storageHelper.deleteKey(key)
                    result.success(null)
                }

                "clearAll" -> {
                    storageHelper.clearAll()
                    result.success(null)
                }

                "getBackupDirectory" -> {
                    val dir = java.io.File(filesDir, "backups")
                    if (!dir.exists()) dir.mkdirs()
                    result.success(dir.absolutePath)
                }

                "getOrCreateDeviceKey" -> {
                    var secret = storageHelper.readJson(DEVICE_SECRET_KEY)
                    if (secret.isNullOrEmpty()) {
                        val bytes = ByteArray(32)
                        SecureRandom().nextBytes(bytes)
                        secret = Base64.encodeToString(bytes, Base64.NO_WRAP)
                        storageHelper.writeJson(DEVICE_SECRET_KEY, secret)
                    }
                    result.success(secret)
                }

                "pickFile" -> {
                    if (pendingPickResult != null) {
                        result.error("PICK_IN_PROGRESS", "File picker already active", null)
                        return@setMethodCallHandler
                    }
                    pendingPickResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }
                    startActivityForResult(intent, REQUEST_PICK_FILE)
                }

                "saveFile" -> {
                    if (pendingSaveResult != null) {
                        result.error("SAVE_IN_PROGRESS", "File saver already active", null)
                        return@setMethodCallHandler
                    }
                    val suggestedName = call.argument<String>("suggestedName") ?: "tday_backup.tdayenc"
                    val bytes = call.argument<ByteArray>("bytes")
                    val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                    if (bytes == null) {
                        result.error("INVALID_ARGS", "Missing bytes argument", null)
                        return@setMethodCallHandler
                    }
                    pendingSaveResult = result
                    pendingSaveBytes = bytes
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = mimeType
                        putExtra(Intent.EXTRA_TITLE, suggestedName)
                    }
                    startActivityForResult(intent, REQUEST_SAVE_FILE)
                }

                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_NAME
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isNotificationListenerEnabled" -> {
                    val enabled = Settings.Secure.getString(
                        contentResolver,
                        "enabled_notification_listeners"
                    )?.contains(packageName) == true
                    result.success(enabled)
                }

                "openNotificationListenerSettings" -> {
                    val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    result.success(true)
                }

                "openAppDetailsSettings" -> {
                    val intent = Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null)
                    ).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    result.success(true)
                }

                "drainQueuedNotifications" -> {
                    result.success(TdayNotificationListenerService.drainQueuedNotifications(this))
                }

                "clearQueuedNotifications" -> {
                    TdayNotificationListenerService.clearQueuedNotifications(this)
                    result.success(true)
                }

                "drainGeofenceVisits" -> {
                    result.success(TdayNotificationListenerService.drainGeofenceVisits(this))
                }

                "recordGeofenceVisit" -> {
                    val label = call.argument<String>("label") ?: ""
                    val latitude = call.argument<Double>("latitude") ?: 0.0
                    val longitude = call.argument<Double>("longitude") ?: 0.0
                    val activityType = call.argument<String>("activityType") ?: "STILL"
                    val arrivedAtMs = call.argument<Number>("arrivedAtMs")?.toLong()
                        ?: System.currentTimeMillis()
                    val departedAtMs = call.argument<Number>("departedAtMs")?.toLong()
                    val id = TdayNotificationListenerService.recordGeofenceVisit(
                        context = this,
                        label = label,
                        latitude = latitude,
                        longitude = longitude,
                        activityType = activityType,
                        arrivedAtMs = arrivedAtMs,
                        departedAtMs = departedAtMs
                    )
                    result.success(id)
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_PICK_FILE) {
            val callback = pendingPickResult ?: return
            pendingPickResult = null
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                callback.success(null)
                return
            }
            val uri = data.data!!
            try {
                var displayName = "imported_file"
                contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIdx >= 0 && cursor.moveToFirst()) {
                        displayName = cursor.getString(nameIdx) ?: displayName
                    }
                }
                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                if (bytes == null) {
                    callback.success(null)
                    return
                }
                callback.success(
                    mapOf(
                        "name" to displayName,
                        "bytes" to bytes,
                        "path" to uri.toString()
                    )
                )
            } catch (e: Exception) {
                callback.error("PICK_FAILED", e.message, null)
            }
            return
        }

        if (requestCode == REQUEST_SAVE_FILE) {
            val callback = pendingSaveResult ?: return
            val bytes = pendingSaveBytes
            pendingSaveResult = null
            pendingSaveBytes = null
            if (resultCode != Activity.RESULT_OK || data?.data == null || bytes == null) {
                callback.success(null)
                return
            }
            val uri = data.data!!
            try {
                contentResolver.openOutputStream(uri)?.use { out ->
                    out.write(bytes)
                    out.flush()
                }
                callback.success(uri.toString())
            } catch (e: Exception) {
                callback.error("SAVE_FAILED", e.message, null)
            }
        }
    }

    companion object {
        private const val CHANNEL_NAME = "com.byhadong.tday/collector"
        private const val STORAGE_CHANNEL_NAME = "com.byhadong.tday/storage"
        private const val DEVICE_SECRET_KEY = "__tday_device_secret_v1"
        private const val REQUEST_PICK_FILE = 4101
        private const val REQUEST_SAVE_FILE = 4102
    }
}

private class TdayVaultDbHelper(context: Context) :
    SQLiteOpenHelper(context, DB_NAME, null, DB_VERSION) {

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            "CREATE TABLE IF NOT EXISTS $TABLE_NAME (" +
                "k TEXT PRIMARY KEY, " +
                "v TEXT NOT NULL)"
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        onCreate(db)
    }

    fun readJson(key: String): String? {
        val db = readableDatabase
        db.rawQuery("SELECT v FROM $TABLE_NAME WHERE k = ?", arrayOf(key)).use { cursor ->
            if (!cursor.moveToFirst()) return null
            val encoded = cursor.getString(0) ?: return null
            return decryptValue(encoded)
        }
    }

    fun writeJson(key: String, value: String) {
        val encrypted = encryptValue(value)
        val cv = ContentValues().apply {
            put("k", key)
            put("v", encrypted)
        }
        writableDatabase.insertWithOnConflict(
            TABLE_NAME,
            null,
            cv,
            SQLiteDatabase.CONFLICT_REPLACE
        )
    }

    fun deleteKey(key: String) {
        writableDatabase.delete(TABLE_NAME, "k = ?", arrayOf(key))
    }

    fun clearAll() {
        writableDatabase.delete(TABLE_NAME, null, null)
    }

    private fun getOrCreateKey(): SecretKey {
        val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val existing = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
        if (existing != null) return existing

        val keyGenerator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            ANDROID_KEYSTORE
        )
        keyGenerator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return keyGenerator.generateKey()
    }

    private fun encryptValue(plaintext: String): String {
        val cipher = Cipher.getInstance(AES_GCM_NO_PADDING)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
        val iv = cipher.iv
        val ct = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
        val combined = ByteArray(iv.size + ct.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(ct, 0, combined, iv.size, ct.size)
        return Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decryptValue(encoded: String): String? {
        return try {
            val combined = Base64.decode(encoded, Base64.NO_WRAP)
            if (combined.size <= GCM_IV_LENGTH) return null
            val iv = combined.copyOfRange(0, GCM_IV_LENGTH)
            val ct = combined.copyOfRange(GCM_IV_LENGTH, combined.size)
            val cipher = Cipher.getInstance(AES_GCM_NO_PADDING)
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(128, iv))
            String(cipher.doFinal(ct), Charsets.UTF_8)
        } catch (_: Exception) {
            null
        }
    }

    companion object {
        private const val DB_NAME = "tday_vault.db"
        private const val DB_VERSION = 1
        private const val TABLE_NAME = "vault_kv"
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val KEY_ALIAS = "tday_vault_aes256"
        private const val AES_GCM_NO_PADDING = "AES/GCM/NoPadding"
        private const val GCM_IV_LENGTH = 12
    }
}
