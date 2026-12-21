/// نماذج البيانات المطابقة لردود باكاند جامعة المشرق (تم التحقق منها فعلياً).
library;

String _s(Object? v) => v?.toString() ?? '';
String? _sn(Object? v) => v?.toString();
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
int? _in(Object? v) => v == null ? null : _i(v);
double _d(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
bool _b(Object? v) => v == true;
DateTime? _dt(Object? v) =>
    v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
Map<String, dynamic> _m(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

enum UserRole { student, lecturer, admin, finance, unknown }

UserRole roleFromString(String? value) => switch (value) {
  'student' => UserRole.student,
  'lecturer' => UserRole.lecturer,
  'admin' => UserRole.admin,
  'finance' => UserRole.finance,
  _ => UserRole.unknown,
};

String roleLabel(UserRole role) => switch (role) {
  UserRole.student => 'طالب',
  UserRole.lecturer => 'تدريسي',
  UserRole.admin => 'إدارة النظام',
  UserRole.finance => 'قسم الحسابات',
  UserRole.unknown => 'مستخدم',
};

class AppUser {
  const AppUser({
    required this.id,
    required this.universityId,
    required this.email,
    required this.fullName,
    required this.role,
    this.collegeId,
    this.departmentId,
    this.stage,
    this.section,
    this.isActive = true,
  });

  final String id;
  final String universityId;
  final String email;
  final String fullName;
  final UserRole role;
  final String? collegeId;
  final String? departmentId;
  final int? stage;
  final String? section;
  final bool isActive;

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
    id: _s(json['id']),
    universityId: _s(json['university_id']),
    email: _s(json['email']),
    fullName: _s(json['full_name']),
    role: roleFromString(_sn(json['role'])),
    collegeId: _sn(json['college_id']),
    departmentId: _sn(json['department_id']),
    stage: _in(json['stage']),
    section: _sn(json['section']),
    isActive: json['is_active'] == null ? true : _b(json['is_active']),
  );
}

class Offering {
  const Offering({
    required this.id,
    required this.courseId,
    required this.courseCode,
    required this.courseTitle,
    required this.lecturerId,
    required this.lecturerName,
    required this.semesterId,
    required this.section,
    required this.stage,
  });

  final String id;
  final String courseId;
  final String courseCode;
  final String courseTitle;
  final String lecturerId;
  final String lecturerName;
  final String semesterId;
  final String section;
  final int stage;

  factory Offering.fromJson(Map<String, dynamic> json) => Offering(
    id: _s(json['id']),
    courseId: _s(json['course_id']),
    courseCode: _s(json['course_code']),
    courseTitle: _s(json['course_title']),
    lecturerId: _s(json['lecturer_id']),
    lecturerName: _s(json['lecturer_name']),
    semesterId: _s(json['semester_id']),
    section: _s(json['section']),
    stage: _i(json['stage']),
  );
}

class ScheduleItem {
  const ScheduleItem({
    required this.id,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    required this.room,
    required this.offering,
  });

  final String id;
  final int dayOfWeek; // 0 = الأحد
  final String startTime;
  final String endTime;
  final String room;
  final Offering offering;

  factory ScheduleItem.fromJson(Map<String, dynamic> json) => ScheduleItem(
    id: _s(json['id']),
    dayOfWeek: _i(json['day_of_week']),
    startTime: _s(json['start_time']),
    endTime: _s(json['end_time']),
    room: _s(json['room']),
    offering: Offering.fromJson(_m(json['offering'])),
  );
}

const assessmentLabels = <String, String>{
  'coursework': 'السعي',
  'midterm': 'الفصلي',
  'practical': 'العملي',
  'final': 'النهائي',
};

class GradeItem {
  const GradeItem({
    required this.id,
    required this.assessmentType,
    required this.score,
    required this.maxScore,
    required this.offering,
    this.publishedAt,
  });

  final String id;
  final String assessmentType;
  final double score;
  final double maxScore;
  final Offering offering;
  final DateTime? publishedAt;

  String get label => assessmentLabels[assessmentType] ?? assessmentType;

  factory GradeItem.fromJson(Map<String, dynamic> json) => GradeItem(
    id: _s(json['id']),
    assessmentType: _s(json['assessment_type']),
    score: _d(json['score']),
    maxScore: _d(json['max_score']),
    offering: Offering.fromJson(_m(json['offering'])),
    publishedAt: _dt(json['published_at']),
  );
}

class LecturerGrade {
  const LecturerGrade({
    required this.studentId,
    required this.assessmentType,
    required this.score,
    required this.maxScore,
    required this.isPublished,
  });

  final String studentId;
  final String assessmentType;
  final double score;
  final double maxScore;
  final bool isPublished;

  factory LecturerGrade.fromJson(Map<String, dynamic> json) => LecturerGrade(
    studentId: _s(json['student_id']),
    assessmentType: _s(json['assessment_type']),
    score: _d(json['score']),
    maxScore: _d(json['max_score']),
    isPublished: _b(json['is_published']),
  );
}

class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    required this.body,
    required this.authorName,
    this.targetStage,
    this.offeringId,
    this.createdAt,
    this.expiresAt,
  });

  final String id;
  final String title;
  final String body;
  final String authorName;
  final int? targetStage;
  final String? offeringId;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  factory Announcement.fromJson(Map<String, dynamic> json) => Announcement(
    id: _s(json['id']),
    title: _s(json['title']),
    body: _s(json['body']),
    authorName: _s(json['author_name']),
    targetStage: _in(json['target_stage']),
    offeringId: _sn(json['offering_id']),
    createdAt: _dt(json['created_at']),
    expiresAt: _dt(json['expires_at']),
  );
}

class Installment {
  const Installment({
    required this.id,
    required this.sequence,
    required this.amount,
    required this.dueDate,
    required this.status,
    this.paymentId,
    this.paymentMethod,
    this.paidAt,
    this.receiptNumber,
  });

  final String id;
  final int sequence;
  final double amount;
  final DateTime? dueDate;
  final String status; // pending / paid / cancelled
  final String? paymentId;
  final String? paymentMethod;
  final DateTime? paidAt;
  final String? receiptNumber;

  bool get isPaid => status == 'paid';
  bool get isOverdue =>
      !isPaid && dueDate != null && dueDate!.isBefore(DateTime.now());

  factory Installment.fromJson(Map<String, dynamic> json) => Installment(
    id: _s(json['id']),
    sequence: _i(json['sequence']),
    amount: _d(json['amount']),
    dueDate: _dt(json['due_date']),
    status: _s(json['status']),
    paymentId: _sn(json['payment_id']),
    paymentMethod: _sn(json['payment_method']),
    paidAt: _dt(json['paid_at']),
    receiptNumber: _sn(json['receipt_number']),
  );
}

class ReceiptInfo {
  const ReceiptInfo({
    required this.number,
    required this.amount,
    this.issuedAt,
  });
  final String number;
  final double amount;
  final DateTime? issuedAt;

  factory ReceiptInfo.fromJson(Map<String, dynamic> json) => ReceiptInfo(
    number: _s(json['receipt_number']),
    amount: _d(json['amount']),
    issuedAt: _dt(json['issued_at']),
  );
}

class TuitionPlan {
  const TuitionPlan({
    required this.id,
    required this.studentId,
    required this.semesterId,
    required this.totalAmount,
    required this.currency,
    required this.status,
    required this.paidTotal,
    required this.remaining,
    required this.installments,
    this.receipts = const [],
  });

  final String id;
  final String studentId;
  final String semesterId;
  final double totalAmount;
  final String currency;
  final String status;
  final double paidTotal;
  final double remaining;
  final List<Installment> installments;
  final List<ReceiptInfo> receipts;

  Installment? get nextDue {
    for (final i in installments) {
      if (!i.isPaid) return i;
    }
    return null;
  }

  factory TuitionPlan.fromJson(Map<String, dynamic> json) => TuitionPlan(
    id: _s(json['id']),
    studentId: _s(json['student_id']),
    semesterId: _s(json['semester_id']),
    totalAmount: _d(json['total_amount']),
    currency: _s(json['currency']),
    status: _s(json['status']),
    paidTotal: _d(json['paid_total']),
    remaining: _d(json['remaining']),
    installments: [
      for (final i in (json['installments'] as List? ?? []))
        Installment.fromJson(_m(i)),
    ],
    receipts: [
      for (final r in (json['receipts'] as List? ?? []))
        ReceiptInfo.fromJson(_m(r)),
    ],
  );
}

class AttendanceSummary {
  const AttendanceSummary({
    required this.offering,
    required this.totalSessions,
    required this.attendedSessions,
    required this.missedSessions,
    required this.percentage,
  });

  final Offering offering;
  final int totalSessions;
  final int attendedSessions;
  final int missedSessions;
  final double percentage;

  factory AttendanceSummary.fromJson(Map<String, dynamic> json) =>
      AttendanceSummary(
        offering: Offering.fromJson(_m(json['offering'])),
        totalSessions: _i(json['total_sessions']),
        attendedSessions: _i(json['attended_sessions']),
        missedSessions: _i(json['missed_sessions']),
        percentage: _d(json['attendance_percentage']),
      );
}

class FinanceStudent {
  const FinanceStudent({
    required this.user,
    required this.plansCount,
    required this.totalAmount,
    required this.paidTotal,
    required this.remaining,
  });

  final AppUser user;
  final int plansCount;
  final double totalAmount;
  final double paidTotal;
  final double remaining;

  factory FinanceStudent.fromJson(Map<String, dynamic> json) => FinanceStudent(
    user: AppUser.fromJson(json),
    plansCount: _i(json['plans_count']),
    totalAmount: _d(json['total_amount']),
    paidTotal: _d(json['paid_total']),
    remaining: _d(json['remaining']),
  );
}

class Semester {
  const Semester({
    required this.id,
    required this.name,
    required this.academicYear,
    required this.term,
    required this.isCurrent,
  });

  final String id;
  final String name;
  final String academicYear;
  final int term;
  final bool isCurrent;

  factory Semester.fromJson(Map<String, dynamic> json) => Semester(
    id: _s(json['id']),
    name: _s(json['name']),
    academicYear: _s(json['academic_year']),
    term: _i(json['term']),
    isCurrent: _b(json['is_current']),
  );
}

class College {
  const College({required this.id, required this.name, required this.code});
  final String id;
  final String name;
  final String code;
  factory College.fromJson(Map<String, dynamic> json) => College(
    id: _s(json['id']),
    name: _s(json['name']),
    code: _s(json['code']),
  );
}

class Department {
  const Department({
    required this.id,
    required this.collegeId,
    required this.name,
    required this.code,
  });
  final String id;
  final String collegeId;
  final String name;
  final String code;
  factory Department.fromJson(Map<String, dynamic> json) => Department(
    id: _s(json['id']),
    collegeId: _s(json['college_id']),
    name: _s(json['name']),
    code: _s(json['code']),
  );
}

class Course {
  const Course({
    required this.id,
    required this.code,
    required this.title,
    required this.departmentId,
    required this.stage,
    required this.credits,
  });
  final String id;
  final String code;
  final String title;
  final String departmentId;
  final int stage;
  final int credits;
  factory Course.fromJson(Map<String, dynamic> json) => Course(
    id: _s(json['id']),
    code: _s(json['code']),
    title: _s(json['title']),
    departmentId: _s(json['department_id']),
    stage: _i(json['stage']),
    credits: _i(json['credits']),
  );
}

class AuditLog {
  const AuditLog({
    required this.id,
    required this.action,
    required this.entityType,
    this.entityId,
    this.createdAt,
  });
  final String id;
  final String action;
  final String entityType;
  final String? entityId;
  final DateTime? createdAt;
  factory AuditLog.fromJson(Map<String, dynamic> json) => AuditLog(
    id: _s(json['id']),
    action: _s(json['action']),
    entityType: _s(json['entity_type']),
    entityId: _sn(json['entity_id']),
    createdAt: _dt(json['created_at']),
  );
}

class AttendanceRecordInfo {
  const AttendanceRecordInfo({
    required this.id,
    required this.studentId,
    required this.studentName,
    required this.status,
    this.scannedAt,
  });
  final String id;
  final String studentId;
  final String studentName;
  final String status;
  final DateTime? scannedAt;
  factory AttendanceRecordInfo.fromJson(Map<String, dynamic> json) =>
      AttendanceRecordInfo(
        id: _s(json['id']),
        studentId: _s(json['student_id']),
        studentName: _s(json['student_name']),
        status: _s(json['status']),
        scannedAt: _dt(json['scanned_at']),
      );
}

// ---------------------------------------------------------------------------
// مساعد الذكاء الاصطناعي RAG
// ---------------------------------------------------------------------------

class AiStatus {
  const AiStatus({
    required this.available,
    required this.provider,
    required this.mode,
    required this.message,
    this.model,
  });
  final bool available;
  final String provider;
  final String mode;
  final String message;
  final String? model;
  bool get isLocal => mode == 'local-extractive';

  factory AiStatus.fromJson(Map<String, dynamic> json) => AiStatus(
    available: _b(json['available']),
    provider: _s(json['provider']),
    mode: _s(json['mode']),
    message: _s(json['message']),
    model: _sn(json['model']),
  );
}

class AiDocument {
  const AiDocument({
    required this.id,
    required this.title,
    required this.originalFilename,
    required this.extension,
    required this.sizeBytes,
    required this.visibility,
    required this.status,
    required this.chunkCount,
    this.offeringId,
    this.courseTitle,
    this.courseCode,
    this.section,
    this.ownerName,
    this.errorMessage,
    this.pageCount,
    this.createdAt,
  });
  final String id;
  final String title;
  final String originalFilename;
  final String extension;
  final int sizeBytes;
  final String visibility;
  final String status; // pending/processing/ready/failed
  final int chunkCount;
  final String? offeringId;
  final String? courseTitle;
  final String? courseCode;
  final String? section;
  final String? ownerName;
  final String? errorMessage;
  final int? pageCount;
  final DateTime? createdAt;

  bool get isReady => status == 'ready';
  bool get isProcessing => status == 'pending' || status == 'processing';
  String get statusLabel => switch (status) {
    'ready' => 'جاهز',
    'failed' => 'فشلت المعالجة',
    'processing' => 'قيد المعالجة',
    _ => 'بانتظار المعالجة',
  };

  factory AiDocument.fromJson(Map<String, dynamic> json) => AiDocument(
    id: _s(json['id']),
    title: _s(json['title']),
    originalFilename: _s(json['original_filename']),
    extension: _s(json['extension']),
    sizeBytes: _i(json['size_bytes']),
    visibility: _s(json['visibility']),
    status: _s(json['status']),
    chunkCount: _i(json['chunk_count']),
    offeringId: _sn(json['offering_id']),
    courseTitle: _sn(json['course_title']),
    courseCode: _sn(json['course_code']),
    section: _sn(json['section']),
    ownerName: _sn(json['owner_name']),
    errorMessage: _sn(json['error_message']),
    pageCount: _in(json['page_count']),
    createdAt: _dt(json['created_at']),
  );
}

class AiCitation {
  const AiCitation({
    required this.index,
    required this.documentId,
    required this.title,
    required this.originalFilename,
    required this.excerpt,
    this.pageNumber,
  });
  final int index;
  final String documentId;
  final String title;
  final String originalFilename;
  final String excerpt;
  final int? pageNumber;

  factory AiCitation.fromJson(Map<String, dynamic> json) => AiCitation(
    index: _i(json['index']),
    documentId: _s(json['document_id']),
    title: _s(json['title']),
    originalFilename: _s(json['original_filename']),
    excerpt: _s(json['excerpt']),
    pageNumber: _in(json['page_number']),
  );
}

class AiChatMessage {
  const AiChatMessage({
    required this.role,
    required this.content,
    this.citations = const [],
  });
  final String role; // user/assistant
  final String content;
  final List<AiCitation> citations;
  bool get isUser => role == 'user';

  factory AiChatMessage.fromJson(Map<String, dynamic> json) => AiChatMessage(
    role: _s(json['role']),
    content: _s(json['content']),
    citations: [
      for (final c in (json['citations'] as List? ?? []))
        AiCitation.fromJson(_m(c)),
    ],
  );
}

class AiQuizQuestion {
  const AiQuizQuestion({
    required this.question,
    required this.options,
    required this.answerIndex,
    required this.explanation,
    this.pageNumber,
  });
  final String question;
  final List<String> options;
  final int answerIndex;
  final String explanation;
  final int? pageNumber;

  factory AiQuizQuestion.fromJson(Map<String, dynamic> json) => AiQuizQuestion(
    question: _s(json['question']),
    options: [for (final o in (json['options'] as List? ?? [])) o.toString()],
    answerIndex: _i(json['answer_index']),
    explanation: _s(json['explanation']),
    pageNumber: _in(json['page_number']),
  );
}
