import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/auth/data/models/user_model.dart';
import 'package:loci/features/auth/data/repositories/auth_repository.dart';

/// Domain orchestration for auth. Controllers call this — never NetworkCaller.
class AuthService {
  final AuthRepository _repository;

  AuthService(this._repository);

  /// Returns (user, token) on success.
  Future<({UserModel user, String token})> login({
    required String email,
    required String password,
  }) async {
    final body = await _repository.login(email: email, password: password);
    return _persistAuthResponse(body);
  }

  Future<({UserModel user, String token})> loginWithGoogle({
    required String idToken,
  }) async {
    final body = await _repository.loginWithGoogle(idToken: idToken);
    return _persistAuthResponse(body);
  }

  Future<({UserModel user, String token})> loginWithApple({
    required String identityToken,
    String? fullName,
  }) async {
    final body = await _repository.loginWithApple(
      identityToken: identityToken,
      fullName: fullName,
    );
    return _persistAuthResponse(body);
  }

  Future<({UserModel user, String token})> _persistAuthResponse(
    Map<String, dynamic> body,
  ) async {
    final inner = body['data'];
    if (inner is! Map) throw Exception('Invalid login response');

    final userJson = inner['user'];
    final token = (inner['accessToken'] ?? inner['token'])?.toString();
    final refreshToken = inner['refreshToken']?.toString();
    if (userJson == null || token == null || token.isEmpty) {
      throw Exception('Invalid login response');
    }

    final user = UserModel.fromJson(Map<String, dynamic>.from(userJson as Map));
    await _repository.saveUserData(
      model: user,
      token: token,
      refreshToken: refreshToken,
    );
    // Signing in within the 30-day grace period cancels a scheduled account
    // deletion (backend auth.service toAuthResponse); say so once.
    if (inner['deletionCancelled'] == true) {
      SnackbarService.success(
        'Your account deletion has been cancelled.',
        title: 'Welcome back',
      );
    }
    return (user: user, token: token);
  }

  /// Best-effort remote logout. Does not clear local session.
  Future<void> logoutRemote() async {
    try {
      await _repository.logoutRemote();
    } catch (_) {
      // Local logout must still proceed.
    }
  }

  Future<String> signup({
    required String name,
    required String email,
    required String password,
    required String zipCode,
    required String dateOfBirth,
  }) async {
    final body = await _repository.signup(
      name: name,
      email: email,
      password: password,
      zipCode: zipCode,
      dateOfBirth: dateOfBirth,
    );
    return body['message']?.toString() ?? '';
  }

  Future<
    ({UserModel? user, String? token, String? refreshToken, String message})
  >
  verifySignupOtp({required String email, required String otp}) async {
    final body = await _repository.verifySignupOtp(email: email, otp: otp);
    final message = body['message']?.toString() ?? 'OTP verified successfully';

    UserModel? user;
    String? token;
    String? refreshToken;
    final inner = body['data'];
    if (inner is Map) {
      final userJson = inner['user'];
      token = (inner['accessToken'] ?? inner['token'])?.toString();
      refreshToken = inner['refreshToken']?.toString();
      if (userJson != null && token != null && token.trim().isNotEmpty) {
        user = UserModel.fromJson(Map<String, dynamic>.from(userJson as Map));
        await _repository.saveUserData(
          model: user,
          token: token,
          refreshToken: refreshToken,
        );
      }
    }
    return (
      user: user,
      token: token,
      refreshToken: refreshToken,
      message: message,
    );
  }

  Future<String> verifyForgotOtp({
    required String email,
    required String otp,
  }) async {
    final body = await _repository.verifyForgotOtp(email: email, otp: otp);
    return body['message']?.toString() ?? 'OTP verified successfully';
  }

  Future<String> sendForgotOtp({required String email}) async {
    final body = await _repository.sendForgotOtp(email: email);
    return body['message']?.toString() ?? 'OTP sent successfully';
  }

  Future<String> resendOtp({required String email}) async {
    final body = await _repository.resendOtp(email: email);
    return body['message']?.toString() ?? 'OTP Re-sent successfully';
  }

  Future<String> resetPassword({
    required String email,
    required String newPassword,
  }) async {
    final body = await _repository.resetPassword(
      email: email,
      newPassword: newPassword,
    );
    return body['message']?.toString() ?? 'Password reset successfully';
  }

  /// Fetches the current user from `/auth/me`, persists it locally (so the
  /// refreshed role survives an app restart) and returns it.
  Future<UserModel> getMe() async {
    final body = await _repository.getMe();
    final data = body['data'];
    final userJson = data is Map ? data['user'] : null;
    if (userJson is! Map) throw Exception('User not found');
    final user = UserModel.fromJson(Map<String, dynamic>.from(userJson));
    await _repository.updateUser(user);
    return user;
  }

  Future<({UserModel? user, String? token, String? role})> loadSession() {
    return _repository.loadUserData();
  }

  Future<void> saveSession({
    required UserModel model,
    required String token,
    String? refreshToken,
  }) {
    return _repository.saveUserData(
      model: model,
      token: token,
      refreshToken: refreshToken,
    );
  }

  Future<void> updateUser(UserModel user) => _repository.updateUser(user);

  Future<void> saveRememberMe({required bool remember, String? email}) =>
      _repository.saveRememberMe(remember: remember, email: email);

  Future<({bool remember, String? email})> getRememberMe() =>
      _repository.getRememberMe();

  Future<void> clearSession() => _repository.clearUserData();
}
