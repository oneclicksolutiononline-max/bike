import 'dart:io';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import '../api_client.dart';
import '../utils.dart';

class OcrResult {
  final double? odoKm;
  final double? qtyL;
  final double? rate;
  final double? amount;
  final String? vendorName;
  final String? docType;
  final String? title;
  final String? docNumber;
  final String? issueDate;
  final String? expiryDate;
  final String source;
  final String message;

  OcrResult({
    this.odoKm,
    this.qtyL,
    this.rate,
    this.amount,
    this.vendorName,
    this.docType,
    this.title,
    this.docNumber,
    this.issueDate,
    this.expiryDate,
    required this.source,
    required this.message,
  });
}

/// Dual OCR: Instant offline Google ML Kit first, optional Claude Vision cloud OCR.
class OcrService {
  static Future<OcrResult> scanMeter(File file, BikeApi api) async {
    // 1. Try Cloud Claude Vision first if online & configured (most accurate for digital LCDs)
    final cloud = await api.runCloudOcr(file, 'meter');
    if (cloud.ok && cloud.data['data'] is Map) {
      final d = cloud.data['data'] as Map;
      final odo = (d['odo_km'] as num?)?.toDouble();
      if (odo != null) {
        return OcrResult(
          odoKm: odo,
          source: 'claude',
          message: 'Claude AI read $odo km — verify before saving.',
        );
      }
    }

    // 2. Fallback to instant on-device ML Kit OCR (works 100% offline!)
    try {
      final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      final input = InputImage.fromFile(file);
      final recognized = await recognizer.processImage(input);
      await recognizer.close();
      final odo = Fmt.extractOdoFromText(recognized.text);
      if (odo != null) {
        return OcrResult(
          odoKm: odo,
          source: 'mlkit',
          message: 'On-device OCR detected $odo km — please verify.',
        );
      }
    } catch (_) {}

    return OcrResult(
      source: 'none',
      message: 'Photo saved. Enter odometer reading manually.',
    );
  }

  static Future<OcrResult> scanFuelPhoto(
      File file, BikeApi api, String task) async {
    final cloud = await api.runCloudOcr(file, task);
    if (cloud.ok && cloud.data['data'] is Map) {
      final d = cloud.data['data'] as Map;
      return OcrResult(
        odoKm: (d['odo_km'] as num?)?.toDouble(),
        qtyL: (d['qty_l'] as num?)?.toDouble(),
        rate: (d['rate'] as num?)?.toDouble(),
        amount: (d['amount'] as num?)?.toDouble(),
        vendorName: d['vendor_name']?.toString(),
        source: 'claude',
        message: 'AI extracted details — please verify values.',
      );
    }
    return OcrResult(
      source: 'none',
      message:
          'Photo saved. Enter values manually (connect Claude API for auto-read).',
    );
  }

  static Future<OcrResult> scanDocument(File file, BikeApi api) async {
    final cloud = await api.runCloudOcr(file, 'document');
    if (cloud.ok && cloud.data['data'] is Map) {
      final d = cloud.data['data'] as Map;
      return OcrResult(
        docType: d['doc_type']?.toString(),
        title: d['title']?.toString(),
        docNumber: d['doc_number']?.toString(),
        issueDate: d['issue_date']?.toString(),
        expiryDate: d['expiry_date']?.toString(),
        amount: (d['cost'] as num?)?.toDouble(),
        source: 'claude',
        message: 'Expiry date extracted — please verify before saving.',
      );
    }
    return OcrResult(
      source: 'none',
      message:
          'Document saved. Enter expiry date manually (connect Claude API for auto-fetch).',
    );
  }
}
