import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/utils/time_parser.dart';
import 'package:loci/features/explore_activity/presentation/controllers/event_edit_controller.dart';

/// Editing an event's date or time must save the picked day at the picked
/// time — the same instant create saves — so the list keeps the right time.
void main() {
  const nineThirty = TimeOfDay(hour: 9, minute: 30);
  // What the form holds after loading a saved event: the local start.
  final loaded = DateTime(2026, 12, 2, 9, 30);

  DateTime savedLocal(String? iso) => DateTime.parse(iso!).toLocal();

  test('nothing changed: the start is not sent', () {
    expect(
      eventStartToSave(
        dateChanged: false,
        timeChanged: false,
        day: loaded,
        time: nineThirty,
      ),
      isNull,
    );
  });

  test('new date keeps the event time (picker returns midnight)', () {
    final iso = eventStartToSave(
      dateChanged: true,
      timeChanged: false,
      day: DateTime(2026, 12, 5),
      time: nineThirty,
    );
    expect(savedLocal(iso), DateTime(2026, 12, 5, 9, 30));
    expect(iso, endsWith('Z'));
    expect(formatEventDateTime(iso!), 'Sat, Dec 5, 2026 · 9:30 AM');
  });

  test('new time alone moves the saved start to that time', () {
    final iso = eventStartToSave(
      dateChanged: false,
      timeChanged: true,
      day: loaded,
      time: const TimeOfDay(hour: 14, minute: 15),
    );
    expect(savedLocal(iso), DateTime(2026, 12, 2, 14, 15));
    expect(formatEventDateTime(iso!), 'Wed, Dec 2, 2026 · 2:15 PM');
  });

  test('matches what create sends for the same day and time', () {
    final day = DateTime(2026, 12, 9);
    const time = TimeOfDay(hour: 18, minute: 0);
    expect(
      eventStartToSave(
        dateChanged: true,
        timeChanged: true,
        day: day,
        time: time,
      ),
      combineToUtcIso(day, time),
    );
  });

  test('a missing part sends nothing rather than a wrong start', () {
    expect(
      eventStartToSave(
        dateChanged: true,
        timeChanged: false,
        day: DateTime(2026, 12, 5),
        time: null,
      ),
      isNull,
    );
  });
}
