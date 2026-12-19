import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/features/chat/data/repositories/chat_repository.dart';
import 'package:loci/features/chat/domain/services/chat_service.dart';
import 'package:loci/features/chat/presentation/controllers/new_chat_controller.dart';
import 'package:loci/features/network/data/models/connection_item.dart';
import 'package:loci/features/network/data/repositories/network_repository.dart';
import 'package:loci/features/network/domain/services/network_service.dart';
import 'package:loci/features/profile/data/models/public_profile_model.dart';
import 'package:loci/features/profile/data/repositories/public_profile_repository.dart';
import 'package:loci/features/profile/presentation/controllers/user_profile_controller.dart';

NetworkCaller _network() =>
    NetworkCaller(onUnAuthorize: () {}, accessToken: () => '');

/// Answers getProfile from a script instead of the server.
class _FakeRepository extends PublicProfileRepository {
  _FakeRepository(this.answer) : super(_network());

  Future<PublicProfileModel> Function() answer;
  int calls = 0;

  @override
  Future<PublicProfileModel> getProfile(String userId) {
    calls++;
    return answer();
  }
}

const _serverUser = {
  'id': 'u1',
  'name': 'Megan Brown',
  'avatar': 'https://cdn/megan.jpg',
  'about': 'Coffee and maps.',
  'company': 'Loci',
  'createdAt': '2026-03-04T10:00:00.000Z',
  'status': 'active',
  // Private fields the server also sends today: must never be kept.
  'email': 'megan@example.com',
  'phone': '+1 555 0100',
  'dateOfBirth': '1990-01-01',
  'zipCode': '60601',
  'role': 'user',
};

void main() {
  group('PublicProfileModel', () {
    test('keeps only the public fields', () {
      final p = PublicProfileModel.fromJson(Map.of(_serverUser));
      expect(p.id, 'u1');
      expect(p.name, 'Megan Brown');
      expect(p.about, 'Coffee and maps.');
      expect(p.company, 'Loci');
      expect(p.memberSince?.year, 2026);
      expect(p.isActive, isTrue);
      // The type has nowhere to hold private data.
      final shown = '${p.id}${p.name}${p.avatar}${p.about}${p.company}';
      expect(shown, isNot(contains('megan@example.com')));
      expect(shown, isNot(contains('555')));
    });

    test('a closed (erased) account shows nothing personal', () {
      final p = PublicProfileModel.fromJson({
        ..._serverUser,
        'accountErasedAt': '2026-12-01T00:00:00.000Z',
      });
      expect(p.name, isEmpty);
      expect(p.avatar, isEmpty);
      expect(p.about, isEmpty);
      expect(p.isActive, isFalse);
    });

    test('a banned or suspended account is not active', () {
      expect(
        PublicProfileModel.fromJson({
          ..._serverUser,
          'status': 'banned',
        }).isActive,
        isFalse,
      );
      expect(
        PublicProfileModel.fromJson({
          ..._serverUser,
          'status': 'suspended',
        }).isActive,
        isFalse,
      );
    });
  });

  group('UserProfileController', () {
    setUp(() {
      Get.reset();
      Get.testMode = true;
      UserProfileController.clearCache();
      final chatService = ChatService(ChatRepository(_network()));
      Get.put<ChatService>(chatService);
    });

    tearDown(Get.reset);

    UserProfileController make(_FakeRepository repo, {String id = 'u1'}) =>
        Get.put(
          UserProfileController(
            userId: id,
            name: 'Megan',
            avatar: 'https://cdn/old.jpg',
            repository: repo,
          ),
          tag: '$id-${repo.hashCode}',
        );

    test(
      'opens with what the caller had, then fills in from the server',
      () async {
        final repo = _FakeRepository(
          () async => PublicProfileModel.fromJson(Map.of(_serverUser)),
        );
        final c = make(repo);
        // Before the request finishes: the name and photo from the post.
        expect(c.profile.value.name, 'Megan');
        expect(c.hasDetails, isFalse);

        await pumpEventQueue();
        expect(c.profile.value.name, 'Megan Brown');
        expect(c.profile.value.about, 'Coffee and maps.');
        expect(c.hasDetails, isTrue);
        expect(c.isLoading.value, isFalse);
      },
    );

    test('a deleted account shows the not-available state', () async {
      final repo = _FakeRepository(
        () async => throw const ProfileNotFoundException(),
      );
      final c = make(repo);
      await pumpEventQueue();
      expect(c.notFound.value, isTrue);
    });

    test(
      'a network failure keeps the partial profile and offers retry',
      () async {
        final repo = _FakeRepository(() async => throw Exception('offline'));
        final c = make(repo);
        await pumpEventQueue();
        expect(c.notFound.value, isFalse);
        expect(c.errorMessage.value, isNotNull);
        expect(c.profile.value.name, 'Megan');
        expect(c.hasDetails, isFalse);

        repo.answer = () async =>
            PublicProfileModel.fromJson(Map.of(_serverUser));
        await c.load();
        expect(c.errorMessage.value, isNull);
        expect(c.profile.value.name, 'Megan Brown');
      },
    );

    test('reopening shows the cached profile at once', () async {
      final first = _FakeRepository(
        () async => PublicProfileModel.fromJson(Map.of(_serverUser)),
      );
      make(first);
      await pumpEventQueue();

      final second = _FakeRepository(
        () => Future.delayed(
          const Duration(seconds: 5),
          () => PublicProfileModel.fromJson(Map.of(_serverUser)),
        ),
      );
      final c = make(second);
      // No waiting: the earlier visit is shown while it refreshes.
      expect(c.profile.value.about, 'Coffee and maps.');
      expect(c.hasDetails, isTrue);
    });

    test('only a connection can be messaged', () async {
      final chats = NewChatController(
        NetworkService(NetworkRepository(_network())),
        Get.find<ChatService>(),
      );
      Get.put<NewChatController>(chats);
      final c = make(
        _FakeRepository(
          () async => PublicProfileModel.fromJson(Map.of(_serverUser)),
        ),
      );
      await pumpEventQueue();
      expect(c.isConnected, isFalse);

      chats.connections.add(
        ConnectionModel(
          id: 'conn1',
          userId: 'u1',
          name: 'Megan Brown',
          email: '',
          phone: '',
          avatar: '',
          organization: '',
          connectedAt: '',
        ),
      );
      expect(c.isConnected, isTrue);
    });

    test('firstName falls back politely', () {
      final c = make(
        _FakeRepository(() async => throw Exception('x')),
        id: 'u2',
      );
      expect(c.firstName, 'Megan');
      c.profile.value = const PublicProfileModel(id: 'u2', name: '');
      expect(c.firstName, 'this member');
    });
  });
}
