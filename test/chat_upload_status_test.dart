import 'package:flutter_test/flutter_test.dart';
import 'package:loci/features/chat/domain/services/chat_attachment_uploader.dart';

void main() {
  const mb = 1024 * 1024;

  test('compressing shows a percentage and a determinate ring', () {
    const s = UploadStatus(UploadStage.compressing, 0.4);
    expect(s.label, 'Compressing 40%');
    expect(s.ringValue, 0.4);
  });

  test('sending a large file shows megabytes sent of total', () {
    const s = UploadStatus(UploadStage.sending, 0.5, totalBytes: 6 * mb);
    expect(s.label, '3.0 / 6.0 MB');
    expect(s.ringValue, 0.5);
  });

  test('sending a small file falls back to a percentage', () {
    const s = UploadStatus(UploadStage.sending, 0.25, totalBytes: 200 * 1024);
    expect(s.label, 'Sending 25%');
  });

  test('finishing spins while the server stores the file', () {
    const s = UploadStatus(UploadStage.finishing, 1, totalBytes: 6 * mb);
    expect(s.label, 'Finishing…');
    expect(s.ringValue, isNull);
  });
}
