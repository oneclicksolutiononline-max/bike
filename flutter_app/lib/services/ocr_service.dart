import 'dart:io';
import '../api_client.dart';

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

/// Reads vehicle documents with Claude when a key is saved.
class OcrService {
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
