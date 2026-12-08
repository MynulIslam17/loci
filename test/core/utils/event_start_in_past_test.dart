import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/utils/acitvity_validator.dart';

/// The server refuses an event that starts in the past; the form says so first.
void main() {
  final now = DateTime(2026, 12, 3, 14, 0);
  bool past(DateTime d, TimeOfDay t) =>
      ActivityValidator.isEventStartInPast(d, t, now: now);

  test('earlier today is in the past', () {
    expect(
      past(DateTime(2026, 12, 3), const TimeOfDay(hour: 9, minute: 30)),
      isTrue,
    );
  });

  test('later today and future days are fine', () {
    expect(
      past(DateTime(2026, 12, 3), const TimeOfDay(hour: 18, minute: 0)),
      isFalse,
    );
    expect(
      past(DateTime(2026, 12, 4), const TimeOfDay(hour: 8, minute: 0)),
      isFalse,
    );
  });

  test('yesterday is in the past whatever the time', () {
    expect(
      past(DateTime(2026, 12, 2), const TimeOfDay(hour: 23, minute: 59)),
      isTrue,
    );
  });
}
