/// إعدادات التطبيق.
///
/// عنوان الـ API يُضبط وقت البناء/التشغيل:
/// `flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8000`
/// القيمة الافتراضية تناسب محاكي أندرويد (10.0.2.2 = جهاز التطوير).
class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );

  static String get normalizedBaseUrl => apiBaseUrl.endsWith('/')
      ? apiBaseUrl.substring(0, apiBaseUrl.length - 1)
      : apiBaseUrl;
}
