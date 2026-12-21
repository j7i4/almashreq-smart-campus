import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'models.dart';

/// حالة الجلسة: استعادة، دخول، تفعيل، خروج، تغيير كلمة مرور.
class AuthController extends ChangeNotifier {
  AuthController(this.api) {
    api.onSessionExpired = () {
      _user = null;
      notifyListeners();
    };
  }

  final ApiClient api;

  AppUser? _user;
  bool _restoring = true;

  AppUser? get user => _user;
  bool get isLoggedIn => _user != null;
  bool get restoring => _restoring;

  /// عند بدء التطبيق: إن وُجد توكن محفوظ نتحقق منه عبر /auth/me
  /// (وعميل الـ API يجدّده تلقائياً إن انتهى).
  Future<void> restore() async {
    try {
      final access = await api.tokens.readAccess();
      final refresh = await api.tokens.readRefresh();
      if (access == null && refresh == null) return;
      final data = await api.get('/auth/me');
      _user = AppUser.fromJson(asMap(data));
    } catch (_) {
      await api.tokens.clear();
      _user = null;
    } finally {
      _restoring = false;
      notifyListeners();
    }
  }

  Future<void> login(String identifier, String password) async {
    final data = await api.post('/auth/login', {
      'identifier': identifier.trim(),
      'password': password,
    });
    await _acceptTokens(asMap(data));
  }

  Future<void> activate(
    String universityId,
    String code,
    String newPassword,
  ) async {
    final data = await api.post('/auth/activate', {
      'university_id': universityId.trim(),
      'activation_code': code.trim(),
      'new_password': newPassword,
    });
    await _acceptTokens(asMap(data));
  }

  Future<void> changePassword(String current, String next) async {
    final data = await api.post('/auth/change-password', {
      'current_password': current,
      'new_password': next,
    });
    await _acceptTokens(asMap(data));
  }

  Future<void> logout() async {
    await api.tokens.clear();
    _user = null;
    notifyListeners();
  }

  Future<void> _acceptTokens(Map<String, dynamic> data) async {
    await api.tokens.save(
      access: data['access_token'] as String,
      refresh: data['refresh_token'] as String,
    );
    _user = AppUser.fromJson(asMap(data['user']));
    _restoring = false;
    notifyListeners();
  }
}
