import 'dart:io';

import 'package:loci/features/profile/data/models/profile_state.dart';
import 'package:loci/features/profile/data/repositories/profile_repository.dart';

/// Domain orchestration for profile. Controllers call this — never NetworkCaller.
class ProfileService {
  final ProfileRepository _repository;

  ProfileService(this._repository);

  Future<({Map<String, dynamic> user, ProfileStats? stats})>
  getMyProfile() async {
    final body = await _repository.getMyProfile();
    final data = body['data'];
    final user = data?['user'];
    if (user is! Map) {
      throw Exception('User not found');
    }
    final userMap = Map<String, dynamic>.from(user);
    final statsJson = userMap['stats'];
    ProfileStats? stats;
    if (statsJson is Map<String, dynamic>) {
      stats = ProfileStats.fromJson(statsJson);
    }
    return (user: userMap, stats: stats);
  }

  Future<String> updateName(String name) async {
    final body = await _repository.updateProfile({'name': name});
    return body['message']?.toString() ?? 'Updated successfully';
  }

  Future<void> updateAbout(String about) async {
    await _repository.updateProfile({'about': about});
  }

  Future<String?> updateAvatar(File file) async {
    final body = await _repository.updateAvatar(file);
    return _avatarFromResponse(body);
  }

  String? _avatarFromResponse(Map<String, dynamic> body) {
    final data = body['data'];
    if (data is Map) {
      final direct = data['avatar']?.toString();
      if (direct != null && direct.isNotEmpty) return direct;
      final user = data['user'];
      if (user is Map) {
        final nested = user['avatar']?.toString();
        if (nested != null && nested.isNotEmpty) return nested;
      }
    }
    return body['avatar']?.toString();
  }

  Future<String> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final body = await _repository.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
      confirmPassword: confirmPassword,
    );
    return body['message']?.toString() ?? 'Password changed successfully';
  }

  Future<AccountDeletionRequest> requestAccountDeletion({
    String? reason,
    String? feedback,
  }) async {
    final body = await _repository.requestAccountDeletion(
      reason: reason,
      feedback: feedback,
    );
    final data = body['data'];
    return AccountDeletionRequest.fromJson(
      data is Map ? Map<String, dynamic>.from(data) : const {},
    );
  }

  /// Returns the date the account will be deleted.
  Future<DateTime?> confirmAccountDeletion(String code) async {
    final body = await _repository.confirmAccountDeletion(code);
    final data = body['data'];
    return data is Map
        ? DateTime.tryParse(data['deletionDate']?.toString() ?? '')?.toLocal()
        : null;
  }
}

/// What `POST /users/me/delete` answered.
class AccountDeletionRequest {
  const AccountDeletionRequest({
    required this.email,
    this.gracePeriodDays = 30,
    this.storeProvider,
  });

  /// Where the code was sent.
  final String email;
  final int gracePeriodDays;

  /// `apple` or `google` when a store subscription keeps renewing: deleting
  /// the account doesn't stop it.
  final String? storeProvider;

  factory AccountDeletionRequest.fromJson(Map<String, dynamic> json) {
    final store = json['storeSubscription'];
    return AccountDeletionRequest(
      email: json['email']?.toString() ?? '',
      gracePeriodDays: (json['gracePeriodDays'] as num?)?.toInt() ?? 30,
      storeProvider: store is Map ? store['provider']?.toString() : null,
    );
  }
}
