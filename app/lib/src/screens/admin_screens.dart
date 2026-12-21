import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../api_client.dart';
import '../auth_controller.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'announcements_screen.dart';

/// بوابة إدارة النظام: مستخدمون، هيكل أكاديمي، إعلانات، سجل تدقيق.
class AdminShell extends StatefulWidget {
  const AdminShell({super.key, required this.auth});
  final AuthController auth;

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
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
                _UsersTab(api: api),
                _StructureTab(api: api),
                AnnouncementsList(key: _announcementsKey, api: api),
                _AuditTab(api: api),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: _index == 2
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.navy,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.campaign_outlined),
              label: const Text('نشر إعلان'),
              onPressed: () async {
                final created = await showCreateAnnouncementDialog(
                  context,
                  api,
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
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'المستخدمون',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_tree_outlined),
            selectedIcon: Icon(Icons.account_tree),
            label: 'الهيكل الأكاديمي',
          ),
          NavigationDestination(
            icon: Icon(Icons.campaign_outlined),
            selectedIcon: Icon(Icons.campaign),
            label: 'الإعلانات',
          ),
          NavigationDestination(
            icon: Icon(Icons.fact_check_outlined),
            selectedIcon: Icon(Icons.fact_check),
            label: 'سجل التدقيق',
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// المستخدمون
// ---------------------------------------------------------------------------

class _UsersTab extends StatefulWidget {
  const _UsersTab({required this.api});
  final ApiClient api;

  @override
  State<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<_UsersTab> {
  String? _roleFilter;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.person_add_outlined),
                  label: const Text('إنشاء مستخدم'),
                  onPressed: () async {
                    final created = await showCreateUserDialog(
                      context,
                      widget.api,
                    );
                    if (created && mounted) setState(() {});
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.upload_file_outlined),
                  label: const Text('استيراد CSV'),
                  onPressed: () async {
                    final imported = await importUsersCsv(context, widget.api);
                    if (imported && mounted) setState(() {});
                  },
                ),
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('الكل'),
                selected: _roleFilter == null,
                onSelected: (_) => setState(() => _roleFilter = null),
              ),
              for (final entry in const {
                'student': 'طلبة',
                'lecturer': 'تدريسيون',
                'finance': 'حسابات',
                'admin': 'إدارة',
              }.entries) ...[
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(entry.value),
                  selected: _roleFilter == entry.key,
                  onSelected: (_) => setState(() => _roleFilter = entry.key),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: AsyncBody<List<AppUser>>(
            key: ValueKey(
              'users-$_roleFilter-${DateTime.now().millisecondsSinceEpoch ~/ 1000}',
            ),
            load: () async => [
              for (final m in asMapList(
                await widget.api.get(
                  '/admin/users',
                  query: _roleFilter == null ? null : {'role': _roleFilter!},
                ),
              ))
                AppUser.fromJson(m),
            ],
            isEmpty: (list) => list.isEmpty,
            emptyMessage: 'لا مستخدمين في هذه الفئة بعد.',
            builder: (context, list, refresh) => ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              children: [
                SectionTitle('المستخدمون (${list.length})'),
                for (final user in list)
                  Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(14),
                      leading: CircleAvatar(
                        backgroundColor: AppColors.navy,
                        child: Icon(switch (user.role) {
                          UserRole.student => Icons.school_outlined,
                          UserRole.lecturer => Icons.co_present_outlined,
                          UserRole.finance => Icons.payments_outlined,
                          _ => Icons.admin_panel_settings_outlined,
                        }, color: Colors.white),
                      ),
                      title: Text(
                        user.fullName,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${roleLabel(user.role)} • ${user.universityId}\n${user.email}'
                        '${user.stage != null ? ' • المرحلة ${user.stage}' : ''}'
                        '${user.section != null ? ' شعبة ${user.section}' : ''}',
                        style: const TextStyle(height: 1.6),
                      ),
                      trailing: StatusChip(
                        label: user.isActive ? 'مفعّل' : 'بانتظار التفعيل',
                        color: user.isActive
                            ? AppColors.success
                            : AppColors.warning,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// إنشاء مستخدم واحد وإظهار كود التفعيل مرة واحدة لتسليمه له.
Future<bool> showCreateUserDialog(BuildContext context, ApiClient api) async {
  List<Department> departments = const [];
  try {
    departments = [
      for (final m in asMapList(await api.get('/admin/departments')))
        Department.fromJson(m),
    ];
  } catch (_) {}
  if (!context.mounted) return false;

  final universityId = TextEditingController();
  final fullName = TextEditingController();
  final email = TextEditingController();
  final section = TextEditingController();
  final formKey = GlobalKey<FormState>();
  var role = 'student';
  String? departmentId = departments.isEmpty ? null : departments.first.id;
  int? stage = 1;
  var busy = false;

  final created = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('إنشاء مستخدم'),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: fullName,
                  decoration: const InputDecoration(labelText: 'الاسم الكامل'),
                  validator: (v) =>
                      (v == null || v.trim().length < 2) ? 'أدخل الاسم' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: universityId,
                  decoration: const InputDecoration(labelText: 'الرقم الجامعي'),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'أدخل الرقم الجامعي'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'البريد الجامعي',
                  ),
                  validator: (v) =>
                      (v == null || !v.contains('@')) ? 'بريد غير صحيح' : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(labelText: 'الدور'),
                  items: const [
                    DropdownMenuItem(value: 'student', child: Text('طالب')),
                    DropdownMenuItem(value: 'lecturer', child: Text('تدريسي')),
                    DropdownMenuItem(
                      value: 'finance',
                      child: Text('قسم الحسابات'),
                    ),
                    DropdownMenuItem(
                      value: 'admin',
                      child: Text('إدارة النظام'),
                    ),
                  ],
                  onChanged: (v) => setState(() => role = v!),
                ),
                if (departments.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: departmentId,
                    decoration: const InputDecoration(labelText: 'القسم'),
                    items: [
                      for (final d in departments)
                        DropdownMenuItem(value: d.id, child: Text(d.name)),
                    ],
                    onChanged: (v) => setState(() => departmentId = v),
                  ),
                ],
                if (role == 'student') ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: stage,
                          decoration: const InputDecoration(
                            labelText: 'المرحلة',
                          ),
                          items: [
                            for (var i = 1; i <= 6; i++)
                              DropdownMenuItem(value: i, child: Text('$i')),
                          ],
                          onChanged: (v) => setState(() => stage = v),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: section,
                          decoration: const InputDecoration(
                            labelText: 'الشعبة',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    if (!formKey.currentState!.validate()) return;
                    setState(() => busy = true);
                    try {
                      final dept = departments
                          .where((d) => d.id == departmentId)
                          .firstOrNull;
                      final result = asMap(
                        await api.post('/admin/users', {
                          'university_id': universityId.text.trim(),
                          'email': email.text.trim(),
                          'full_name': fullName.text.trim(),
                          'role': role,
                          if (dept != null) 'college_id': dept.collegeId,
                          'department_id': ?departmentId,
                          if (role == 'student' && stage != null)
                            'stage': stage,
                          if (role == 'student' &&
                              section.text.trim().isNotEmpty)
                            'section': section.text.trim(),
                        }),
                      );
                      if (!dialogContext.mounted) return;
                      Navigator.pop(dialogContext, true);
                      if (context.mounted) {
                        await showActivationCodeDialog(
                          context,
                          name: fullName.text.trim(),
                          universityId: universityId.text.trim(),
                          code: result['activation_code']?.toString() ?? '',
                        );
                      }
                    } catch (e) {
                      setState(() => busy = false);
                      if (context.mounted) await showErrorSnack(context, e);
                    }
                  },
            child: const Text('إنشاء'),
          ),
        ],
      ),
    ),
  );
  return created ?? false;
}

Future<void> showActivationCodeDialog(
  BuildContext context, {
  required String name,
  required String universityId,
  required String code,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('تم إنشاء الحساب'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'سلّم كود التفعيل التالي إلى $name ($universityId). '
            'يظهر مرة واحدة فقط، ويستخدمه من شاشة «تفعيل حساب».',
          ),
          const SizedBox(height: 16),
          Center(
            child: SelectableText(
              code,
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
              ),
              textDirection: TextDirection.ltr,
            ),
          ),
        ],
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.copy_outlined),
          label: const Text('نسخ الكود'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: code));
            if (context.mounted) showSnack(context, 'تم نسخ كود التفعيل');
          },
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('تم'),
        ),
      ],
    ),
  );
}

/// استيراد مستخدمين من ملف CSV يختاره المدير من الهاتف.
Future<bool> importUsersCsv(BuildContext context, ApiClient api) async {
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: ['csv'],
  );
  if (file == null) return false;
  final bytes = await file.readAsBytes();
  try {
    final result = asMap(
      await api.postFile(
        '/admin/users/import-csv',
        field: 'file',
        filename: file.name,
        bytes: bytes,
      ),
    );
    if (!context.mounted) return true;
    final created = asMapList(result['created']);
    final errors = asMapList(result['errors']);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('نتيجة الاستيراد'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('تم إنشاء ${created.length} حساب، و${errors.length} خطأ.'),
              if (created.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'أكواد التفعيل (تظهر مرة واحدة — انسخها الآن):',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  created
                      .map(
                        (c) => '${c['university_id']}: ${c['activation_code']}',
                      )
                      .join('\n'),
                  textDirection: TextDirection.ltr,
                ),
              ],
              if (errors.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'الأخطاء:',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                for (final e in errors) Text('سطر ${e['line']}: ${e['error']}'),
              ],
            ],
          ),
        ),
        actions: [
          if (created.isNotEmpty)
            TextButton.icon(
              icon: const Icon(Icons.copy_outlined),
              label: const Text('نسخ الأكواد'),
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(
                    text: created
                        .map(
                          (c) =>
                              '${c['university_id']}: ${c['activation_code']}',
                        )
                        .join('\n'),
                  ),
                );
                if (context.mounted) showSnack(context, 'تم نسخ أكواد التفعيل');
              },
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('تم'),
          ),
        ],
      ),
    );
    return created.isNotEmpty;
  } catch (e) {
    if (context.mounted) await showErrorSnack(context, e);
    return false;
  }
}

// ---------------------------------------------------------------------------
// الهيكل الأكاديمي
// ---------------------------------------------------------------------------

class _StructureData {
  _StructureData(
    this.colleges,
    this.departments,
    this.semesters,
    this.courses,
    this.offerings,
    this.users,
  );
  final List<College> colleges;
  final List<Department> departments;
  final List<Semester> semesters;
  final List<Course> courses;
  final List<Offering> offerings;
  final List<AppUser> users;
}

class _StructureTab extends StatelessWidget {
  const _StructureTab({required this.api});
  final ApiClient api;

  Future<_StructureData> _load() async {
    final results = await Future.wait([
      api.get('/admin/colleges'),
      api.get('/admin/departments'),
      api.get('/admin/semesters'),
      api.get('/admin/courses'),
      api.get('/admin/offerings'),
      api.get('/admin/users'),
    ]);
    return _StructureData(
      [for (final m in asMapList(results[0])) College.fromJson(m)],
      [for (final m in asMapList(results[1])) Department.fromJson(m)],
      [for (final m in asMapList(results[2])) Semester.fromJson(m)],
      [for (final m in asMapList(results[3])) Course.fromJson(m)],
      [for (final m in asMapList(results[4])) Offering.fromJson(m)],
      [for (final m in asMapList(results[5])) AppUser.fromJson(m)],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<_StructureData>(
      load: _load,
      builder: (context, data, refresh) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          _section(
            context,
            title: 'الكليات (${data.colleges.length})',
            onAdd: () => _addSimple(
              context,
              refresh,
              title: 'كلية جديدة',
              fields: const [('name', 'اسم الكلية'), ('code', 'الكود')],
              onSubmit: (values) => api.post('/admin/colleges', values),
            ),
            children: [
              for (final c in data.colleges)
                _tile(Icons.apartment_outlined, c.name, c.code),
            ],
          ),
          _section(
            context,
            title: 'الأقسام (${data.departments.length})',
            onAdd: data.colleges.isEmpty
                ? null
                : () => _addWithDropdown(
                    context,
                    refresh,
                    title: 'قسم جديد',
                    dropdownLabel: 'الكلية',
                    options: {for (final c in data.colleges) c.id: c.name},
                    fields: const [('name', 'اسم القسم'), ('code', 'الكود')],
                    onSubmit: (dropdown, values) => api.post(
                      '/admin/departments',
                      {'college_id': dropdown, ...values},
                    ),
                  ),
            children: [
              for (final d in data.departments)
                _tile(Icons.account_tree_outlined, d.name, d.code),
            ],
          ),
          _section(
            context,
            title: 'الفصول الدراسية (${data.semesters.length})',
            onAdd: () => _addSimple(
              context,
              refresh,
              title: 'فصل دراسي جديد',
              fields: const [
                ('name', 'الاسم (مثال: الفصل الأول 2026-2027)'),
                ('academic_year', 'السنة الدراسية (2026-2027)'),
                ('term', 'الفصل (1 أو 2)'),
              ],
              numericFields: const {'term'},
              extra: const {'is_current': true},
              onSubmit: (values) => api.post('/admin/semesters', values),
            ),
            children: [
              for (final s in data.semesters)
                _tile(
                  Icons.calendar_month_outlined,
                  s.name,
                  s.isCurrent ? 'الفصل الحالي' : s.academicYear,
                ),
            ],
          ),
          _section(
            context,
            title: 'المواد (${data.courses.length})',
            onAdd: data.departments.isEmpty
                ? null
                : () => _addWithDropdown(
                    context,
                    refresh,
                    title: 'مادة جديدة',
                    dropdownLabel: 'القسم',
                    options: {for (final d in data.departments) d.id: d.name},
                    fields: const [
                      ('title', 'اسم المادة'),
                      ('code', 'رمز المادة'),
                      ('stage', 'المرحلة'),
                      ('credits', 'عدد الوحدات'),
                    ],
                    numericFields: const {'stage', 'credits'},
                    onSubmit: (dropdown, values) => api.post('/admin/courses', {
                      'department_id': dropdown,
                      ...values,
                    }),
                  ),
            children: [
              for (final c in data.courses)
                _tile(
                  Icons.menu_book_outlined,
                  c.title,
                  '${c.code} • المرحلة ${c.stage}',
                ),
            ],
          ),
          _section(
            context,
            title: 'الشعب الدراسية (${data.offerings.length})',
            onAdd: () => _addOffering(context, data, refresh),
            children: [
              for (final o in data.offerings)
                _tile(
                  Icons.groups_outlined,
                  o.courseTitle,
                  '${o.courseCode} • شعبة ${o.section} • ${o.lecturerName}',
                ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'الجداول الأسبوعية وتسجيل الطلبة في الشعب تُدار حالياً عبر API الإدارة '
              '(POST /admin/schedules و POST /admin/enrollments) وستضاف شاشاتها في مرحلة لاحقة.',
              style: TextStyle(color: Colors.grey, fontSize: 13, height: 1.7),
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(
    BuildContext context, {
    required String title,
    required List<Widget> children,
    Future<void> Function()? onAdd,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title,
          trailing: onAdd == null
              ? null
              : IconButton.filledTonal(
                  tooltip: 'إضافة',
                  icon: const Icon(Icons.add),
                  onPressed: onAdd,
                ),
        ),
        if (children.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('لا عناصر بعد.'),
            ),
          )
        else
          Card(child: Column(children: children)),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _tile(IconData icon, String title, String subtitle) => ListTile(
    leading: Icon(icon, color: AppColors.navy),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: Text(subtitle),
  );

  Future<void> _addSimple(
    BuildContext context,
    Future<void> Function() refresh, {
    required String title,
    required List<(String, String)> fields,
    required Future<dynamic> Function(Map<String, dynamic>) onSubmit,
    Set<String> numericFields = const {},
    Map<String, dynamic> extra = const {},
  }) async {
    final values = await _fieldsDialog(context, title, fields);
    if (values == null) return;
    try {
      await onSubmit({
        for (final e in values.entries)
          e.key: numericFields.contains(e.key)
              ? int.tryParse(e.value) ?? 0
              : e.value,
        ...extra,
      });
      if (context.mounted) showSnack(context, 'تمت الإضافة بنجاح');
      await refresh();
    } catch (e) {
      if (context.mounted) await showErrorSnack(context, e);
    }
  }

  Future<void> _addWithDropdown(
    BuildContext context,
    Future<void> Function() refresh, {
    required String title,
    required String dropdownLabel,
    required Map<String, String> options,
    required List<(String, String)> fields,
    required Future<dynamic> Function(String, Map<String, dynamic>) onSubmit,
    Set<String> numericFields = const {},
  }) async {
    final result = await _fieldsDialog(
      context,
      title,
      fields,
      dropdownLabel: dropdownLabel,
      options: options,
    );
    if (result == null) return;
    final dropdown = result.remove('__dropdown')!;
    try {
      await onSubmit(dropdown, {
        for (final e in result.entries)
          e.key: numericFields.contains(e.key)
              ? int.tryParse(e.value) ?? 0
              : e.value,
      });
      if (context.mounted) showSnack(context, 'تمت الإضافة بنجاح');
      await refresh();
    } catch (e) {
      if (context.mounted) await showErrorSnack(context, e);
    }
  }

  Future<void> _addOffering(
    BuildContext context,
    _StructureData data,
    Future<void> Function() refresh,
  ) async {
    final lecturers = data.users
        .where((u) => u.role == UserRole.lecturer)
        .toList();
    if (data.courses.isEmpty || lecturers.isEmpty || data.semesters.isEmpty) {
      showSnack(
        context,
        'يلزم وجود مادة وتدريسي وفصل دراسي أولاً',
        error: true,
      );
      return;
    }
    var courseId = data.courses.first.id;
    var lecturerId = lecturers.first.id;
    var semesterId = data.semesters.first.id;
    final section = TextEditingController(text: 'A');
    var busy = false;
    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('شعبة دراسية جديدة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: courseId,
                  decoration: const InputDecoration(labelText: 'المادة'),
                  items: [
                    for (final c in data.courses)
                      DropdownMenuItem(
                        value: c.id,
                        child: Text('${c.title} (${c.code})'),
                      ),
                  ],
                  onChanged: (v) => setState(() => courseId = v!),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: lecturerId,
                  decoration: const InputDecoration(labelText: 'التدريسي'),
                  items: [
                    for (final u in lecturers)
                      DropdownMenuItem(value: u.id, child: Text(u.fullName)),
                  ],
                  onChanged: (v) => setState(() => lecturerId = v!),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: semesterId,
                  decoration: const InputDecoration(labelText: 'الفصل الدراسي'),
                  items: [
                    for (final s in data.semesters)
                      DropdownMenuItem(value: s.id, child: Text(s.name)),
                  ],
                  onChanged: (v) => setState(() => semesterId = v!),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: section,
                  decoration: const InputDecoration(
                    labelText: 'الشعبة (A/B/...)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy
                  ? null
                  : () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setState(() => busy = true);
                      try {
                        await api.post('/admin/offerings', {
                          'course_id': courseId,
                          'lecturer_id': lecturerId,
                          'semester_id': semesterId,
                          'section': section.text.trim().isEmpty
                              ? 'A'
                              : section.text.trim(),
                        });
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, true);
                        }
                      } catch (e) {
                        setState(() => busy = false);
                        if (context.mounted) await showErrorSnack(context, e);
                      }
                    },
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
    if (created == true) {
      if (context.mounted) showSnack(context, 'تمت إضافة الشعبة');
      await refresh();
    }
  }

  Future<Map<String, String>?> _fieldsDialog(
    BuildContext context,
    String title,
    List<(String, String)> fields, {
    String? dropdownLabel,
    Map<String, String> options = const {},
  }) {
    final controllers = {for (final f in fields) f.$1: TextEditingController()};
    final formKey = GlobalKey<FormState>();
    String? dropdown = options.isEmpty ? null : options.keys.first;
    return showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (options.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      initialValue: dropdown,
                      decoration: InputDecoration(labelText: dropdownLabel),
                      items: [
                        for (final e in options.entries)
                          DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (v) => setState(() => dropdown = v),
                    ),
                    const SizedBox(height: 12),
                  ],
                  for (final field in fields) ...[
                    TextFormField(
                      controller: controllers[field.$1],
                      decoration: InputDecoration(labelText: field.$2),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'حقل مطلوب' : null,
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(dialogContext, {
                  for (final e in controllers.entries)
                    e.key: e.value.text.trim(),
                  if (dropdown != null) '__dropdown': dropdown!,
                });
              },
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// سجل التدقيق
// ---------------------------------------------------------------------------

class _AuditTab extends StatelessWidget {
  const _AuditTab({required this.api});
  final ApiClient api;

  static const _labels = {
    'account.activated': 'تفعيل حساب',
    'account.password_changed': 'تغيير كلمة مرور',
    'user.created': 'إنشاء مستخدم',
    'users.imported_csv': 'استيراد مستخدمين CSV',
    'grade.upserted': 'إدخال/تعديل درجة',
    'grades.published': 'نشر درجات',
    'attendance.session_opened': 'فتح جلسة حضور',
    'attendance.session_closed': 'إغلاق جلسة حضور',
    'tuition.plan_created': 'إنشاء خطة أقساط',
    'tuition.payment_confirmed': 'تأكيد دفعة وإصدار وصل',
    'tuition.payment_reversed': 'تراجع عن دفعة',
  };

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<AuditLog>>(
      load: () async => [
        for (final m in asMapList(
          await api.get('/admin/audit-logs', query: {'limit': '100'}),
        ))
          AuditLog.fromJson(m),
      ],
      isEmpty: (list) => list.isEmpty,
      emptyMessage: 'لا أحداث مسجلة بعد.',
      builder: (context, list, refresh) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          const SectionTitle('أحدث أحداث التدقيق'),
          for (final log in list)
            Card(
              child: ListTile(
                leading: const Icon(
                  Icons.history_outlined,
                  color: AppColors.navy,
                ),
                title: Text(
                  _labels[log.action] ?? log.action,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(formatDateTime(log.createdAt)),
              ),
            ),
        ],
      ),
    );
  }
}
