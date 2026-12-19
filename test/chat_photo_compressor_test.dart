import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:loci/features/chat/domain/services/chat_photo_compressor.dart';

/// Minimal JPEG: SOI, an APP0 segment to skip, then SOF0 with the size.
Uint8List _jpeg(int w, int h, {int sofMarker = 0xC0}) => Uint8List.fromList([
  0xFF, 0xD8, //
  0xFF, 0xE0, 0x00, 0x06, 0x4A, 0x46, 0x49, 0x46, // APP0, length 6
  0xFF, sofMarker, 0x00, 0x11, 0x08, h >> 8, h & 0xFF, w >> 8, w & 0xFF,
  0x03, 0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01,
  0xFF, 0xDA, 0x00, 0x02,
]);

void main() {
  test('reads JPEG size past other segments', () {
    expect(ChatPhotoCompressor.jpegSize(_jpeg(1600, 1200)), (1600, 1200));
  });

  test('reads progressive JPEG size (SOF2)', () {
    expect(ChatPhotoCompressor.jpegSize(_jpeg(900, 1600, sofMarker: 0xC2)), (
      900,
      1600,
    ));
  });

  test('DHT (C4) is not mistaken for a frame header', () {
    final b = Uint8List.fromList([
      0xFF, 0xD8, //
      0xFF, 0xC4, 0x00, 0x04, 0x00, 0x00, // DHT
      ..._jpeg(640, 480).sublist(2),
    ]);
    expect(ChatPhotoCompressor.jpegSize(b), (640, 480));
  });

  test('non-JPEG returns null', () {
    expect(
      ChatPhotoCompressor.jpegSize(Uint8List.fromList([1, 2, 3, 4])),
      isNull,
    );
  });

  test('reads PNG size from IHDR', () {
    final png = Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // IHDR
      0x00, 0x00, 0x04, 0xB0, // 1200
      0x00, 0x00, 0x02, 0x58, // 600
    ]);
    expect(ChatPhotoCompressor.pngSize(png), (1200, 600));
  });
}
