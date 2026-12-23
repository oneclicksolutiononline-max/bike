import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import '../api_client.dart';
import '../data/local_db.dart';
import '../data/photo_store.dart';

/// A photo of the signed-in person. It is read from the internet once and
/// from the phone after that; a photo never changes under the same key.
class MediaImage extends ImageProvider<MediaImage> {
  final BikeApi api;
  final String photo;
  final String owner = LocalDb.owner;
  MediaImage(this.api, this.photo);

  @override
  Future<MediaImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(MediaImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    try {
      final file = await PhotoStore.find(owner, photo);
      if (file != null) return await _open(file, decode);
      final bytes = await api.photo(photo);
      unawaited(PhotoStore.keep(owner, photo, bytes));
      return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } catch (_) {
      // Asked for again the next time it is shown.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  Future<ui.Codec> _open(File file, ImageDecoderCallback decode) async {
    try {
      return await decode(
          await ui.ImmutableBuffer.fromUint8List(await file.readAsBytes()));
    } catch (_) {
      await file.delete();
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is MediaImage && other.photo == photo && other.owner == owner;

  @override
  int get hashCode => Object.hash(photo, owner);
}
