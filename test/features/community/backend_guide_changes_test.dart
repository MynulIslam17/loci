import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/core/enums/rsvp_status.dart';
import 'package:loci/features/browse_business/data/models/browse_business_model.dart';
import 'package:loci/features/community/data/models/announcement_model.dart';
import 'package:loci/features/community/data/models/community_preview.dart';
import 'package:loci/features/community/domain/services/community_service.dart';
import 'package:loci/features/community/presentation/controllers/announcement_controller.dart';

class _Api implements CommunityService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AnnouncementModel _poll() => AnnouncementModel.fromJson({
  '_id': 'p1',
  'type': 'question',
  'qtype': 'poll',
  'totalVotes': 3,
  'options': [
    {
      'optionId': 'a',
      'text': 'Pizzaburg',
      'voteCount': 2,
      'businessId': 'b1',
      'isRegistered': true,
      'addedBy': {'_id': 'u1'},
    },
    {
      'optionId': 'b',
      'text': 'Shine Car Wash',
      'voteCount': 1,
      'placeId': 'ChIJ1',
      'isRegistered': false,
      'addedBy': 'u2',
    },
  ],
});

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  test('poll options keep their business / place link and adder', () {
    final o = _poll().pollOptions!;
    expect(o[0].businessId, 'b1');
    expect(o[0].placeId, isNull);
    expect(o[0].addedBy, 'u1');
    expect(o[1].placeId, 'ChIJ1');
    expect(o[1].addedBy, 'u2');
  });

  test('mention-search results: Loci business vs Google place', () {
    final loci = BrowseBusinessModel.fromMentionSearch({
      'source': 'loci',
      'isRegistered': true,
      'businessId': 'b1',
      'placeId': null,
      'name': 'Pizzaburg',
    });
    final place = BrowseBusinessModel.fromMentionSearch({
      'source': 'google',
      'isRegistered': false,
      'businessId': null,
      'placeId': 'ChIJ1',
      'name': 'Shine Car Wash',
      'location': 'Gulshan',
    });
    expect((loci.id, loci.isRegistered, loci.placeId), ('b1', true, null));
    expect((place.id, place.isRegistered, place.placeId), ('', false, 'ChIJ1'));
  });

  test('deleting an option removes its votes from the total', () {
    final c = Get.put(AnnouncementController(_Api()));
    c.announcementMap['p1'] = _poll();
    c.removePollOption('p1', 'a');
    final post = c.announcementMap['p1']!;
    expect(post.pollOptions!.map((o) => o.id), ['b']);
    expect(post.totalVotes, 1);
    expect(post.pollOptions!.single.percentage, 100);
  });

  test('deleting a post drops it from the map', () {
    final c = Get.put(AnnouncementController(_Api()));
    c.announcementMap['p1'] = _poll();
    c.removeAnnouncement('p1');
    expect(c.announcementMap.containsKey('p1'), isFalse);
  });

  test('community preview parses the documented shape', () {
    final p = CommunityPreview.fromJson({
      'id': 'c1',
      'name': 'Sunrise Yoga Studio Community',
      'business': {
        'id': 'b',
        'name': 'Sunrise Yoga Studio',
        'category': 'Wellness',
      },
      'memberCount': 3,
      'role': null,
      'qrCode': 'COMMUNITY-X',
      'recentPosts': [
        {
          'type': 'notice',
          'text': 'Hours update',
          'createdAt': '2026-06-18T11:10:53.328Z',
        },
      ],
    });
    expect(p.isMember, isFalse);
    expect(p.memberCount, 3);
    expect(p.recentPosts.single.text, 'Hours update');
    expect(p.recentPosts.single.type, 'notice');
  });

  test('RSVP status maps to the API value used by cancel', () {
    expect(RsvpStatus.fromString('not_responded'), RsvpStatus.notResponded);
  });

  test('mention search drops roads and bare addresses, keeps businesses', () {
    BrowseBusinessModel g(String name, String location) =>
        BrowseBusinessModel.fromMentionSearch({
          'isRegistered': false,
          'placeId': 'x',
          'name': name,
          'location': location,
        });
    bool drop(BrowseBusinessModel b) => CommunityService.looksLikeAddress(b);

    expect(
      drop(g('C, Block, 7 N - S Rd', 'C, Block, 7 N - S Rd, Dhaka 1212')),
      isTrue,
    );
    expect(drop(g('Q92H+8J6', 'Q92H+8J6 Dhaka')), isTrue);
    expect(
      drop(g('Extreme Car Wash', 'House T/23, Block-L Road 2, Dhaka')),
      isFalse,
    );
    expect(
      drop(g('Car wash', '315 Bir Uttam AK Khandakar Rd, Dhaka')),
      isFalse,
    );
    // Loci businesses are never filtered, even with an address-like name.
    final loci = BrowseBusinessModel.fromMentionSearch({
      'isRegistered': true,
      'businessId': 'b',
      'name': 'Block A',
      'location': 'Block A, Dhaka 1212',
    });
    expect(drop(loci), isFalse);
  });
}
