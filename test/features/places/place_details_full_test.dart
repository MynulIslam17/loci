import 'package:flutter_test/flutter_test.dart';
import 'package:loci/features/places/data/models/place_models.dart';

void main() {
  test('the picker response still parses (no full fields)', () {
    final d = PlaceDetails.fromJson({
      'placeId': 'p1',
      'name': 'Shine Car Wash',
      'address': 'Dhaka',
      'coordinates': {'lat': 23.7, 'lng': 90.4},
    });
    expect(d.name, 'Shine Car Wash');
    expect(d.lat, 23.7);
    expect(d.phone, isNull);
    expect(d.photos, isEmpty);
    expect(d.weekdayHours, isEmpty);
    expect(d.businessId, isNull);
  });

  test('view=full fields are read', () {
    final d = PlaceDetails.fromJson({
      'placeId': 'p1',
      'name': 'Shine Car Wash',
      'address': 'Dhaka',
      'coordinates': {'lat': 23.7, 'lng': 90.4},
      'phone': '01700-000000',
      'website': ' https://shine.example ',
      'primaryTypeLabel': 'Car wash',
      'rating': 4.4,
      'userRatingCount': 120,
      'openingHours': {
        'openNow': true,
        'weekdayText': ['Monday: 9 AM – 5 PM', '', 'Tuesday: Closed'],
      },
      'photos': [
        {
          'url': 'http://127.0.0.1:6002/api/v1/places/photos/abc',
          'attributions': [
            {'displayName': 'Ann', 'uri': null},
          ],
        },
        {'url': ''},
      ],
      'googleMapsUri': 'https://maps.google.com/?cid=1',
      'businessId': null,
      'isRegistered': false,
    });
    expect(d.phone, '01700-000000');
    expect(d.website, 'https://shine.example');
    expect(d.typeLabel, 'Car wash');
    expect(d.rating, 4.4);
    expect(d.ratingCount, 120);
    expect(d.openNow, isTrue);
    expect(d.weekdayHours, ['Monday: 9 AM – 5 PM', 'Tuesday: Closed']);
    expect(d.photos, hasLength(1));
    expect(d.photos.single.attributions, ['Ann']);
    expect(d.googleMapsUri, 'https://maps.google.com/?cid=1');
  });

  test('a place already on Loci carries its business id', () {
    final d = PlaceDetails.fromJson({
      'name': 'Rusty Anchor',
      'coordinates': {'lat': 1, 'lng': 2},
      'businessId': 'b1',
      'isRegistered': true,
    });
    expect(d.businessId, 'b1');
  });
}
