enum RouteType {
  reservation,
  walkIn,
  reservationAndWalkIn,
  privateBooking;

  /// UI text (show in dropdown)
  String get label {
    switch (this) {
      case RouteType.reservation:
        return 'Reservation';
      case RouteType.walkIn:
        return 'Walk-in';
      case RouteType.reservationAndWalkIn:
        return 'Reservation + Walk-in';
      case RouteType.privateBooking:
        return 'Private Booking';
    }
  }

  /// API value (send to backend)
  String get apiValue {
    switch (this) {
      case RouteType.reservation:
        return 'reservation';
      case RouteType.walkIn:
        return 'walk_in';
      case RouteType.reservationAndWalkIn:
        return 'reservation_and_walk_in';
      case RouteType.privateBooking:
        return 'private_booking';
    }
  }


  /// Display-only label for an API value ("reservation_and_walk_in" →
  /// "Reservation + Walk-in"). Unlike [fromString], an unknown value is never
  /// shown as "Walk-in": it is made readable as-is ("pre_order" → "Pre order").
  static String displayLabel(String? value) {
    final String raw = (value ?? '').trim();
    for (final RouteType type in RouteType.values) {
      if (type.apiValue == raw) return type.label;
    }
    if (raw.isEmpty) return '';
    final String words = raw.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
    if (words.isEmpty) return '';
    return words[0].toUpperCase() + words.substring(1);
  }

  static RouteType fromString(String? value) {
    switch (value) {
      case 'reservation': return RouteType.reservation;
      case 'walk_in': return RouteType.walkIn;
      case 'reservation_and_walk_in': return RouteType.reservationAndWalkIn;
      case 'private_booking': return RouteType.privateBooking;
      default: return RouteType.walkIn;
    }
  }

}