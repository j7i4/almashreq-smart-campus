import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../api_client.dart';
import '../auth_controller.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'ai_screen.dart';
import 'announcements_screen.dart';

/// بوابة التدريسي: مواده، إعلاناته، مساعد ذكي، وفتح جلسات الحضور من داخل المادة.
class LecturerShell extends StatefulWidget {
  const LecturerShell({super.key, required this.auth});
  final AuthController auth;

  @override
  State<LecturerShell> createState() => _LecturerShellState();
}

class _LecturerShellState extends State<LecturerShell> {
  int _index = 0;
  final _announcementsKey = GlobalKey<AsyncBodyState<List<Announcement>>>();

  @override
  Widget build(BuildContext context) {
    final api = widget.auth.api;
    return Scaffold(
      body: Column(
        children: [
          UserHeader(auth: widget.auth),
          Expanded(
            child: IndexedStack(
              index: _index,
              children: [
                _OfferingsTab(api: api),
                AnnouncementsList(key: _announcementsKey, api: api),
                AiAssistantScreen(api: api, isLecturer: true),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: _index == 1
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.navy,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.campaign_outlined),
              label: const Text('نشر إعلان'),
              onPressed: () async {
                List<Offering> offerings = const [];
                try {
                  offerings = [
                    for (final m in asMapList(
                      await api.get('/lecturer/offerings'),
                    ))
                      Offering.fromJson(m),
                  ];
                } catch (_) {}
                if (!context.mounted) return;
                final created = await showCreateAnnouncementDialog(
                  context,
                  api,
                  offerings: offerings,
                );
                if (created) {
                  await _announcementsKey.currentState?.refresh();
                  if (context.mounted) showSnack(context, 'تم نشر الإعلان');
                }
              },
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: 'موادي',
          ),
          NavigationDestination(
            icon: Icon(Icons.campaign_outlined),
            selectedIcon: Icon(Icons.campaign),
            label: 'الإعلانات',
          ),
          NavigationDestination(
            icon: Icon(Icons.psychology_outlined),
            selectedIcon: Icon(Icons.psychology),
            label: 'المساعد',
          ),
        ],
      ),
    );
  }
}

class _OfferingsTab extends StatelessWidget {
  const _OfferingsTab({required this.api});
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<Offering>>(
      load: () async => [
        for (final m in asMapList(await api.get('/lecturer/offerings')))
          Offering.fromJson(m),
      ],
      isEmpty: (list) => list.isEmpty,
      emptyMessage: 'لا مواد مسندة إليك بعد. راجع إدارة القسم.',
      builder: (context, list, refresh) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
        children: [
          const SectionTitle('المواد المسندة إليّ'),
          for (final offering in list)
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.all(16),
                leading: const CircleAvatar(
                  backgroundColor: AppColors.navy,
                  child: Icon(Icons.menu_book_outlined, color: Colors.white),
                ),
                title: Text(
                  offering.courseTitle,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16.5,
                  ),
                ),
                subtitle: Text(
                  '${offering.courseCode} • المرحلة ${offering.stage} • شعبة ${offering.section}',
                ),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        OfferingDetailScreen(api: api, offering: offering),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// تفاصيل شعبة: الطلبة والدرجات، وفتح جلسة حضور.
class OfferingDetailScreen extends StatefulWidget {
  const OfferingDetailScreen({
    super.key,
    required this.api,
    required this.offering,
  });
  final ApiClient api;
  final Offering offering;

  @override
  State<OfferingDetailScreen> createState() => _OfferingDetailScreenState();
}

class _OfferingDetailScreenState extends State<OfferingDetailScreen> {
  String _assessment = 'coursework';

  Future<({List<AppUser> students, List<LecturerGrade> grades})> _load() async {
    final results = await Future.wait([
      widget.api.get('/lecturer/offerings/${widget.offering.id}/students'),
      widget.api.get('/lecturer/offerings/${widget.offering.id}/grades'),
    ]);
    return (
      students: [
        for (final m in asMapList(results[0]))
          AppUser.fromJson(Map<String, dynamic>.from(m['student'] as Map)),
      ],
      grades: [
        for (final m in asMapList(results[1])) LecturerGrade.fromJson(m),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final offering = widget.offering;
    return Scaffold(
      appBar: AppBar(title: Text(offering.courseTitle)),
      body: AsyncBody(
        load: _load,
        builder: (context, data, refresh) {
          final gradesByStudent = <String, LecturerGrade>{
            for (final g in data.grades)
              if (g.assessmentType == _assessment) g.studentId: g,
          };
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InfoRow(
                        icon: Icons.tag_outlined,
                        label: 'رمز المادة',
                        value: offering.courseCode,
                      ),
                      InfoRow(
                        icon: Icons.groups_outlined,
                        label: 'الشعبة',
                        value:
                            '${offering.section} — المرحلة ${offering.stage}',
                      ),
                      InfoRow(
                        icon: Icons.people_outline,
                        label: 'الطلبة المسجلون',
                        value: '${data.students.length}',
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        icon: const Icon(Icons.qr_code_2_outlined),
                        label: const Text('فتح جلسة حضور QR'),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => AttendanceSessionScreen(
                              api: widget.api,
                              offering: offering,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SectionTitle('الدرجات'),
              Wrap(
                spacing: 8,
                children: [
                  for (final entry in assessmentLabels.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: _assessment == entry.key,
                      onSelected: (_) =>
                          setState(() => _assessment = entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (data.students.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(18),
                    child: Text('لا طلبة مسجلين في هذه الشعبة بعد.'),
                  ),
                ),
              for (final student in data.students)
                _GradeRow(
                  key: ValueKey('${student.id}-$_assessment'),
                  api: widget.api,
                  offering: offering,
                  student: student,
                  assessment: _assessment,
                  existing: gradesByStudent[student.id],
                  onSaved: refresh,
                ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(Icons.publish_outlined),
                label: Text(
                  'نشر درجات ${assessmentLabels[_assessment]} لكل الطلبة',
                ),
                onPressed: () async {
                  final ok = await confirmDialog(
                    context,
                    title: 'نشر الدرجات',
                    message:
                        'ستظهر درجات ${assessmentLabels[_assessment]} المدخلة للطلبة في التطبيق. متابعة؟',
                    confirmLabel: 'نشر',
                  );
                  if (!ok || !context.mounted) return;
                  try {
                    final result = await widget.api.post(
                      '/lecturer/grades/publish',
                      {
                        'offering_id': offering.id,
                        'assessment_type': _assessment,
                      },
                    );
                    if (!context.mounted) return;
                    showSnack(
                      context,
                      'تم نشر ${asMap(result)['published']} درجة',
                    );
                    await refresh();
                  } catch (e) {
                    if (context.mounted) await showErrorSnack(context, e);
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _GradeRow extends StatefulWidget {
  const _GradeRow({
    super.key,
    required this.api,
    required this.offering,
    required this.student,
    required this.assessment,
    required this.existing,
    required this.onSaved,
  });

  final ApiClient api;
  final Offering offering;
  final AppUser student;
  final String assessment;
  final LecturerGrade? existing;
  final Future<void> Function() onSaved;

  @override
  State<_GradeRow> createState() => _GradeRowState();
}

class _GradeRowState extends State<_GradeRow> {
  late final TextEditingController _score;
  late final TextEditingController _max;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _score = TextEditingController(
      text: widget.existing == null ? '' : formatScore(widget.existing!.score),
    );
    _max = TextEditingController(
      text: widget.existing == null
          ? '25'
          : formatScore(widget.existing!.maxScore),
    );
  }

  @override
  void dispose() {
    _score.dispose();
    _max.dispose();
    super.dispose();
  }

  Future<void> _save(bool publish) async {
    final score = double.tryParse(_score.text.trim());
    final max = double.tryParse(_max.text.trim());
    if (score == null || max == null || score < 0 || max <= 0 || score > max) {
      showSnack(
        context,
        'أدخل درجة صحيحة لا تتجاوز الدرجة الكاملة',
        error: true,
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.api.put('/lecturer/grades', {
        'offering_id': widget.offering.id,
        'student_id': widget.student.id,
        'assessment_type': widget.assessment,
        'score': score,
        'max_score': max,
        'publish': publish,
      });
      if (!mounted) return;
      showSnack(
        context,
        publish ? 'تم حفظ الدرجة ونشرها' : 'تم حفظ الدرجة (غير منشورة بعد)',
      );
      await widget.onSaved();
    } catch (e) {
      if (mounted) await showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.student.fullName,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  widget.student.universityId,
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                ),
                if (widget.existing?.isPublished ?? false) ...[
                  const SizedBox(width: 8),
                  const StatusChip(label: 'منشورة', color: AppColors.success),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _score,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'الدرجة'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _max,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'من'),
                  ),
                ),
                const SizedBox(width: 10),
                IconButton.filled(
                  tooltip: 'حفظ دون نشر',
                  onPressed: _busy ? null : () => _save(false),
                  icon: const Icon(Icons.save_outlined),
                ),
                IconButton.filledTonal(
                  tooltip: 'حفظ ونشر',
                  onPressed: _busy ? null : () => _save(true),
                  icon: const Icon(Icons.publish_outlined),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// جلسة الحضور
// ---------------------------------------------------------------------------

/// فتح جلسة وعرض QR يتجدد كل 15 ثانية مع قائمة الحاضرين لحظياً.
class AttendanceSessionScreen extends StatefulWidget {
  const AttendanceSessionScreen({
    super.key,
    required this.api,
    required this.offering,
  });
  final ApiClient api;
  final Offering offering;

  @override
  State<AttendanceSessionScreen> createState() =>
      _AttendanceSessionScreenState();
}

class _AttendanceSessionScreenState extends State<AttendanceSessionScreen> {
  String? _sessionId;
  String? _qrToken;
  int _secondsLeft = 0;
  int _durationMinutes = 15;
  bool _useGps = true;
  bool _busy = false;
  String? _error;
  List<AttendanceRecordInfo> _records = const [];
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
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

  Future<void> _open() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      Position? position;
      if (_useGps) {
        position = await _position();
        if (position == null && mounted) {
          showSnack(
            context,
            'تعذّر الحصول على الموقع، ستُفتح الجلسة دون تحقق GPS',
            error: true,
          );
        }
      }
      final data = asMap(
        await widget.api.post('/attendance/sessions', {
          'offering_id': widget.offering.id,
          'duration_minutes': _durationMinutes,
          if (position != null) 'latitude': position.latitude,
          if (position != null) 'longitude': position.longitude,
          'radius_meters': 100,
        }),
      );
      _sessionId = data['id'] as String;
      await _refreshQr();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) async {
        if (!mounted) return;
        setState(() => _secondsLeft = _secondsLeft > 0 ? _secondsLeft - 1 : 0);
        if (_secondsLeft <= 2) await _refreshQr();
        if (_secondsLeft % 5 == 0) await _refreshRecords();
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiException ? e.message : 'حدث خطأ غير متوقع.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshQr() async {
    if (_sessionId == null) return;
    try {
      final data = asMap(
        await widget.api.get('/attendance/sessions/$_sessionId/qr-token'),
      );
      if (!mounted) return;
      setState(() {
        _qrToken = data['qr_token'] as String;
        _secondsLeft = (data['expires_in_seconds'] as num?)?.toInt() ?? 15;
        _error = null;
      });
      await _refreshRecords();
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiException ? e.message : 'تعذّر تحديث الرمز.',
        );
      }
    }
  }

  Future<void> _refreshRecords() async {
    if (_sessionId == null) return;
    try {
      final data = await widget.api.get(
        '/attendance/sessions/$_sessionId/records',
      );
      if (!mounted) return;
      setState(() {
        _records = [
          for (final m in asMapList(data)) AttendanceRecordInfo.fromJson(m),
        ];
      });
    } catch (_) {
      // قائمة الحاضرين تحديثها ثانوي؛ لا نزعج التدريسي بخطأ عابر.
    }
  }

  Future<void> _close() async {
    if (_sessionId == null) return;
    final ok = await confirmDialog(
      context,
      title: 'إغلاق جلسة الحضور',
      message: 'لن يتمكن الطلبة من تسجيل الحضور بعد الإغلاق. متابعة؟',
      confirmLabel: 'إغلاق الجلسة',
    );
    if (!ok) return;
    try {
      await widget.api.post('/attendance/sessions/$_sessionId/close');
      _timer?.cancel();
      if (!mounted) return;
      showSnack(
        context,
        'تم إغلاق الجلسة. سجّل الحضور ${_records.length} طالب.',
      );
      Navigator.pop(context);
    } catch (e) {
      if (mounted) await showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('حضور ${widget.offering.courseTitle}')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_sessionId == null) ...[
            const Icon(
              Icons.qr_code_2_outlined,
              size: 72,
              color: AppColors.navy,
            ),
            const SizedBox(height: 16),
            const Text(
              'افتح جلسة حضور واعرض الرمز على الطلبة ليمسحوه بهواتفهم. '
              'الرمز موقّع ويتجدد كل 15 ثانية حتى لا يفيد تصويره.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, height: 1.7),
            ),
            const SizedBox(height: 24),
            const Text(
              'مدة الجلسة',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final minutes in [5, 10, 15, 30])
                  ChoiceChip(
                    label: Text('$minutes دقيقة'),
                    selected: _durationMinutes == minutes,
                    onSelected: (_) =>
                        setState(() => _durationMinutes = minutes),
                  ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('التحقق من موقع الطالب داخل القاعة (GPS)'),
              subtitle: const Text('نطاق 100 متر حول موقعك الحالي'),
              value: _useGps,
              onChanged: (v) => setState(() => _useGps = v),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _busy ? null : _open,
              icon: const Icon(Icons.play_arrow_outlined),
              label: Text(_busy ? 'جارٍ الفتح...' : 'فتح جلسة الحضور'),
            ),
          ] else ...[
            Center(
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: _qrToken == null
                    ? const SizedBox(
                        width: 260,
                        height: 260,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : QrImageView(
                        data: _qrToken!,
                        size: 260,
                        eyeStyle: const QrEyeStyle(
                          eyeShape: QrEyeShape.square,
                          color: AppColors.navyDark,
                        ),
                        dataModuleStyle: const QrDataModuleStyle(
                          dataModuleShape: QrDataModuleShape.square,
                          color: AppColors.navyDark,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: StatusChip(
                label: 'يتجدد الرمز بعد $_secondsLeft ثانية',
                color: _secondsLeft <= 3
                    ? AppColors.warning
                    : AppColors.success,
              ),
            ),
            const SizedBox(height: 20),
            SectionTitle('الحاضرون حتى الآن (${_records.length})'),
            if (_records.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('بانتظار مسح الطلبة للرمز...'),
                ),
              ),
            for (final record in _records)
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.check_circle,
                    color: AppColors.success,
                  ),
                  title: Text(
                    record.studentName,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(formatDateTime(record.scannedAt)),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              onPressed: _close,
              icon: const Icon(Icons.stop_circle_outlined),
              label: const Text('إغلاق الجلسة'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
