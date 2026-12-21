import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../api_client.dart';
import '../auth_controller.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'ai_screen.dart';
import 'announcements_screen.dart';

/// بوابة الطالب: رئيسية، جدول، درجات، إعلانات، أقساط، مساعد ذكي، حضور.
class StudentShell extends StatefulWidget {
  const StudentShell({super.key, required this.auth});
  final AuthController auth;

  @override
  State<StudentShell> createState() => _StudentShellState();
}

class _StudentShellState extends State<StudentShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final api = widget.auth.api;
    final pages = <Widget>[
      _StudentHome(
        auth: widget.auth,
        onOpenTab: (i) => setState(() => _index = i),
      ),
      _ScheduleTab(api: api),
      _GradesTab(api: api),
      AnnouncementsList(api: api),
      _TuitionTab(api: api),
      AiAssistantScreen(api: api, isLecturer: false),
      _AttendanceTab(api: api),
    ];
    const titles = [
      'الرئيسية',
      'الجدول الدراسي',
      'الدرجات',
      'الإعلانات',
      'الأقساط',
      'المساعد',
      'الحضور',
    ];
    return Scaffold(
      body: Column(
        children: [
          UserHeader(auth: widget.auth),
          Expanded(
            child: IndexedStack(index: _index, children: pages),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (var i = 0; i < titles.length; i++)
            NavigationDestination(
              icon: Icon(
                [
                  Icons.home_outlined,
                  Icons.calendar_month_outlined,
                  Icons.grading_outlined,
                  Icons.campaign_outlined,
                  Icons.payments_outlined,
                  Icons.psychology_outlined,
                  Icons.qr_code_scanner_outlined,
                ][i],
              ),
              selectedIcon: Icon(
                [
                  Icons.home,
                  Icons.calendar_month,
                  Icons.grading,
                  Icons.campaign,
                  Icons.payments,
                  Icons.psychology,
                  Icons.qr_code_scanner,
                ][i],
              ),
              label: titles[i],
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// الرئيسية
// ---------------------------------------------------------------------------

class _HomeData {
  _HomeData(this.schedule, this.attendance, this.tuition, this.announcements);
  final List<ScheduleItem> schedule;
  final List<AttendanceSummary> attendance;
  final List<TuitionPlan> tuition;
  final List<Announcement> announcements;
}

class _StudentHome extends StatelessWidget {
  const _StudentHome({required this.auth, required this.onOpenTab});
  final AuthController auth;
  final void Function(int) onOpenTab;

  Future<_HomeData> _load() async {
    final api = auth.api;
    final results = await Future.wait([
      api.get('/student/schedule'),
      api.get('/student/attendance-summary'),
      api.get('/student/tuition'),
      api.get('/announcements'),
    ]);
    return _HomeData(
      [for (final m in asMapList(results[0])) ScheduleItem.fromJson(m)],
      [for (final m in asMapList(results[1])) AttendanceSummary.fromJson(m)],
      [for (final m in asMapList(results[2])) TuitionPlan.fromJson(m)],
      [for (final m in asMapList(results[3])) Announcement.fromJson(m)],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<_HomeData>(
      load: _load,
      builder: (context, data, refresh) {
        final today = data.schedule
            .where((s) => s.dayOfWeek == todayDayOfWeek())
            .toList();
        final totalSessions = data.attendance.fold<int>(
          0,
          (sum, a) => sum + a.totalSessions,
        );
        final attended = data.attendance.fold<int>(
          0,
          (sum, a) => sum + a.attendedSessions,
        );
        final overall = totalSessions == 0
            ? 100.0
            : attended / totalSessions * 100;
        final nextInstallment = data.tuition.isEmpty
            ? null
            : data.tuition.first.nextDue;
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
          children: [
            Row(
              children: [
                Expanded(
                  child: _StatCard(
                    icon: Icons.fact_check_outlined,
                    title: 'نسبة الحضور',
                    value: '${overall.toStringAsFixed(0)}%',
                    subtitle: totalSessions == 0
                        ? 'لا جلسات بعد'
                        : 'حضرت $attended من $totalSessions جلسة',
                    color: overall >= 90
                        ? AppColors.success
                        : overall >= 85
                        ? AppColors.warning
                        : AppColors.danger,
                    onTap: () => onOpenTab(6),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _StatCard(
                    icon: Icons.payments_outlined,
                    title: 'القسط القادم',
                    value: nextInstallment == null
                        ? 'مسدد بالكامل'
                        : formatMoney(nextInstallment.amount),
                    subtitle: nextInstallment == null
                        ? 'لا دفعات متبقية'
                        : 'الاستحقاق ${formatDate(nextInstallment.dueDate)}',
                    color: nextInstallment != null && nextInstallment.isOverdue
                        ? AppColors.danger
                        : AppColors.navy,
                    onTap: () => onOpenTab(4),
                  ),
                ),
              ],
            ),
            const SectionTitle('محاضرات اليوم'),
            if (today.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('لا محاضرات مجدولة اليوم.'),
                ),
              )
            else
              for (final item in today) ScheduleCard(item: item),
            SectionTitle(
              'آخر الإعلانات',
              trailing: TextButton(
                onPressed: () => onOpenTab(3),
                child: const Text('الكل'),
              ),
            ),
            if (data.announcements.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('لا إعلانات حالياً.'),
                ),
              )
            else
              for (final a in data.announcements.take(3))
                AnnouncementCard(announcement: a),
          ],
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 28),
              const SizedBox(height: 8),
              Text(
                title,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ScheduleCard extends StatelessWidget {
  const ScheduleCard({super.key, required this.item, this.showDay = false});
  final ScheduleItem item;
  final bool showDay;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.offering.courseTitle,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                StatusChip(
                  label: item.offering.courseCode,
                  color: AppColors.navy,
                ),
              ],
            ),
            const SizedBox(height: 8),
            InfoRow(
              icon: Icons.schedule_outlined,
              label: 'الوقت',
              value:
                  '${showDay ? '${dayNames[item.dayOfWeek]} • ' : ''}${formatTime(item.startTime)} — ${formatTime(item.endTime)}',
            ),
            InfoRow(
              icon: Icons.meeting_room_outlined,
              label: 'القاعة',
              value: item.room,
            ),
            InfoRow(
              icon: Icons.person_outline,
              label: 'التدريسي',
              value: item.offering.lecturerName,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// الجدول
// ---------------------------------------------------------------------------

class _ScheduleTab extends StatelessWidget {
  const _ScheduleTab({required this.api});
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<ScheduleItem>>(
      load: () async => [
        for (final m in asMapList(await api.get('/student/schedule')))
          ScheduleItem.fromJson(m),
      ],
      isEmpty: (list) => list.isEmpty,
      emptyMessage:
          'لا جدول منشور بعد. راجع إدارة القسم إن كنت مسجلاً في مواد.',
      builder: (context, list, refresh) {
        final byDay = <int, List<ScheduleItem>>{};
        for (final item in list) {
          byDay.putIfAbsent(item.dayOfWeek, () => []).add(item);
        }
        final days = byDay.keys.toList()..sort();
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
          children: [
            for (final day in days) ...[
              SectionTitle(
                dayNames[day],
                trailing: day == todayDayOfWeek()
                    ? const StatusChip(label: 'اليوم', color: AppColors.success)
                    : null,
              ),
              for (final item in byDay[day]!) ScheduleCard(item: item),
            ],
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// الدرجات
// ---------------------------------------------------------------------------

class _GradesTab extends StatelessWidget {
  const _GradesTab({required this.api});
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<GradeItem>>(
      load: () async => [
        for (final m in asMapList(await api.get('/student/grades')))
          GradeItem.fromJson(m),
      ],
      isEmpty: (list) => list.isEmpty,
      emptyMessage: 'لا درجات منشورة بعد.',
      builder: (context, list, refresh) {
        final byOffering = <String, List<GradeItem>>{};
        for (final g in list) {
          byOffering.putIfAbsent(g.offering.id, () => []).add(g);
        }
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
          children: [
            for (final grades in byOffering.values)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              grades.first.offering.courseTitle,
                              style: const TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          StatusChip(
                            label: grades.first.offering.courseCode,
                            color: AppColors.navy,
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      for (final g in grades)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(child: Text(g.label)),
                              Text(
                                '${formatScore(g.score)} / ${formatScore(g.maxScore)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// الأقساط
// ---------------------------------------------------------------------------

class _TuitionTab extends StatelessWidget {
  const _TuitionTab({required this.api});
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<TuitionPlan>>(
      load: () async => [
        for (final m in asMapList(await api.get('/student/tuition')))
          TuitionPlan.fromJson(m),
      ],
      isEmpty: (list) => list.isEmpty,
      emptyMessage: 'لا خطة أقساط مسجلة لك بعد. راجع قسم الحسابات.',
      builder: (context, list, refresh) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
        children: [for (final plan in list) TuitionPlanCard(plan: plan)],
      ),
    );
  }
}

/// بطاقة خطة أقساط — تُستخدم للطالب ولقسم الحسابات (مع أزرار إجراء اختيارية).
class TuitionPlanCard extends StatelessWidget {
  const TuitionPlanCard({
    super.key,
    required this.plan,
    this.onConfirm,
    this.onReverse,
  });

  final TuitionPlan plan;
  final void Function(Installment)? onConfirm;
  final void Function(Installment)? onReverse;

  @override
  Widget build(BuildContext context) {
    final progress = plan.totalAmount == 0
        ? 0.0
        : (plan.paidTotal / plan.totalAmount).clamp(0, 1);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.payments_outlined, color: AppColors.navy),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'خطة الأقساط',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                StatusChip(
                  label: plan.remaining <= 0 ? 'مسدد بالكامل' : 'قيد التسديد',
                  color: plan.remaining <= 0
                      ? AppColors.success
                      : AppColors.warning,
                ),
              ],
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: progress.toDouble(),
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
              color: AppColors.success,
              backgroundColor: const Color(0xFFE2E8F0),
            ),
            const SizedBox(height: 10),
            InfoRow(
              icon: Icons.receipt_long_outlined,
              label: 'القسط الكلي',
              value: formatMoney(plan.totalAmount, plan.currency),
            ),
            InfoRow(
              icon: Icons.check_circle_outline,
              label: 'المسدد',
              value: formatMoney(plan.paidTotal, plan.currency),
            ),
            InfoRow(
              icon: Icons.hourglass_bottom_outlined,
              label: 'المتبقي',
              value: formatMoney(plan.remaining, plan.currency),
            ),
            const Divider(height: 28),
            for (final inst in plan.installments)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      inst.isPaid
                          ? Icons.check_circle
                          : inst.isOverdue
                          ? Icons.error_outline
                          : Icons.schedule_outlined,
                      color: inst.isPaid
                          ? AppColors.success
                          : inst.isOverdue
                          ? AppColors.danger
                          : Colors.grey.shade500,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'الدفعة ${inst.sequence} — ${formatMoney(inst.amount, plan.currency)}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            inst.isPaid
                                ? 'مسددة${inst.receiptNumber != null ? ' • وصل ${inst.receiptNumber}' : ''}'
                                : 'الاستحقاق ${formatDate(inst.dueDate)}${inst.isOverdue ? ' • متأخرة' : ''}',
                            style: TextStyle(
                              color: inst.isOverdue && !inst.isPaid
                                  ? AppColors.danger
                                  : Colors.grey.shade600,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!inst.isPaid && onConfirm != null)
                      FilledButton.tonal(
                        onPressed: () => onConfirm!(inst),
                        child: const Text('تأكيد الدفع'),
                      ),
                    if (inst.isPaid &&
                        inst.paymentId != null &&
                        onReverse != null)
                      TextButton(
                        onPressed: () => onReverse!(inst),
                        child: const Text(
                          'تراجع',
                          style: TextStyle(color: AppColors.danger),
                        ),
                      ),
                  ],
                ),
              ),
            if (plan.receipts.isNotEmpty) ...[
              const Divider(height: 28),
              const Text(
                'الوصولات الصادرة',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              for (final r in plan.receipts)
                InfoRow(
                  icon: Icons.receipt_outlined,
                  label: r.number,
                  value:
                      '${formatMoney(r.amount, plan.currency)} • ${formatDate(r.issuedAt)}',
                ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// الحضور: نسبة + مسح QR
// ---------------------------------------------------------------------------

class _AttendanceTab extends StatelessWidget {
  const _AttendanceTab({required this.api});
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<AttendanceSummary>>(
      load: () async => [
        for (final m in asMapList(await api.get('/student/attendance-summary')))
          AttendanceSummary.fromJson(m),
      ],
      builder: (context, list, refresh) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
        children: [
          FilledButton.icon(
            onPressed: () async {
              final done = await Navigator.push<bool>(
                context,
                MaterialPageRoute(builder: (_) => QrScanScreen(api: api)),
              );
              if (done == true) await refresh();
            },
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('مسح رمز حضور المحاضرة'),
          ),
          const SizedBox(height: 8),
          const SectionTitle('نسبة الحضور حسب المادة'),
          if (list.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(18),
                child: Text('لست مسجلاً في مواد بعد.'),
              ),
            ),
          for (final a in list)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            a.offering.courseTitle,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        StatusChip(
                          label: '${a.percentage.toStringAsFixed(0)}%',
                          color: a.percentage >= 90 || a.totalSessions == 0
                              ? AppColors.success
                              : a.percentage >= 85
                              ? AppColors.warning
                              : AppColors.danger,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                      value: a.totalSessions == 0 ? 0 : a.percentage / 100,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(8),
                      color: a.percentage >= 90 || a.totalSessions == 0
                          ? AppColors.success
                          : a.percentage >= 85
                          ? AppColors.warning
                          : AppColors.danger,
                      backgroundColor: const Color(0xFFE2E8F0),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      a.totalSessions == 0
                          ? 'لا جلسات حضور بعد'
                          : 'حضرت ${a.attendedSessions} من ${a.totalSessions} جلسة • غياب ${a.missedSessions}',
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 13,
                      ),
                    ),
                    if (a.totalSessions > 0 && a.percentage < 90)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          'تنبيه: اقتربت من حد الغياب المسموح (10%).',
                          style: TextStyle(
                            color: AppColors.danger,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// مسح QR الحضور بالكاميرا مع إرسال الموقع، وإدخال يدوي كبديل.
class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _busy = false;
  String? _status;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<Position?> _position() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _submit(String token) async {
    if (_busy || token.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _status = 'جارٍ التحقق من الموقع وتسجيل الحضور...';
    });
    try {
      final position = await _position();
      await widget.api.post('/attendance/scan', {
        'qr_token': token.trim(),
        if (position != null) 'latitude': position.latitude,
        if (position != null) 'longitude': position.longitude,
      });
      if (!mounted) return;
      showSnack(context, 'تم تسجيل حضورك بنجاح');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = e is ApiException ? e.message : 'حدث خطأ، حاول مرة أخرى.';
      });
      await _controller.start();
    }
  }

  Future<void> _manualEntry() async {
    final controller = TextEditingController();
    final token = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إدخال رمز الحضور يدوياً'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'رمز QR',
            hintText: 'الصق الرمز هنا',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('تسجيل الحضور'),
          ),
        ],
      ),
    );
    if (token != null) await _submit(token);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('مسح رمز الحضور')),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: (capture) {
                    final code = capture.barcodes.firstOrNull?.rawValue;
                    if (code != null && !_busy) {
                      _controller.stop();
                      _submit(code);
                    }
                  },
                  errorBuilder: (context, error) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.no_photography_outlined,
                            size: 56,
                            color: AppColors.danger,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'تعذّر فتح الكاميرا. امنح إذن الكاميرا من إعدادات الجهاز، أو أدخل الرمز يدوياً.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: _manualEntry,
                            child: const Text('إدخال يدوي'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Container(
                    width: 250,
                    height: 250,
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.gold, width: 3),
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Text(
                  _status ?? 'وجّه الكاميرا نحو رمز QR على شاشة التدريسي. الرمز يتجدد كل 15 ثانية.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _status == null
                        ? Colors.grey.shade700
                        : AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                if (_busy)
                  const CircularProgressIndicator(color: AppColors.navy)
                else
                  OutlinedButton.icon(
                    onPressed: _manualEntry,
                    icon: const Icon(Icons.keyboard_outlined),
                    label: const Text('إدخال الرمز يدوياً'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
