import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

/// شاشة مساعد الذكاء الاصطناعي RAG للطالب والتدريسي.
///
/// الطالب: يرفع ملفات خاصة به ويسأل في ملفات مواده وملفاته.
/// التدريسي: يرفع لشعبه (مرئية لطلبتها) أو ملفات خاصة ويسأل في مواده.
class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({
    super.key,
    required this.api,
    required this.isLecturer,
  });

  final ApiClient api;
  final bool isLecturer;

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final _questionController = TextEditingController();
  final _scrollController = ScrollController();

  AiStatus? _status;
  List<Offering> _offerings = const [];
  List<AiDocument> _documents = const [];
  List<AiChatMessage> _messages = const [];
  String? _offeringId; // نطاق الرفع والسؤال؛ null = ملفاتي/الكل ضمن صلاحياتي
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Timer? _pollTimer;

  ApiClient get _api => widget.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _questionController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final offeringsPath = widget.isLecturer
          ? '/lecturer/offerings'
          : '/student/offerings';
      final results = await Future.wait([
        _api.get('/ai/status'),
        _api.get(offeringsPath),
        _api.get('/ai/documents'),
        _api.get('/ai/chat-history'),
      ]);
      if (!mounted) return;
      setState(() {
        _status = AiStatus.fromJson(asMap(results[0]));
        _offerings = [
          for (final m in asMapList(results[1])) Offering.fromJson(m),
        ];
        _documents = [
          for (final m in asMapList(results[2])) AiDocument.fromJson(m),
        ];
        _messages = [
          for (final m in asMapList(results[3])) AiChatMessage.fromJson(m),
        ];
        _loading = false;
        _error = null;
      });
      _schedulePoll();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.message : 'حدث خطأ غير متوقع.';
      });
    }
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    if (_documents.any((d) => d.isProcessing)) {
      _pollTimer = Timer(const Duration(seconds: 3), () => _load(silent: true));
    }
  }

  Future<void> _pickAndUpload() async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'docx', 'pptx', 'txt'],
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty) {
        showSnack(context, 'الملف المختار فارغ.', error: true);
        return;
      }
      setState(() => _busy = true);
      await _api.postFile(
        '/ai/documents',
        field: 'file',
        filename: picked.name,
        bytes: bytes,
        fields: {'offering_id': ?_offeringId},
      );
      if (!mounted) return;
      showSnack(context, 'تم رفع الملف وبدأت معالجته.');
      await _load(silent: true);
    } catch (e) {
      if (mounted) await showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _ask() async {
    final question = _questionController.text.trim();
    if (question.length < 2 || _busy) return;
    setState(() {
      _busy = true;
      _messages = [
        ..._messages,
        AiChatMessage(role: 'user', content: question),
      ];
      _questionController.clear();
    });
    _scrollToBottom();
    try {
      final data = asMap(
        await _api.post('/ai/ask', {
          'question': question,
          if (_offeringId != null) 'offering_id': _offeringId,
        }, const Duration(seconds: 90)),
      );
      if (!mounted) return;
      setState(() {
        _messages = [
          ..._messages,
          AiChatMessage(
            role: 'assistant',
            content: data['answer']?.toString() ?? '',
            citations: [
              for (final c in (data['citations'] as List? ?? []))
                AiCitation.fromJson(Map<String, dynamic>.from(c as Map)),
            ],
          ),
        ];
      });
      _scrollToBottom();
    } catch (e) {
      if (mounted) await showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _summarize(AiDocument doc) async {
    setState(() => _busy = true);
    try {
      final data = asMap(
        await _api.post(
          '/ai/documents/${doc.id}/summarize',
          null,
          const Duration(seconds: 90),
        ),
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('ملخص: ${doc.title}'),
          content: SingleChildScrollView(
            child: SelectableText(data['summary']?.toString() ?? ''),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) await showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _quiz(AiDocument doc) async {
    setState(() => _busy = true);
    try {
      final data = asMap(
        await _api.post('/ai/documents/${doc.id}/quiz', {
          'count': 5,
        }, const Duration(seconds: 90)),
      );
      if (!mounted) return;
      final questions = [
        for (final q in (data['questions'] as List? ?? []))
          AiQuizQuestion.fromJson(Map<String, dynamic>.from(q as Map)),
      ];
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _QuizScreen(title: doc.title, questions: questions),
        ),
      );
    } catch (e) {
      if (mounted) await showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(AiDocument doc) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الملف؟'),
        content: Text('سيُحذف «${doc.title}» ومقاطعه من المساعد نهائياً.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _api.delete('/ai/documents/${doc.id}');
      if (!mounted) return;
      showSnack(context, 'تم حذف الملف.');
      await _load(silent: true);
    } catch (e) {
      if (mounted) await showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reprocess(AiDocument doc) async {
    setState(() => _busy = true);
    try {
      await _api.post('/ai/documents/${doc.id}/reprocess');
      if (!mounted) return;
      showSnack(context, 'بدأت إعادة معالجة الملف.');
      await _load(silent: true);
    } catch (e) {
      if (mounted) await showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView();
    if (_error != null) {
      return ErrorView(message: _error!, onRetry: _load);
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          if (_status != null && _status!.isLocal) _localModeBanner(),
          _uploadCard(),
          const SectionTitle('ملفات المحاضرات'),
          if (_documents.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: EmptyView(
                message: 'لا ملفات بعد. ارفع ملف محاضرة ليبدأ المساعد.',
                icon: Icons.folder_open_outlined,
              ),
            )
          else
            for (final doc in _documents) _documentCard(doc),
          const SectionTitle('اسأل المساعد'),
          if (_messages.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'اسأل عن محتوى ملفاتك وموادك، وستصلك الإجابة مع مصادرها.',
                style: TextStyle(color: Colors.grey),
              ),
            ),
          for (final message in _messages) _messageBubble(message),
          if (_busy) const LinearProgressIndicator(color: AppColors.navy),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _questionController,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _ask(),
                  decoration: const InputDecoration(
                    hintText: 'اكتب سؤالك عن المحاضرة…',
                    prefixIcon: Icon(Icons.psychology_outlined),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _busy ? null : _ask,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(56, 56),
                  padding: EdgeInsets.zero,
                ),
                child: const Icon(Icons.send),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _localModeBanner() {
    return Card(
      color: const Color(0xFFFFFBEB),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, color: AppColors.warning),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _status!.message,
                style: const TextStyle(fontSize: 13.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _uploadCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'رفع ملف محاضرة',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.isLecturer
                  ? 'اختر المادة ليصل الملف لطلبة الشعبة، أو اتركه ملفاً خاصاً بك. '
                        'الأنواع المدعومة: PDF وDOCX وPPTX وTXT.'
                  : 'ملفاتك خاصة بك وحدك، والسؤال يشملها مع ملفات موادك. '
                        'الأنواع المدعومة: PDF وDOCX وPPTX وTXT.',
              style: TextStyle(color: Colors.grey.shade700, fontSize: 13.5),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: _offeringId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'المادة / نطاق السؤال',
                prefixIcon: Icon(Icons.menu_book_outlined),
              ),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text(
                    widget.isLecturer
                        ? 'ملف خاص / كل موادي عند السؤال'
                        : 'ملف خاص / كل موادي عند السؤال',
                  ),
                ),
                for (final offering in _offerings)
                  DropdownMenuItem<String?>(
                    value: offering.id,
                    child: Text(
                      '${offering.courseTitle} (${offering.courseCode}) — شعبة ${offering.section}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _offeringId = value),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : _pickAndUpload,
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('اختيار ملف ورفعه'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _documentCard(AiDocument doc) {
    final color = switch (doc.status) {
      'ready' => AppColors.success,
      'failed' => AppColors.danger,
      _ => AppColors.warning,
    };
    final subtitle = [
      doc.originalFilename,
      if (doc.courseTitle != null)
        '${doc.courseTitle} — شعبة ${doc.section ?? ''}',
      if (doc.visibility == 'private') 'ملف خاص',
      if (doc.pageCount != null) '${doc.pageCount} صفحة/شريحة',
      if (doc.isReady) '${doc.chunkCount} مقطع',
    ].join(' • ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.description_outlined, color: AppColors.navy),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    doc.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
                StatusChip(label: doc.statusLabel, color: color),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
            ),
            if (doc.status == 'failed' && doc.errorMessage != null) ...[
              const SizedBox(height: 6),
              Text(
                doc.errorMessage!,
                style: const TextStyle(color: AppColors.danger, fontSize: 13),
              ),
            ],
            if (doc.isProcessing) ...[
              const SizedBox(height: 10),
              const LinearProgressIndicator(color: AppColors.navy),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: (_busy || !doc.isReady)
                      ? null
                      : () => _summarize(doc),
                  icon: const Icon(Icons.summarize_outlined),
                  label: const Text('تلخيص'),
                ),
                OutlinedButton.icon(
                  onPressed: (_busy || !doc.isReady) ? null : () => _quiz(doc),
                  icon: const Icon(Icons.quiz_outlined),
                  label: const Text('أسئلة مراجعة'),
                ),
                if (doc.status == 'failed')
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _reprocess(doc),
                    icon: const Icon(Icons.refresh),
                    label: const Text('إعادة المعالجة'),
                  ),
                IconButton(
                  tooltip: 'حذف الملف',
                  onPressed: _busy ? null : () => _delete(doc),
                  icon: const Icon(
                    Icons.delete_outline,
                    color: AppColors.danger,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _messageBubble(AiChatMessage message) {
    final isUser = message.isUser;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.88,
        ),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isUser ? AppColors.navy : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: isUser ? null : Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              message.content,
              style: TextStyle(
                color: isUser ? Colors.white : Colors.black87,
                height: 1.55,
              ),
            ),
            if (message.citations.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text(
                'المصادر:',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.navy,
                ),
              ),
              for (final citation in message.citations)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 8),
                  title: Text(
                    '[${citation.index}] ${citation.title}'
                    '${citation.pageNumber != null ? ' — صفحة ${citation.pageNumber}' : ''}',
                    style: const TextStyle(fontSize: 13.5),
                  ),
                  subtitle: Text(
                    citation.originalFilename,
                    style: const TextStyle(fontSize: 12),
                  ),
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        citation.excerpt,
                        style: TextStyle(
                          color: Colors.grey.shade800,
                          fontSize: 13,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// أسئلة مراجعة تفاعلية من ملف محاضرة.
class _QuizScreen extends StatefulWidget {
  const _QuizScreen({required this.title, required this.questions});
  final String title;
  final List<AiQuizQuestion> questions;

  @override
  State<_QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<_QuizScreen> {
  final Map<int, int> _answers = {};

  @override
  Widget build(BuildContext context) {
    final answered = _answers.length;
    final correct = _answers.entries
        .where((e) => widget.questions[e.key].answerIndex == e.value)
        .length;
    return Scaffold(
      appBar: AppBar(title: Text('أسئلة مراجعة: ${widget.title}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'أجبت عن $answered من ${widget.questions.length} — الصحيحة: $correct',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.navy,
                  fontSize: 16,
                ),
              ),
            ),
          ),
          for (var i = 0; i < widget.questions.length; i++)
            _questionCard(i, widget.questions[i]),
        ],
      ),
    );
  }

  Widget _questionCard(int index, AiQuizQuestion question) {
    final selected = _answers[index];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${index + 1}. ${question.question}',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 10),
            for (var o = 0; o < question.options.length; o++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton(
                  onPressed: selected == null
                      ? () => setState(() => _answers[index] = o)
                      : null,
                  style: OutlinedButton.styleFrom(
                    alignment: Alignment.centerRight,
                    backgroundColor: selected == null
                        ? null
                        : o == question.answerIndex
                        ? AppColors.success.withValues(alpha: 0.12)
                        : o == selected
                        ? AppColors.danger.withValues(alpha: 0.12)
                        : null,
                    foregroundColor: Colors.black87,
                  ),
                  child: Text(question.options[o]),
                ),
              ),
            if (selected != null) ...[
              Text(
                selected == question.answerIndex
                    ? 'إجابة صحيحة.'
                    : 'الإجابة الصحيحة: ${question.options[question.answerIndex]}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: selected == question.answerIndex
                      ? AppColors.success
                      : AppColors.danger,
                ),
              ),
              if (question.explanation.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  question.explanation,
                  style: TextStyle(color: Colors.grey.shade800, height: 1.5),
                ),
              ],
              if (question.pageNumber != null)
                Text(
                  'المصدر: صفحة ${question.pageNumber}',
                  style: const TextStyle(fontSize: 12.5, color: Colors.grey),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
