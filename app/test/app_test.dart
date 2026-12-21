import 'dart:convert';

import 'package:almashreq_app/main.dart';
import 'package:almashreq_app/src/api_client.dart';
import 'package:almashreq_app/src/auth_controller.dart';
import 'package:almashreq_app/src/models.dart';
import 'package:almashreq_app/src/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('النماذج', () {
    test('تحليل مستخدم وطالب مالية', () {
      final user = AppUser.fromJson({
        'id': 'u1',
        'university_id': 'STU001',
        'email': 's@almashreq.edu.iq',
        'full_name': 'طالب تجريبي',
        'role': 'student',
        'stage': 1,
        'section': 'A',
        'is_active': true,
      });
      expect(user.role, UserRole.student);
      expect(roleLabel(user.role), 'طالب');

      final finance = FinanceStudent.fromJson({
        'id': 'u1',
        'university_id': 'STU001',
        'email': 's@almashreq.edu.iq',
        'full_name': 'طالب تجريبي',
        'role': 'student',
        'plans_count': 1,
        'total_amount': '3000000.00',
        'paid_total': '500000.0',
        'remaining': '2500000.0',
      });
      expect(finance.remaining, 2500000);
    });

    test('تحليل خطة أقساط مع دفعة ووصول', () {
      final plan = TuitionPlan.fromJson({
        'id': 'p1',
        'student_id': 'u1',
        'semester_id': 's1',
        'total_amount': '1000000.00',
        'currency': 'IQD',
        'status': 'active',
        'paid_total': '500000.0',
        'remaining': '500000.0',
        'installments': [
          {
            'id': 'i1',
            'sequence': 1,
            'amount': '500000.00',
            'due_date': '2026-10-15',
            'status': 'paid',
            'payment_id': 'pay1',
            'receipt_number': 'RCPT-2026-000001',
          },
          {
            'id': 'i2',
            'sequence': 2,
            'amount': '500000.00',
            'due_date': '2026-11-15',
            'status': 'pending',
            'payment_id': null,
            'receipt_number': null,
          },
        ],
        'receipts': [
          {
            'receipt_number': 'RCPT-2026-000001',
            'amount': '500000.00',
            'issued_at': null,
          },
        ],
      });
      expect(plan.installments.first.isPaid, isTrue);
      expect(plan.installments.first.paymentId, 'pay1');
      expect(plan.nextDue?.sequence, 2);
      expect(plan.receipts.single.number, 'RCPT-2026-000001');
    });

    test('تنسيق المبالغ والأوقات', () {
      expect(formatMoney(3000000), '3,000,000 د.ع');
      expect(formatMoney(500000), '500,000 د.ع');
      expect(formatTime('09:00:00'), '9:00 ص');
      expect(formatTime('13:30:00'), '1:30 م');
      expect(dayNames[0], 'الأحد');
    });
  });

  group('عميل API', () {
    test('يجدد التوكن عند 401 ويعيد الطلب', () async {
      final store = MemoryTokenStore()
        ..access = 'old-access'
        ..refresh = 'refresh-token';
      var meCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/refresh') {
          return http.Response(
            jsonEncode({
              'access_token': 'new-access',
              'refresh_token': 'new-refresh',
              'token_type': 'bearer',
              'user': {'id': 'u1', 'role': 'student'},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        meCalls++;
        if (request.headers['Authorization'] == 'Bearer new-access') {
          return http.Response(
            jsonEncode({'id': 'u1', 'role': 'student'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'detail': 'انتهت الجلسة'}),
          401,
          headers: {'content-type': 'application/json'},
        );
      });
      final api = ApiClient(
        client: client,
        tokenStore: store,
        baseUrl: 'http://test.local',
      );
      final data = await api.get('/auth/me');
      expect(asMap(data)['id'], 'u1');
      expect(meCalls, 2);
      expect(store.access, 'new-access');
      expect(store.refresh, 'new-refresh');
    });

    test('رسالة خطأ عربية من detail', () async {
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode({'detail': 'الرقم الجامعي أو كلمة المرور غير صحيحة'}),
          401,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );
      final api = ApiClient(
        client: client,
        tokenStore: MemoryTokenStore(),
        baseUrl: 'http://test.local',
      );
      expect(
        () => api.post('/auth/login', {'identifier': 'x', 'password': 'y'}),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('غير صحيحة'),
          ),
        ),
      );
    });
  });

  group('مساعد الذكاء الاصطناعي', () {
    test('تحليل ملف واستشهاد وسؤال مراجعة وحالة محلية', () {
      final status = AiStatus.fromJson({
        'available': true,
        'provider': 'local',
        'mode': 'local-extractive',
        'message': 'وضع محلي',
        'model': 'local-hashing-v1',
      });
      expect(status.isLocal, isTrue);

      final doc = AiDocument.fromJson({
        'id': 'd1',
        'title': 'تعلم الآلة',
        'original_filename': 'ml.pdf',
        'extension': 'pdf',
        'size_bytes': 2048,
        'visibility': 'offering',
        'status': 'ready',
        'chunk_count': 4,
        'course_title': 'مقدمة في الذكاء الاصطناعي',
        'section': 'A',
        'page_count': 10,
      });
      expect(doc.isReady, isTrue);
      expect(doc.statusLabel, 'جاهز');

      final message = AiChatMessage.fromJson({
        'role': 'assistant',
        'content': 'التعلم الموجه يعتمد على بيانات موسومة [1].',
        'citations': [
          {
            'index': 1,
            'document_id': 'd1',
            'title': 'تعلم الآلة',
            'original_filename': 'ml.pdf',
            'page_number': 3,
            'excerpt': 'بيانات موسومة',
          },
        ],
      });
      expect(message.citations.single.pageNumber, 3);

      final question = AiQuizQuestion.fromJson({
        'question': 'أكمل: التعلم ____ يعتمد على بيانات موسومة',
        'options': ['الموجه', 'العشوائي', 'البصري', 'الصوتي'],
        'answer_index': 0,
        'explanation': 'التعلم الموجه',
        'page_number': 3,
      });
      expect(question.options[question.answerIndex], 'الموجه');
    });

    test('حذف ملف عبر API', () async {
      String? method;
      String? path;
      final client = MockClient((request) async {
        method = request.method;
        path = request.url.path;
        return http.Response('', 204);
      });
      final api = ApiClient(
        client: client,
        tokenStore: MemoryTokenStore()..access = 'token',
        baseUrl: 'http://test.local',
      );
      await api.delete('/ai/documents/d1');
      expect(method, 'DELETE');
      expect(path, '/ai/documents/d1');
    });
  });

  testWidgets('شاشة الدخول عربية مع تبويب التفعيل', (tester) async {
    final api = ApiClient(
      client: MockClient((_) async => http.Response('{}', 200)),
      tokenStore: MemoryTokenStore(),
      baseUrl: 'http://test.local',
    );
    await tester.pumpWidget(AlMashreqApp(auth: AuthController(api)));
    await tester.pumpAndSettle();

    expect(find.text('تطبيق جامعة المشرق الذكي'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(find.text('تفعيل حساب'), findsOneWidget);
    expect(find.text('الرقم الجامعي أو البريد الجامعي'), findsOneWidget);
    final direction = Directionality.of(
      tester.element(find.text('تطبيق جامعة المشرق الذكي')),
    );
    expect(direction, TextDirection.rtl);
  });
}
