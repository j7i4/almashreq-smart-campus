import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../auth_controller.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'student_screens.dart' show TuitionPlanCard;

/// بوابة قسم الحسابات: طلبة وأقساطهم، تأكيد دفعات، وصولات، تراجع موثق.
class FinanceShell extends StatelessWidget {
  const FinanceShell({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          UserHeader(auth: auth),
          Expanded(child: _FinanceStudentsTab(api: auth.api)),
        ],
      ),
    );
  }
}

class _FinanceStudentsTab extends StatefulWidget {
  const _FinanceStudentsTab({required this.api});
  final ApiClient api;

  @override
  State<_FinanceStudentsTab> createState() => _FinanceStudentsTabState();
}

class _FinanceStudentsTabState extends State<_FinanceStudentsTab> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: 'ابحث باسم الطالب أو رقمه الجامعي',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() {
                        _search.clear();
                        _query = '';
                      }),
                    ),
            ),
            onSubmitted: (v) => setState(() => _query = v.trim()),
            textInputAction: TextInputAction.search,
          ),
        ),
        Expanded(
          child: AsyncBody<List<FinanceStudent>>(
            key: ValueKey(_query),
            load: () async => [
              for (final m in asMapList(
                await widget.api.get(
                  '/finance/students',
                  query: _query.isEmpty ? null : {'q': _query},
                ),
              ))
                FinanceStudent.fromJson(m),
            ],
            isEmpty: (list) => list.isEmpty,
            emptyMessage: 'لا طلبة مطابقون للبحث.',
            builder: (context, list, refresh) => ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
              children: [
                SectionTitle('طلبة الكلية وأقساطهم (${list.length})'),
                for (final student in list)
                  Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(16),
                      leading: const CircleAvatar(
                        backgroundColor: AppColors.navy,
                        child: Icon(Icons.person_outline, color: Colors.white),
                      ),
                      title: Text(
                        student.user.fullName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      subtitle: Text(
                        '${student.user.universityId}'
                        '${student.user.stage != null ? ' • المرحلة ${student.user.stage}' : ''}'
                        '${student.user.section != null ? ' شعبة ${student.user.section}' : ''}\n'
                        '${student.plansCount == 0 ? 'لا خطة أقساط بعد' : 'المسدد ${formatMoney(student.paidTotal)} من ${formatMoney(student.totalAmount)} • المتبقي ${formatMoney(student.remaining)}'}',
                        style: const TextStyle(height: 1.6),
                      ),
                      trailing: student.plansCount > 0 && student.remaining <= 0
                          ? const StatusChip(
                              label: 'مسدد',
                              color: AppColors.success,
                            )
                          : const Icon(Icons.chevron_left),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => FinanceStudentScreen(
                              api: widget.api,
                              student: student.user,
                            ),
                          ),
                        );
                        await refresh();
                      },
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

/// تفاصيل أقساط طالب لقسم الحسابات مع إجراءات التأكيد والتراجع وإنشاء خطة.
class FinanceStudentScreen extends StatelessWidget {
  const FinanceStudentScreen({
    super.key,
    required this.api,
    required this.student,
  });
  final ApiClient api;
  final AppUser student;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('أقساط ${student.fullName}')),
      body: AsyncBody<List<TuitionPlan>>(
        load: () async => [
          for (final m in asMapList(
            await api.get('/finance/students/${student.id}/tuition'),
          ))
            TuitionPlan.fromJson(m),
        ],
        builder: (context, plans, refresh) => ListView(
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
                      icon: Icons.badge_outlined,
                      label: 'الرقم الجامعي',
                      value: student.universityId,
                    ),
                    InfoRow(
                      icon: Icons.school_outlined,
                      label: 'المرحلة / الشعبة',
                      value:
                          '${student.stage ?? '—'} / ${student.section ?? '—'}',
                    ),
                  ],
                ),
              ),
            ),
            if (plans.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(18),
                  child: Text(
                    'لا خطة أقساط لهذا الطالب بعد. أنشئ خطة جديدة بالأسفل.',
                  ),
                ),
              ),
            for (final plan in plans)
              TuitionPlanCard(
                plan: plan,
                onConfirm: (inst) => _confirm(context, inst, refresh),
                onReverse: (inst) => _reverse(context, inst, refresh),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.add_card_outlined),
              label: const Text('إنشاء خطة أقساط جديدة'),
              onPressed: () async {
                final created = await showCreatePlanDialog(
                  context,
                  api,
                  student,
                );
                if (created) await refresh();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirm(
    BuildContext context,
    Installment inst,
    Future<void> Function() refresh,
  ) async {
    final ok = await confirmDialog(
      context,
      title: 'تأكيد استلام الدفعة ${inst.sequence}',
      message:
          'سيتم تأكيد استلام ${formatMoney(inst.amount)} من ${student.fullName} وإصدار وصل رسمي. متابعة؟',
      confirmLabel: 'تأكيد وإصدار وصل',
    );
    if (!ok || !context.mounted) return;
    try {
      final result = asMap(
        await api.post('/finance/installments/${inst.id}/confirm-payment', {
          'method': 'cash',
        }),
      );
      if (!context.mounted) return;
      showSnack(context, 'تم التأكيد. رقم الوصل: ${result['receipt_number']}');
      await refresh();
    } catch (e) {
      if (context.mounted) await showErrorSnack(context, e);
    }
  }

  Future<void> _reverse(
    BuildContext context,
    Installment inst,
    Future<void> Function() refresh,
  ) async {
    final reason = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('التراجع عن دفعة ${inst.sequence}'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'سيُلغى الوصل ${inst.receiptNumber ?? ''} وتعود الدفعة غير مسددة، '
                'ويُوثَّق التراجع وسببه في سجل التدقيق.',
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: reason,
                decoration: const InputDecoration(
                  labelText: 'سبب التراجع (إلزامي)',
                ),
                validator: (v) => (v == null || v.trim().length < 2)
                    ? 'اذكر سبب التراجع'
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, true);
              }
            },
            child: const Text('تأكيد التراجع'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await api.post('/finance/payments/${inst.paymentId}/reverse', {
        'reason': reason.text.trim(),
      });
      if (!context.mounted) return;
      showSnack(context, 'تم التراجع عن الدفعة وتوثيقه');
      await refresh();
    } catch (e) {
      if (context.mounted) await showErrorSnack(context, e);
    }
  }
}

/// إنشاء خطة أقساط: مبلغ كلي يقسم بالتساوي على دفعات شهرية.
Future<bool> showCreatePlanDialog(
  BuildContext context,
  ApiClient api,
  AppUser student,
) async {
  List<Semester> semesters;
  try {
    semesters = [
      for (final m in asMapList(await api.get('/finance/semesters')))
        Semester.fromJson(m),
    ];
  } catch (e) {
    if (context.mounted) await showErrorSnack(context, e);
    return false;
  }
  if (!context.mounted) return false;
  if (semesters.isEmpty) {
    showSnack(
      context,
      'لا فصول دراسية معرفة بعد. اطلب من الإدارة إنشاء فصل.',
      error: true,
    );
    return false;
  }

  final total = TextEditingController();
  final count = TextEditingController(text: '6');
  final formKey = GlobalKey<FormState>();
  var semesterId = semesters
      .firstWhere((s) => s.isCurrent, orElse: () => semesters.first)
      .id;
  var firstDue = DateTime.now().add(const Duration(days: 30));
  var busy = false;

  final created = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text('خطة أقساط — ${student.fullName}'),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: semesterId,
                  decoration: const InputDecoration(labelText: 'الفصل الدراسي'),
                  items: [
                    for (final s in semesters)
                      DropdownMenuItem(value: s.id, child: Text(s.name)),
                  ],
                  onChanged: (v) => setState(() => semesterId = v!),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: total,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'المبلغ الكلي (دينار)',
                    hintText: '3000000',
                  ),
                  validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0
                      ? 'أدخل مبلغاً صحيحاً'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: count,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'عدد الدفعات الشهرية',
                  ),
                  validator: (v) {
                    final n = int.tryParse(v ?? '') ?? 0;
                    return (n < 1 || n > 24) ? 'من 1 إلى 24 دفعة' : null;
                  },
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined),
                  title: const Text('تاريخ استحقاق الدفعة الأولى'),
                  subtitle: Text(formatDate(firstDue)),
                  trailing: const Icon(Icons.edit_calendar_outlined),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: firstDue,
                      firstDate: DateTime.now().subtract(
                        const Duration(days: 365),
                      ),
                      lastDate: DateTime.now().add(
                        const Duration(days: 365 * 3),
                      ),
                    );
                    if (picked != null) setState(() => firstDue = picked);
                  },
                ),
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
                      final totalAmount = double.parse(total.text.trim());
                      final n = int.parse(count.text.trim());
                      final each = (totalAmount / n).floorToDouble();
                      final installments = <Map<String, dynamic>>[];
                      for (var i = 0; i < n; i++) {
                        final due = DateTime(
                          firstDue.year,
                          firstDue.month + i,
                          firstDue.day,
                        );
                        installments.add({
                          'amount': i == n - 1
                              ? totalAmount - each * (n - 1)
                              : each,
                          'due_date':
                              '${due.year}-${due.month.toString().padLeft(2, '0')}-${due.day.toString().padLeft(2, '0')}',
                        });
                      }
                      await api.post('/finance/tuition-plans', {
                        'student_id': student.id,
                        'semester_id': semesterId,
                        'total_amount': totalAmount,
                        'currency': 'IQD',
                        'installments': installments,
                      });
                      if (dialogContext.mounted) {
                        Navigator.pop(dialogContext, true);
                      }
                    } catch (e) {
                      setState(() => busy = false);
                      if (context.mounted) await showErrorSnack(context, e);
                    }
                  },
            child: const Text('إنشاء الخطة'),
          ),
        ],
      ),
    ),
  );
  if (created == true && context.mounted) {
    showSnack(context, 'تم إنشاء خطة الأقساط');
  }
  return created ?? false;
}
