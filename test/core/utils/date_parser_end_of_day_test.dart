import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/utils/date_parser.dart';

/// A raffle closes at its exact `endDate`. Date range pickers give midnight at
/// the start of the last day, so the app sends the end of that day instead.
void main() {
  test('end of day is the last millisecond of the same local day', () {
    final end = DateParserHelper.endOfDay(DateTime(2026, 12, 3));
    expect(end, DateTime(2026, 12, 3, 23, 59, 59, 999));
  });

  test('keeps the day whatever time it is given', () {
    final end = DateParserHelper.endOfDay(DateTime(2026, 12, 3, 17, 45));
    expect(end.day, 3);
    expect(end.hour, 23);
  });

  test('a one-day range ends after it starts', () {
    final start = DateTime(2026, 12, 5);
    final end = DateParserHelper.endOfDay(start);
    expect(end.isAfter(start), isTrue);
    expect(DateParserHelper.isSameDay(start, end), isTrue);
  });

  test('sent as UTC it is still the local end of the day', () {
    final local = DateParserHelper.endOfDay(DateTime(2026, 12, 3));
    final roundTrip = DateTime.parse(local.toUtc().toIso8601String()).toLocal();
    expect(roundTrip, local);
  });
}
