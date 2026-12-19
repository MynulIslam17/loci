import 'package:loci/core/constants/app_url.dart';
import 'package:loci/core/network/network_caller.dart';
import 'package:loci/features/profile/data/models/public_profile_model.dart';

/// The account does not exist (deleted) — distinct from a network failure.
class ProfileNotFoundException implements Exception {
  const ProfileNotFoundException();
}

class PublicProfileRepository {
  PublicProfileRepository(this._network);

  final NetworkCaller _network;

  Future<PublicProfileModel> getProfile(String userId) async {
    final res = await _network.getRequest(url: AppUrl.userProfile(userId));
    if (res.statusCode == 404) throw const ProfileNotFoundException();
    final data = res.body?['data'];
    if (!res.isSuccess || data is! Map) {
      throw Exception(res.errorMessage ?? "Couldn't load this profile");
    }
    return PublicProfileModel.fromJson(Map<String, dynamic>.from(data));
  }
}
