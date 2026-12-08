import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/enums/notification_type.dart';

void main() {
  test(
    'cancelled-activity notifications are known types that open nothing',
    () {
      for (final (raw, type) in [
        ('event_cancelled', NotificationType.eventCancelled),
        ('raffle_cancelled', NotificationType.raffleCancelled),
        ('route_cancelled', NotificationType.routeCancelled),
      ]) {
        expect(NotificationType.fromString(raw), type);
        expect(type.opensDetailScreen, isFalse);
        expect(type.hasInlineActions, isFalse);
      }
    },
  );
}
