import 'package:flutter_test/flutter_test.dart';
import 'package:loci/core/enums/route_type.dart';
import 'package:loci/features/explore_activity/data/models/update_route_request_model.dart';
import 'package:loci/features/explore_activity/presentation/controllers/route_edit_controller.dart';

/// Saving a route must send its availability only when the user changed it,
/// so other edits never overwrite the stored value.
void main() {
  Map<String, String> fieldsFor(String serverValue, RouteType? formValue) {
    // What the form opens with for this server value.
    final RouteType initial = RouteType.fromString(serverValue);
    return RouteUpdateRequest(
      routeId: 'r1',
      title: 'New title',
      availabilityType: availabilityToSave(
        current: formValue ?? initial,
        initial: initial,
      ),
    ).toFields();
  }

  test('title-only edit keeps an unknown availability on the server', () {
    // "pre_order" isn't a known option, so the form shows Walk-in.
    final fields = fieldsFor('pre_order', null);
    expect(fields, {'title': 'New title'});
  });

  test('title-only edit leaves a known availability alone', () {
    expect(
      fieldsFor(
        'reservation_and_walk_in',
        null,
      ).containsKey('availabilityType'),
      isFalse,
    );
  });

  test('choosing a new availability sends it', () {
    expect(
      fieldsFor('walk_in', RouteType.privateBooking)['availabilityType'],
      'private_booking',
    );
    expect(
      fieldsFor('pre_order', RouteType.reservation)['availabilityType'],
      'reservation',
    );
  });

  test('re-selecting the original option sends nothing', () {
    expect(
      availabilityToSave(
        current: RouteType.reservation,
        initial: RouteType.reservation,
      ),
      isNull,
    );
  });
}
