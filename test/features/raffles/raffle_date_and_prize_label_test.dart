import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/utils/date_parser.dart';
import 'package:loci/features/explore_activity/presentation/widgets/coupon_upload_card.dart';
import 'package:loci/features/explore_activity/presentation/widgets/raffles_edit_card.dart';

/// UTC ISO string for local midnight on [day] in December 2026 — what the
/// app sends when a business picks that day as a raffle start or end.
String _utcFor(int day) => DateTime(2026, 12, day).toUtc().toIso8601String();

void main() {
  group('raffle date range', () {
    test('shows the local days the business picked, not the UTC days', () {
      // In UTC+ zones (e.g. Dhaka) local midnight on 3 Dec is 2 Dec in UTC.
      expect(
        DateParserHelper.localShortDateRange(_utcFor(1), _utcFor(3)),
        '1 Dec - 3 Dec',
      );
    });

    test('a server timestamp is converted to local time', () {
      final DateTime utc = DateTime.utc(2026, 12, 2, 18);
      final DateTime local = utc.toLocal();
      expect(
        DateParserHelper.localShortDateRange(
          utc.toIso8601String(),
          utc.toIso8601String(),
        ),
        '${DateParserHelper.shortDate(local)} - '
        '${DateParserHelper.shortDate(local)}',
      );
    });

    test('missing or invalid dates show the fallback instead of crashing', () {
      expect(DateParserHelper.localShortDateRange('', _utcFor(3)), '');
      expect(
        DateParserHelper.localShortDateRange(
          _utcFor(1),
          null,
          fallback: 'Dates not set',
        ),
        'Dates not set',
      );
      expect(
        DateParserHelper.localShortDateRange('soon', 'later', fallback: '-'),
        '-',
      );
    });

    testWidgets('list card shows the range without the "Ends" prefix', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RaffleEditCard(
                title: 'QA raffle',
                description: 'desc',
                dateRange: '1 Dec - 3 Dec',
                prizeText: 'Prize',
                imageUrl: '',
                organizerName: 'Shop',
                onEdit: () {},
                onView: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('1 Dec - 3 Dec'), findsOneWidget);
      expect(find.textContaining('Ends'), findsNothing);
    });
  });

  group('prize image card', () {
    Future<void> pump(WidgetTester tester, CouponUploadCard card) =>
        tester.pumpWidget(MaterialApp(home: Scaffold(body: card)));

    const String storedUrl =
        'https://cdn.example.com/uploads/2f23455d-47a6-4704-aeb3-1c2d3e4f5a6b.jpg';

    testWidgets('saved image: friendly label, no file id, delete still works', (
      tester,
    ) async {
      var deleted = 0;
      var tapped = 0;
      await pump(
        tester,
        CouponUploadCard(
          file: null,
          imageUrl: storedUrl,
          onTap: () => tapped++,
          onDelete: () => deleted++,
        ),
      );
      expect(find.text('Current prize image'), findsOneWidget);
      expect(find.text('Uploaded'), findsOneWidget);
      expect(find.textContaining('(API)'), findsNothing);
      expect(find.textContaining('2f23455d'), findsNothing);

      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      expect(deleted, 1);
      expect(tapped, 0);
    });

    testWidgets('newly picked image: labelled as selected', (tester) async {
      await pump(
        tester,
        CouponUploadCard(
          file: File('/tmp/image_picker_9F1C2A7B-1D2E-4F00-8A1B.jpg'),
          imageUrl: storedUrl,
          onDelete: () {},
        ),
      );
      expect(find.text('New prize image'), findsOneWidget);
      expect(find.text('Selected'), findsOneWidget);
      expect(find.textContaining('image_picker_'), findsNothing);
    });

    testWidgets('nothing chosen: upload prompt is unchanged', (tester) async {
      var tapped = 0;
      await pump(tester, CouponUploadCard(file: null, onTap: () => tapped++));
      expect(find.text('Upload Coupon'), findsOneWidget);
      await tester.tap(find.text('Browse'));
      expect(tapped, 1);
    });
  });
}
