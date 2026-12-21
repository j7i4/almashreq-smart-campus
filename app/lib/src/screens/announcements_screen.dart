import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

/// قائمة الإعلانات المستهدفة للمستخدم الحالي.
class AnnouncementsList extends StatelessWidget {
  const AnnouncementsList({super.key, required this.api, this.limit});
  final ApiClient api;
  final int? limit;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<Announcement>>(
      load: () async {
        final data = await api.get('/announcements');
        final all = [for (final m in asMapList(data)) Announcement.fromJson(m)];
        return limit == null ? all : all.take(limit!).toList();
      },
      isEmpty: (list) => list.isEmpty,
      emptyMessage: 'لا توجد إعلانات حالياً',
      builder: (context, list, refresh) => ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
        itemCount: list.length,
        itemBuilder: (context, index) =>
            AnnouncementCard(announcement: list[index]),
      ),
    );
  }
}

class AnnouncementCard extends StatelessWidget {
  const AnnouncementCard({super.key, required this.announcement});
  final Announcement announcement;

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
                const Icon(Icons.campaign_outlined, color: AppColors.gold),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    announcement.title,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(announcement.body, style: const TextStyle(height: 1.6)),
            const SizedBox(height: 10),
            Text(
              '${announcement.authorName} • ${formatDateTime(announcement.createdAt)}'
              '${announcement.targetStage != null ? ' • المرحلة ${announcement.targetStage}' : ''}',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// نموذج نشر إعلان (تدريسي/إدارة). إن مُرّرت مواد التدريسي أمكن الاستهداف بمادة.
Future<bool> showCreateAnnouncementDialog(
  BuildContext context,
  ApiClient api, {
  List<Offering> offerings = const [],
}) async {
  final title = TextEditingController();
  final body = TextEditingController();
  final formKey = GlobalKey<FormState>();
  String? offeringId;
  var busy = false;

  final created = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('نشر إعلان'),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: title,
                  decoration: const InputDecoration(labelText: 'عنوان الإعلان'),
                  validator: (v) => (v == null || v.trim().length < 2)
                      ? 'أدخل عنواناً'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: body,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: 'نص الإعلان'),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'أدخل نص الإعلان'
                      : null,
                ),
                if (offerings.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: offeringId,
                    decoration: const InputDecoration(labelText: 'الاستهداف'),
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('عام (حسب القسم/المرحلة)'),
                      ),
                      for (final o in offerings)
                        DropdownMenuItem(
                          value: o.id,
                          child: Text(
                            'طلبة ${o.courseTitle} — شعبة ${o.section}',
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => offeringId = v),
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
                      await api.post('/announcements', {
                        'title': title.text.trim(),
                        'body': body.text.trim(),
                        'offering_id': ?offeringId,
                      });
                      if (dialogContext.mounted) {
                        Navigator.pop(dialogContext, true);
                      }
                    } catch (e) {
                      setState(() => busy = false);
                      if (context.mounted) await showErrorSnack(context, e);
                    }
                  },
            child: const Text('نشر'),
          ),
        ],
      ),
    ),
  );
  return created ?? false;
}
