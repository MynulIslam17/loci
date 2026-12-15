import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Converts a TimeOfDay object to a formatted 12-hour string (e.g. 9:30 AM)
/// Used when user selects time from a picker
String formatTime(TimeOfDay time) {
  int hour = time.hour;
  int minute = time.minute;
  String period = "AM";

  if (hour >= 12) {
    period = "PM";
    if (hour > 12) hour -= 12;
  } else if (hour == 0) {
    hour = 12;
  }

  return "$hour:${minute.toString().padLeft(2, '0')} $period";
}

/// Combines a selected date and time into a UTC ISO string
/// Used when sending data to API (backend expects UTC format)
String combineToUtcIso(DateTime date, TimeOfDay time) {
  final combined = DateTime(
    date.year,
    date.month,
    date.day,
    time.hour,
    time.minute,
  );

  return combined.toUtc().toIso8601String();
}

/// Parses a time string into TimeOfDay
/// Supports:
/// - 12-hour format (e.g. "9:30 PM")
/// - 24-hour format (e.g. "21:30")
/// Returns null if parsing fails
TimeOfDay? parseTime(String? time) {
  if (time == null || time.trim().isEmpty) return null;

  try {
    time = time.trim().replaceAll(RegExp(r'\s+'), ' ');

    final is12Hour = time.toUpperCase().contains("AM") || time.toUpperCase().contains("PM");

    if (is12Hour) {
      final parts = time.split(' ');
      final timePart = parts[0];
      final period = parts[1].toUpperCase();

      final split = timePart.split(':');
      int hour = int.parse(split[0]);
      int minute = int.parse(split[1]);

      if (period == "PM" && hour != 12) hour += 12;
      if (period == "AM" && hour == 12) hour = 0;

      return TimeOfDay(hour: hour, minute: minute);
    } else {
      // 24-hour format support
      final split = time.split(':');
      int hour = int.parse(split[0]);
      int minute = int.parse(split[1]);

      return TimeOfDay(hour: hour, minute: minute);
    }
  } catch (e) {
    debugPrint("parseTime failed: $time → $e");
    return null;
  }
}

/// Converts UTC ISO string (from API) to local formatted time string
/// Example:
/// Input:  "2026-04-09T03:09:53.240Z"
/// Output: "9:09 AM" (based on device timezone)
/// Used when displaying API time in UI
String formatUtcToLocalTime(String utcString) {
  final dt = DateTime.parse(utcString).toLocal();

  final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final minute = dt.minute.toString().padLeft(2, '0');
  final ampm = dt.hour >= 12 ? 'PM' : 'AM';

  return "$hour:$minute $ampm";
}



/// Display-only: an event's date-time from the API (UTC ISO, e.g.
/// "2026-12-02T03:30:00.000Z") in the device's time zone, e.g.
/// "Wed, Dec 2, 2026 · 9:30 AM". The stored value is never changed. A value
/// that isn't a date is shown as-is rather than hidden.
String formatEventDateTime(String raw, {DateFormat? format}) {
  final DateTime? parsed = DateTime.tryParse(raw.trim());
  if (parsed == null) return raw.trim().isEmpty ? 'Date to be announced' : raw;
  return (format ?? DateFormat("EEE, MMM d, yyyy '·' h:mm a")).format(
    parsed.toLocal(),
  );
}

/// Returns human-readable relative time
/// Example Outputs:
/// "Just now"        → if within a few seconds
/// "5m ago"          → if minutes ago
/// "3h ago"          → if hours ago
/// "2d ago"          → if days ago
/// "20 Apr 2026"     → if older than 7 days

String formatRelativeTime(String utcString) {
  final time = DateTime.parse(utcString).toLocal();
  final now = DateTime.now();
  final diff = now.difference(time);

  if (diff.inSeconds < 60) return "Just now";
  if (diff.inMinutes < 60) return "${diff.inMinutes}m ago";
  if (diff.inHours < 24) return "${diff.inHours}h ago";
  if (diff.inDays < 7) return "${diff.inDays}d ago";

  return DateFormat("d MMM yyyy").format(time);
}

//5 May 2026 • 04:30 PM
// 12 Jan 2025 • 09:15 AM

String formatDateTime(String utcString) {
  final time = DateTime.parse(utcString).toLocal();
  return DateFormat("d MMM yyyy • hh:mm a").format(time);
}