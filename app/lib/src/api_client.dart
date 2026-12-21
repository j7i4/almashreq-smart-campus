import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'config.dart';

/// خطأ API برسالة عربية جاهزة للعرض على المستخدم.
class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

abstract class TokenStore {
  Future<String?> readAccess();
  Future<String?> readRefresh();
  Future<void> save({required String access, required String refresh});
  Future<void> clear();
}

/// حفظ التوكنات في التخزين الآمن للنظام (Keychain / EncryptedSharedPreferences).
class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _accessKey = 'almashreq_access_token';
  static const _refreshKey = 'almashreq_refresh_token';

  @override
  Future<String?> readAccess() => _storage.read(key: _accessKey);

  @override
  Future<String?> readRefresh() => _storage.read(key: _refreshKey);

  @override
  Future<void> save({required String access, required String refresh}) async {
    await _storage.write(key: _accessKey, value: access);
    await _storage.write(key: _refreshKey, value: refresh);
  }

  @override
  Future<void> clear() async {
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
  }
}

/// للاختبارات فقط.
class MemoryTokenStore implements TokenStore {
  String? access;
  String? refresh;

  @override
  Future<String?> readAccess() async => access;

  @override
  Future<String?> readRefresh() async => refresh;

  @override
  Future<void> save({required String access, required String refresh}) async {
    this.access = access;
    this.refresh = refresh;
  }

  @override
  Future<void> clear() async {
    access = null;
    refresh = null;
  }
}

/// عميل HTTP للباكاند: يضيف التوكن، ويجدّد access token تلقائياً عند 401
/// باستخدام refresh token ثم يعيد الطلب مرة واحدة.
class ApiClient {
  ApiClient({
    http.Client? client,
    TokenStore? tokenStore,
    String? baseUrl,
    this.onSessionExpired,
  }) : _client = client ?? http.Client(),
       tokens = tokenStore ?? SecureTokenStore(),
       baseUrl = baseUrl ?? AppConfig.normalizedBaseUrl;

  final http.Client _client;
  final TokenStore tokens;
  final String baseUrl;

  /// يُستدعى عندما تنتهي الجلسة نهائياً (فشل التجديد).
  void Function()? onSessionExpired;

  Future<bool>? _refreshing;

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: query);

  Future<dynamic> get(String path, {Map<String, String>? query}) =>
      _request('GET', path, query: query);

  Future<dynamic> post(
    String path, [
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 30),
  ]) => _request('POST', path, body: body, timeout: timeout);

  Future<dynamic> delete(String path) => _request('DELETE', path);

  Future<dynamic> put(String path, Map<String, dynamic> body) =>
      _request('PUT', path, body: body);

  /// رفع ملف (استيراد CSV) بصيغة multipart.
  Future<dynamic> postFile(
    String path, {
    required String field,
    required String filename,
    required List<int> bytes,
    Map<String, String> fields = const {},
  }) async {
    Future<http.Response> send(String? access) async {
      final request = http.MultipartRequest('POST', _uri(path));
      request.fields.addAll(fields);
      if (access != null) request.headers['Authorization'] = 'Bearer $access';
      request.files.add(
        http.MultipartFile.fromBytes(field, bytes, filename: filename),
      );
      final streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 60));
      return http.Response.fromStream(streamed);
    }

    return _handle(
      () async => send(await tokens.readAccess()),
      retry: () async => send(await tokens.readAccess()),
    );
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    Duration timeout = const Duration(seconds: 30),
  }) {
    Future<http.Response> send() async {
      final access = await tokens.readAccess();
      final headers = <String, String>{
        'Content-Type': 'application/json',
        if (access != null) 'Authorization': 'Bearer $access',
      };
      final uri = _uri(path, query);
      final encoded = body == null ? null : jsonEncode(body);
      final future = switch (method) {
        'GET' => _client.get(uri, headers: headers),
        'POST' => _client.post(uri, headers: headers, body: encoded),
        'PUT' => _client.put(uri, headers: headers, body: encoded),
        'DELETE' => _client.delete(uri, headers: headers),
        _ => throw ArgumentError('طريقة غير مدعومة: $method'),
      };
      return future.timeout(timeout);
    }

    final isAuthPath =
        path.startsWith('/auth/login') ||
        path.startsWith('/auth/activate') ||
        path.startsWith('/auth/refresh');
    return _handle(send, retry: isAuthPath ? null : send);
  }

  Future<dynamic> _handle(
    Future<http.Response> Function() send, {
    Future<http.Response> Function()? retry,
  }) async {
    http.Response response;
    try {
      response = await send();
    } on SocketException {
      throw ApiException(
        'تعذّر الاتصال بالسيرفر. تأكد من الشبكة وعنوان السيرفر.',
      );
    } on TimeoutException {
      throw ApiException('انتهت مهلة الاتصال بالسيرفر. حاول مرة أخرى.');
    } on http.ClientException {
      throw ApiException(
        'تعذّر الاتصال بالسيرفر. تأكد من الشبكة وعنوان السيرفر.',
      );
    }

    if (response.statusCode == 401 && retry != null) {
      final refreshed = await _refreshTokens();
      if (refreshed) {
        try {
          response = await retry();
        } on SocketException {
          throw ApiException(
            'تعذّر الاتصال بالسيرفر. تأكد من الشبكة وعنوان السيرفر.',
          );
        } on TimeoutException {
          throw ApiException('انتهت مهلة الاتصال بالسيرفر. حاول مرة أخرى.');
        }
      }
    }

    return _decode(response);
  }

  Future<bool> _refreshTokens() {
    return _refreshing ??= () async {
      try {
        final refresh = await tokens.readRefresh();
        if (refresh == null || refresh.isEmpty) return false;
        final response = await _client
            .post(
              _uri('/auth/refresh'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'refresh_token': refresh}),
            )
            .timeout(const Duration(seconds: 30));
        if (response.statusCode != 200) {
          await tokens.clear();
          onSessionExpired?.call();
          return false;
        }
        final data =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        await tokens.save(
          access: data['access_token'] as String,
          refresh: data['refresh_token'] as String,
        );
        return true;
      } catch (_) {
        return false;
      } finally {
        _refreshing = null;
      }
    }();
  }

  dynamic _decode(http.Response response) {
    dynamic data;
    if (response.bodyBytes.isNotEmpty) {
      try {
        data = jsonDecode(utf8.decode(response.bodyBytes));
      } catch (_) {
        data = null;
      }
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return data;
    throw ApiException(
      _errorMessage(data, response.statusCode),
      statusCode: response.statusCode,
    );
  }

  String _errorMessage(dynamic data, int statusCode) {
    if (data is Map) {
      final detail = data['detail'];
      if (detail is String && detail.isNotEmpty) return detail;
      if (detail is List && detail.isNotEmpty) {
        // أخطاء تحقق Pydantic: نعرض أول رسالة بصياغة مفهومة.
        final first = detail.first;
        if (first is Map && first['msg'] is String) {
          return 'بيانات غير صحيحة: ${first['msg']}';
        }
        return 'بيانات غير صحيحة، راجع الحقول وحاول مرة أخرى.';
      }
    }
    return switch (statusCode) {
      401 => 'انتهت الجلسة، سجّل الدخول من جديد.',
      403 => 'ليست لديك صلاحية لهذا الإجراء.',
      404 => 'العنصر المطلوب غير موجود.',
      409 => 'تعارض في البيانات، حدّث الصفحة وحاول مرة أخرى.',
      >= 500 => 'خطأ في السيرفر، حاول لاحقاً.',
      _ => 'حدث خطأ غير متوقع ($statusCode).',
    };
  }
}

List<Map<String, dynamic>> asMapList(dynamic data) => [
  for (final item in (data as List? ?? []))
    Map<String, dynamic>.from(item as Map),
];

Map<String, dynamic> asMap(dynamic data) =>
    Map<String, dynamic>.from(data as Map);
