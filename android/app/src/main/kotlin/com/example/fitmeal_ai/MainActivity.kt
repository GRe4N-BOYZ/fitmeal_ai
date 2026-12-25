package com.example.fitmeal_ai

import android.Manifest
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

// health パッケージのヘルスコネクト権限リクエスト（registerForActivityResult）および
// 成分表示OCR向けの画像取得（カメラ撮影 / ギャラリー選択）に対応するため
// FlutterFragmentActivity を継承する。
class MainActivity : FlutterFragmentActivity() {
    private var pendingResult: MethodChannel.Result? = null
    private var pendingCaptureFile: File? = null

    private lateinit var takePictureLauncher: ActivityResultLauncher<Uri>
    private lateinit var pickImageLauncher: ActivityResultLauncher<String>
    private lateinit var cameraPermissionLauncher: ActivityResultLauncher<String>

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        takePictureLauncher = registerForActivityResult(
            ActivityResultContracts.TakePicture()
        ) { success ->
            val result = pendingResult
            val file = pendingCaptureFile
            pendingResult = null
            pendingCaptureFile = null
            if (success && file != null && file.exists()) {
                result?.success(file.absolutePath)
            } else {
                result?.success(null)
            }
        }

        pickImageLauncher = registerForActivityResult(
            ActivityResultContracts.GetContent()
        ) { uri ->
            val result = pendingResult
            pendingResult = null
            if (uri == null) {
                result?.success(null)
                return@registerForActivityResult
            }
            try {
                val outFile = createTempOcrFile("ocr_picked.jpg")
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(outFile).use { output ->
                        input.copyTo(output)
                    }
                }
                result?.success(outFile.absolutePath)
            } catch (e: Exception) {
                result?.error("PICK_FAILED", e.message, null)
            }
        }

        cameraPermissionLauncher = registerForActivityResult(
            ActivityResultContracts.RequestPermission()
        ) { granted ->
            if (granted) {
                launchCameraCapture()
            } else {
                pendingResult?.error("CAMERA_DENIED", "カメラ権限が許可されませんでした", null)
                pendingResult = null
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 追加の外部パッケージを増やさずに、成分表示OCR用の撮影・写真選択を提供する
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.example.fitmeal_ai/image_capture"
        ).setMethodCallHandler { call, result ->
            if (pendingResult != null) {
                result.error("BUSY", "別の画像取得が進行中です", null)
                return@setMethodCallHandler
            }

            when (call.method) {
                "takePhoto" -> {
                    pendingResult = result
                    val hasPermission = ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.CAMERA
                    ) == PackageManager.PERMISSION_GRANTED
                    if (hasPermission) {
                        launchCameraCapture()
                    } else {
                        cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
                    }
                }
                "pickImage" -> {
                    pendingResult = result
                    pickImageLauncher.launch("image/*")
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun launchCameraCapture() {
        try {
            val file = createTempOcrFile("ocr_capture.jpg")
            pendingCaptureFile = file
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file
            )
            takePictureLauncher.launch(uri)
        } catch (e: Exception) {
            pendingResult?.error("CAPTURE_FAILED", e.message, null)
            pendingResult = null
            pendingCaptureFile = null
        }
    }

    private fun createTempOcrFile(fileName: String): File {
        val dir = File(cacheDir, "ocr_images")
        if (!dir.exists()) {
            dir.mkdirs()
        }
        return File(dir, fileName)
    }
}
