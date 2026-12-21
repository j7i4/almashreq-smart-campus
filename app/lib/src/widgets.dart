import 'package:material_ui/material_ui.dart';

import 'api_client.dart';
import 'auth_controller.dart';
import 'models.dart';
import 'theme.dart';

// ---------------------------------------------------------------------------
// تنسيق
// ---------------------------------------------------------------------------

const dayNames = [
  'الأحد',
  'الإثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
];

/// يوم الأسبوع الحالي بصيغة الباكاند (0 = الأحد).
int todayDayOfWeek() => DateTime.now().weekday % 7;

String formatTime(String hhmmss) {
  final parts = hhmmss.split(':');
  if (parts.length < 2) return hhmmss;
  var hour = int.tryParse(parts[0]) ?? 0;
  final minute = parts[1].padLeft(2, '0');
  final suffix = hour >= 12 ? 'م' : 'ص';
  hour = hour % 12 == 0 ? 12 : hour % 12;
  return '$hour:$minute $suffix';
}

String formatMoney(double amount, [String currency = 'IQD']) {
  final whole = amount.round();
  final digits = whole.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  final label = currency == 'IQD' ? 'د.ع' : currency;
  return '${whole < 0 ? '-' : ''}$buffer $label';
}

String formatDate(DateTime? date) {
  if (date == null) return '—';
  return '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';
}

String formatDateTime(DateTime? date) {
  if (date == null) return '—';
  final h = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final suffix = date.hour >= 12 ? 'م' : 'ص';
  return '${formatDate(date)} — $h:${date.minute.toString().padLeft(2, '0')} $suffix';
}

String formatScore(double score) => score == score.roundToDouble()
    ? score.round().toString()
    : score.toString();

// ---------------------------------------------------------------------------
// حالات عامة
// ---------------------------------------------------------------------------

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});
  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator(color: AppColors.navy));
}

class EmptyView extends StatelessWidget {
  const EmptyView({
    super.key,
    required this.message,
    this.icon = Icons.inbox_outlined,
  });
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 16),
          ),
        ],
      ),
    ),
  );
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_outlined,
            size: 56,
            color: AppColors.danger,
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('إعادة المحاولة'),
          ),
        ],
      ),
    ),
  );
}

/// غلاف تحميل بيانات: تحميل / خطأ مع إعادة / محتوى، مع سحب للتحديث.
class AsyncBody<T> extends StatefulWidget {
  const AsyncBody({
    super.key,
    required this.load,
    required this.builder,
    this.isEmpty,
    this.emptyMessage = 'لا توجد بيانات بعد',
  });

  final Future<T> Function() load;
  final Widget Function(
    BuildContext context,
    T data,
    Future<void> Function() refresh,
  )
  builder;
  final bool Function(T data)? isEmpty;
  final String emptyMessage;

  @override
  State<AsyncBody<T>> createState() => AsyncBodyState<T>();
}

class AsyncBodyState<T> extends State<AsyncBody<T>> {
  late Future<T> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.load();
  }

  Future<void> refresh() async {
    setState(() => _future = widget.load());
    await _future.catchError((_) => null as T);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingView();
        }
        if (snapshot.hasError) {
          final error = snapshot.error;
          return ErrorView(
            message: error is ApiException
                ? error.message
                : 'حدث خطأ غير متوقع.',
            onRetry: refresh,
          );
        }
        final data = snapshot.data as T;
        if (widget.isEmpty?.call(data) ?? false) {
          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(
              children: [
                SizedBox(
                  height: MediaQuery.of(context).size.height * 0.6,
                  child: EmptyView(message: widget.emptyMessage),
                ),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: refresh,
          child: widget.builder(context, data, refresh),
        );
      },
    );
  }
}

void showSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: error ? AppColors.danger : AppColors.success,
      behavior: SnackBarBehavior.floating,
    ),
  );
}

Future<void> showErrorSnack(BuildContext context, Object error) async {
  showSnack(
    context,
    error is ApiException ? error.message : 'حدث خطأ غير متوقع.',
    error: true,
  );
}

// ---------------------------------------------------------------------------
// عناصر عرض
// ---------------------------------------------------------------------------

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.navy,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Icon(icon, size: 19, color: AppColors.navy),
        const SizedBox(width: 8),
        Text('$label: ', style: TextStyle(color: Colors.grey.shade600)),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: color,
        fontWeight: FontWeight.w700,
        fontSize: 12.5,
      ),
    ),
  );
}

/// ترويسة ترحيب بالهوية البصرية: شعار + اسم + دور + خروج/كلمة مرور.
class UserHeader extends StatelessWidget {
  const UserHeader({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final user = auth.user!;
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [AppColors.navy, AppColors.navyDark],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: Stack(
        children: [
          PositionedDirectional(
            end: -30,
            top: -20,
            child: Opacity(
              opacity: 0.18,
              child: Image.asset('assets/images/assyrian_sun.png', width: 170),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: Colors.white,
                    backgroundImage: const AssetImage('assets/images/logo.png'),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'مرحباً، ${user.fullName}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${roleLabel(user.role)} • ${user.universityId}'
                          '${user.stage != null ? ' • المرحلة ${user.stage}' : ''}'
                          '${user.section != null ? ' شعبة ${user.section}' : ''}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, color: Colors.white),
                    onSelected: (value) async {
                      if (value == 'logout') {
                        await auth.logout();
                      } else if (value == 'password' && context.mounted) {
                        await showChangePasswordDialog(context, auth);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'password',
                        child: Text('تغيير كلمة المرور'),
                      ),
                      PopupMenuItem(
                        value: 'logout',
                        child: Text('تسجيل الخروج'),
                      ),
                    ],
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

Future<void> showChangePasswordDialog(
  BuildContext context,
  AuthController auth,
) async {
  final current = TextEditingController();
  final next = TextEditingController();
  final formKey = GlobalKey<FormState>();
  var busy = false;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('تغيير كلمة المرور'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: current,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'كلمة المرور الحالية',
                ),
                validator: (v) => (v == null || v.isEmpty) ? 'مطلوبة' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: next,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'كلمة المرور الجديدة',
                  helperText: '8 أحرف على الأقل',
                ),
                validator: (v) =>
                    (v == null || v.length < 8) ? '8 أحرف على الأقل' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    if (!formKey.currentState!.validate()) return;
                    setState(() => busy = true);
                    try {
                      await auth.changePassword(current.text, next.text);
                      if (dialogContext.mounted) Navigator.pop(dialogContext);
                      if (context.mounted) {
                        showSnack(context, 'تم تغيير كلمة المرور بنجاح');
                      }
                    } catch (e) {
                      setState(() => busy = false);
                      if (context.mounted) await showErrorSnack(context, e);
                    }
                  },
            child: const Text('حفظ'),
          ),
        ],
      ),
    ),
  );
}

/// تأكيد إجراء حساس.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'تأكيد',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}
