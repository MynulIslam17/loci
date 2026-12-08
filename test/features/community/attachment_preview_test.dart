import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:loci/shared/widgets/attachment_picker_field.dart';

void main() {
  Future<({int changes, int removes})> pump(
    WidgetTester tester,
    String path, {
    String? tap,
  }) async {
    var changes = 0, removes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AttachmentPickerField(
            selectedFile: File(path),
            onPickFile: () => changes++,
            onRemoveFile: () => removes++,
            title: 'Image',
            emptyLabel: 'Add image',
          ),
        ),
      ),
    );
    if (tap != null) {
      await tester.tap(find.text(tap));
      await tester.pump();
    }
    return (changes: changes, removes: removes);
  }

  testWidgets('a picked photo is previewed, not shown as a file name', (
    tester,
  ) async {
    await pump(tester, '/tmp/loci_upload_1796120544219631.jpg');
    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('loci_upload_'), findsNothing);
    expect(find.text('Change'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);
  });

  testWidgets('Change re-opens the picker; Remove clears it', (tester) async {
    expect((await pump(tester, '/tmp/a.jpg', tap: 'Change')).changes, 1);
    expect((await pump(tester, '/tmp/a.jpg', tap: 'Remove')).removes, 1);
  });

  testWidgets('documents keep the file-name card', (tester) async {
    await pump(tester, '/tmp/menu.pdf');
    expect(find.text('menu.pdf'), findsOneWidget);
    expect(find.text('Change'), findsNothing);
  });
}
