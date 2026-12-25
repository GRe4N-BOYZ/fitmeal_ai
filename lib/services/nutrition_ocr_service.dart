import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'nutrition_ocr_parser.dart';

/// OCR 用の画像取得元。
enum OcrImageSource {
  camera,
  gallery,
}

/// 栄養成分表示の撮影・写真選択から日本語 OCR と数値抽出までを行うサービス。
///
/// 画像取得は追加パッケージを増やさないよう、Android 側の MethodChannel
/// （MainActivity.kt）経由で標準カメラ／写真ピッカーを呼び出す。
class NutritionOcrService {
  static const MethodChannel _captureChannel = MethodChannel(
    'com.example.fitmeal_ai/image_capture',
  );

  /// 指定した取得元から画像を取得し、日本語 MLKit OCR で栄養成分を解析する。
  /// ユーザーが撮影・選択をキャンセルした場合は null を返す。
  Future<ParsedNutrition?> scanNutritionLabel(OcrImageSource source) async {
    final method = source == OcrImageSource.camera ? 'takePhoto' : 'pickImage';
    final imagePath = await _captureChannel.invokeMethod<String>(method);
    if (imagePath == null || imagePath.isEmpty) {
      return null;
    }

    return recognizeFromFile(imagePath);
  }

  /// ローカル画像ファイルパスから日本語 OCR を実行し、栄養素を抽出する。
  Future<ParsedNutrition> recognizeFromFile(String filePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.japanese);
    try {
      final inputImage = InputImage.fromFilePath(filePath);
      final recognized = await recognizer.processImage(inputImage);
      return parseNutritionLabelText(recognized.text);
    } finally {
      await recognizer.close();
    }
  }
}
