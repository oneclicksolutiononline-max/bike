import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Makes a picture of what stands under [key] and hands it to other apps.
Future<void> sharePicture(GlobalKey key, String name) async {
  final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  // 1080 wide, whatever the phone is.
  final image = await box.toImage(pixelRatio: 1080 / box.size.width);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('${(await getTemporaryDirectory()).path}/pictures');
    // The one before was handed over long ago.
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    final file = File('${dir.path}/$name.png');
    await file.writeAsBytes(data!.buffer.asUint8List(), flush: true);
    await Share.shareXFiles([XFile(file.path, mimeType: 'image/png')]);
  } finally {
    image.dispose();
  }
}
