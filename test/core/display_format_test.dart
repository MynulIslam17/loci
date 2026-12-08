import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:loci/core/enums/route_type.dart';
import 'package:loci/core/utils/time_parser.dart';

void main() {
  group('formatEventDateTime', () {
    test('UTC from the API is shown in the device time zone', () {
      const String raw = '2026-12-02T03:30:00.000Z';
      final DateTime local = DateTime.utc(2026, 12, 2, 3, 30).toLocal();
      expect(
        formatEventDateTime(raw),
        DateFormat("EEE, MMM d, yyyy '·' h:mm a").format(local),
      );
      // Never the raw ISO string.
      expect(formatEventDateTime(raw), isNot(contains('T03:30')));
    });

    test('UTC+6 (Dhaka): 03:30Z is 9:30 AM the same day', () {
      // Fixed-offset check that doesn't depend on the test machine's zone.
      final DateTime dhaka = DateTime.utc(2026, 12, 2, 3, 30).add(const Duration(hours: 6));
      expect(
        DateFormat("EEE, MMM d, yyyy '·' h:mm a").format(dhaka),
        'Wed, Dec 2, 2026 · 9:30 AM',
      );
    });

    test('a date that crosses midnight locally moves to the right day', () {
      const String raw = '2026-12-01T22:30:00.000Z';
      final DateTime local = DateTime.utc(2026, 12, 1, 22, 30).toLocal();
      expect(formatEventDateTime(raw), contains('${local.day},'));
    });

    test('empty or unparseable values', () {
      expect(formatEventDateTime(''), 'Date to be announced');
      expect(formatEventDateTime('   '), 'Date to be announced');
      expect(formatEventDateTime('Next Friday'), 'Next Friday');
    });
  });

  group('RouteType.displayLabel', () {
    test('every API value gets its friendly label', () {
      expect(RouteType.displayLabel('reservation'), 'Reservation');
      expect(RouteType.displayLabel('walk_in'), 'Walk-in');
      expect(RouteType.displayLabel('reservation_and_walk_in'), 'Reservation + Walk-in');
      expect(RouteType.displayLabel('private_booking'), 'Private Booking');
    });

    test('unknown values are made readable, never mislabelled as Walk-in', () {
      expect(RouteType.displayLabel('pre_order'), 'Pre order');
      expect(RouteType.displayLabel('___'), '');
      expect(RouteType.displayLabel(''), '');
      expect(RouteType.displayLabel(null), '');
    });

    test('values sent to the API are unchanged', () {
      expect(RouteType.reservationAndWalkIn.apiValue, 'reservation_and_walk_in');
      expect(RouteType.fromString('walk_in'), RouteType.walkIn);
    });
  });
}
