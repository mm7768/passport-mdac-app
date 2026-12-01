import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'mdac_human_review.dart';
import 'human_query_review.dart';
import 'visit_pass_schedule_dialog.dart';
import 'customer_bundle_exporter.dart';
import 'customer_excel_exporter.dart';
import 'supabase_gateway.dart';
import 'features/batches/batch_models.dart';
import 'features/batches/batches_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SupabaseGateway.initialize();
  runApp(const MdacPilotApp());
}

class MdacPilotApp extends StatefulWidget {
  const MdacPilotApp({super.key});

  @override
  State<MdacPilotApp> createState() => _MdacPilotAppState();
}

class _MdacPilotAppState extends State<MdacPilotApp> {
  final DemoRepository repository = DemoRepository();
  bool signedIn = false;
  bool restoring = true;
  String signedInName = '';
  UserRole signedInRole = UserRole.owner;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    final session = await SupabaseGateway.restoreSession();
    if (!mounted) return;
    if (session != null) {
      final syncError = await repository.syncCustomersFromSupabase();
      final batchSyncError = await repository.syncOcrBatchesFromSupabase();
      final ocrResultSyncError = await repository.syncOcrResultsFromSupabase();
      final automationSyncError = await repository
          .syncAutomationTasksFromSupabase();
      final mdacSettingsSyncError = await repository
          .syncMdacSettingsFromSupabase();
      final gmailSettingsSyncError = await repository
          .syncGmailSettingsFromSupabase();
      final membershipSyncError = await repository
          .syncMdacBatchMembershipsFromSupabase();
      final activeBatchesSyncError = await repository
          .syncActiveBatchesFromSupabase();
      if (syncError != null) repository.auditEvents.insert(0, syncError);
      if (batchSyncError != null)
        repository.auditEvents.insert(0, batchSyncError);
      if (ocrResultSyncError != null)
        repository.auditEvents.insert(0, ocrResultSyncError);
      if (automationSyncError != null)
        repository.auditEvents.insert(0, automationSyncError);
      if (mdacSettingsSyncError != null)
        repository.auditEvents.insert(0, mdacSettingsSyncError);
      if (gmailSettingsSyncError != null)
        repository.auditEvents.insert(0, gmailSettingsSyncError);
      if (membershipSyncError != null)
        repository.auditEvents.insert(0, membershipSyncError);
      if (activeBatchesSyncError != null)
        repository.auditEvents.insert(0, activeBatchesSyncError);
      if (!mounted) return;
      signedIn = true;
      signedInName = session.name;
      signedInRole = session.role == 'OWNER'
          ? UserRole.owner
          : UserRole.operator;
    }
    if (mounted) setState(() => restoring = false);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'MDAC Desk',
      theme: AppTheme.light(),
      home: restoring
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : signedIn
          ? MdacShell(
              repository: repository,
              userName: signedInName,
              role: signedInRole,
              onSignOut: () async {
                await SupabaseGateway.signOut();
                if (mounted) setState(() => signedIn = false);
              },
            )
          : LoginScreen(
              onLogin: (name, role) async {
                final syncError = await repository.syncCustomersFromSupabase();
                final batchSyncError = await repository
                    .syncOcrBatchesFromSupabase();
                final ocrResultSyncError = await repository
                    .syncOcrResultsFromSupabase();
                final automationSyncError = await repository
                    .syncAutomationTasksFromSupabase();
                final mdacSettingsSyncError = await repository
                    .syncMdacSettingsFromSupabase();
                final gmailSettingsSyncError = await repository
                    .syncGmailSettingsFromSupabase();
                final membershipSyncError = await repository
                    .syncMdacBatchMembershipsFromSupabase();
                final activeBatchesSyncError = await repository
                    .syncActiveBatchesFromSupabase();
                if (syncError != null) {
                  repository.auditEvents.insert(0, syncError);
                }
                if (batchSyncError != null) {
                  repository.auditEvents.insert(0, batchSyncError);
                }
                if (ocrResultSyncError != null) {
                  repository.auditEvents.insert(0, ocrResultSyncError);
                }
                if (automationSyncError != null) {
                  repository.auditEvents.insert(0, automationSyncError);
                }
                if (mdacSettingsSyncError != null) {
                  repository.auditEvents.insert(0, mdacSettingsSyncError);
                }
                if (gmailSettingsSyncError != null) {
                  repository.auditEvents.insert(0, gmailSettingsSyncError);
                }
                if (membershipSyncError != null) {
                  repository.auditEvents.insert(0, membershipSyncError);
                }
                if (activeBatchesSyncError != null) {
                  repository.auditEvents.insert(0, activeBatchesSyncError);
                }
                if (!mounted) return;
                setState(() {
                  signedIn = true;
                  signedInName = name;
                  signedInRole = role;
                });
              },
            ),
    );
  }
}

class AppTheme {
  static const ink = Color(0xFF12383E);
  static const deep = Color(0xFF073B43);
  static const teal = Color(0xFF138A8A);
  static const mint = Color(0xFFDDF3EB);
  static const orange = Color(0xFFF3A25E);
  static const canvas = Color(0xFFF4F7F6);
  static const muted = Color(0xFF708287);
  static const line = Color(0xFFE2EAE8);
  static const danger = Color(0xFFD9635D);
  static const warning = Color(0xFFE3A228);

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: teal,
      brightness: Brightness.light,
      primary: teal,
      surface: Colors.white,
      error: danger,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: canvas,
      fontFamily: 'Arial',
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.w800,
          color: ink,
          height: 1.12,
        ),
        headlineMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w800,
          color: ink,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: ink,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: ink,
        ),
        bodyLarge: TextStyle(fontSize: 15, color: ink, height: 1.35),
        bodyMedium: TextStyle(fontSize: 13, color: muted, height: 1.35),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: teal, width: 1.5),
        ),
        labelStyle: const TextStyle(color: muted),
        hintStyle: const TextStyle(color: Color(0xFFA2AFB0)),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: mint,
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
        ),
      ),
      dividerTheme: const DividerThemeData(color: line, thickness: 1, space: 1),
    );
  }
}

enum UserRole { owner, operator }

enum AppSection { overview, customers, tasks, settings }

enum TaskType { mdacRegistration, gmailPin, registrationCheck, visitPassCheck }

enum TaskStatus {
  queued,
  running,
  succeeded,
  partialSuccess,
  failed,
  cancelled,
  needsReview,
}

bool _isInProgressTaskStatus(TaskStatus status) {
  return status == TaskStatus.queued ||
      status == TaskStatus.running ||
      status == TaskStatus.needsReview;
}

const customerGenderOptions = <String>['男', '女'];
const customerBusinessStatusOptions = <String>[
  'PENDING',
  'MDAC_REGISTERING',
  'MDAC_REGISTERED',
  'PIN_PENDING',
  'PIN_RECEIVED',
  'REGISTRATION_CHECKED',
  'VISIT_PASS_CHECKED',
  'VISIT_PASS_NOT_FOUND',
  'ACTION_REQUIRED',
  'ARCHIVED',
];

const customerCreatedDateFilters = <String>[
  '全部日期',
  '今天',
  '最近 7 天',
  '最近 30 天',
  '自定义范围',
];

DateTime _dateOnly(DateTime value) =>
    DateTime(value.toLocal().year, value.toLocal().month, value.toLocal().day);

bool matchesCustomerCreatedDateFilter(
  DateTime createdAt,
  String filter, {
  DateTime? today,
  DateTimeRange? customRange,
}) {
  if (filter == '全部日期') return true;
  final currentDay = _dateOnly(today ?? DateTime.now());
  final createdDay = _dateOnly(createdAt);
  if (filter == '今天') return createdDay == currentDay;
  if (filter == '最近 7 天') {
    final firstDay = currentDay.subtract(const Duration(days: 6));
    return !createdDay.isBefore(firstDay) && !createdDay.isAfter(currentDay);
  }
  if (filter == '最近 30 天') {
    final firstDay = currentDay.subtract(const Duration(days: 29));
    return !createdDay.isBefore(firstDay) && !createdDay.isAfter(currentDay);
  }
  if (filter == '自定义范围' && customRange != null) {
    final start = _dateOnly(customRange.start);
    final end = _dateOnly(customRange.end);
    return !createdDay.isBefore(start) && !createdDay.isAfter(end);
  }
  return true;
}

class Customer {
  Customer({
    required this.id,
    required this.fullName,
    required this.passportNumber,
    required this.dateOfBirth,
    required this.placeOfBirth,
    required this.nationality,
    required this.gender,
    required this.passportExpiryDate,
    required this.businessStatus,
    required this.createdAt,
    required this.createdBy,
    this.deletedAt,
    this.pin,
    this.registrationNumber,
    this.lastSummary,
    this.passportImagePath,
  });

  final String id;
  String fullName;
  String passportNumber;
  String dateOfBirth;
  String placeOfBirth;
  String nationality;
  String gender;
  String passportExpiryDate;
  String businessStatus;
  DateTime createdAt;
  String createdBy;
  DateTime? deletedAt;
  String? pin;
  String? registrationNumber;
  String? lastSummary;
  String? passportImagePath;

  bool get isDeleted => deletedAt != null;
  bool get hasMdacFields => [
    fullName,
    passportNumber,
    dateOfBirth,
    placeOfBirth,
    nationality,
    gender,
    passportExpiryDate,
  ].every((value) => value.trim().isNotEmpty);

  bool get hasQueryFields =>
      [passportNumber, nationality].every((value) => value.trim().isNotEmpty);
}

class OcrDraft {
  OcrDraft({
    required this.id,
    required this.sourceLabel,
    required this.sourceIndex,
    required this.fullName,
    required this.passportNumber,
    required this.dateOfBirth,
    required this.placeOfBirth,
    required this.nationality,
    required this.gender,
    required this.passportExpiryDate,
    required this.confidence,
    this.passportImagePath,
  });

  final String id;
  final String sourceLabel;
  final String sourceIndex;
  String fullName;
  String passportNumber;
  String dateOfBirth;
  String placeOfBirth;
  String nationality;
  String gender;
  String passportExpiryDate;
  double confidence;
  final String? passportImagePath;

  bool get isLowConfidence => confidence < 0.9;
  bool get isComplete => [
    fullName,
    passportNumber,
    dateOfBirth,
    placeOfBirth,
    nationality,
    gender,
    passportExpiryDate,
  ].every((value) => value.trim().isNotEmpty);
}

enum UploadStatus { selecting, uploading, uploaded, failed }

class UploadRecord {
  UploadRecord({
    required this.id,
    required this.fileName,
    required this.isPdf,
    required this.sizeBytes,
    required this.createdAt,
    this.status = UploadStatus.uploading,
    this.progress = 0,
    this.batchId,
    this.filePath,
    this.errorMessage,
    this.retryBytes,
  });

  final String id;
  final String fileName;
  final bool isPdf;
  final int sizeBytes;
  final DateTime createdAt;
  UploadStatus status;
  double progress;
  String? batchId;
  String? filePath;
  String? errorMessage;
  Uint8List? retryBytes;

  String get fingerprint => '$fileName:$sizeBytes';
  bool get isFinished =>
      status == UploadStatus.uploaded || status == UploadStatus.failed;
}

class PickAndUploadResult {
  const PickAndUploadResult({
    required this.totalSelected,
    required this.successCount,
    required this.errors,
  });

  final int totalSelected;
  final int successCount;
  final List<String> errors;

  bool get isAllSuccess => successCount == totalSelected && errors.isEmpty;
  bool get hasPartialSuccess => successCount > 0 && errors.isNotEmpty;
  bool get isAllFailed => successCount == 0 && errors.isNotEmpty;
}

class AutomationTask {
  AutomationTask({
    required this.id,
    required this.type,
    required this.customerIds,
    required this.createdAt,
    required this.createdBy,
    this.entryDate,
    this.exitDate,
    this.scheduledFor,
    this.status = TaskStatus.queued,
    this.successCount = 0,
    this.failedCount = 0,
    this.totalCountOverride,
    this.note = '',
    this.items = const <Map<String, dynamic>>[],
  });

  final String id;
  final TaskType type;
  final List<String> customerIds;
  final DateTime createdAt;
  final String createdBy;
  final DateTime? entryDate;
  final DateTime? exitDate;
  final DateTime? scheduledFor;
  TaskStatus status;
  int successCount;
  int failedCount;
  final int? totalCountOverride;
  String note;
  final List<Map<String, dynamic>> items;

  int get needsReviewCount =>
      items.where((it) => it['status'] == 'NEEDS_REVIEW').length;
  int get totalCount {
    if (totalCountOverride != null && totalCountOverride! > 0) {
      return totalCountOverride!;
    }
    if (customerIds.isNotEmpty) return customerIds.length;
    if (items.isNotEmpty) return items.length;
    final sum = successCount + failedCount;
    return sum > 0 ? sum : 0;
  }
  int get completedCount =>
      successCount + failedCount + (status == TaskStatus.needsReview ? needsReviewCount : 0);
  double get progress =>
      totalCount == 0 ? 0 : (completedCount / totalCount).clamp(0.0, 1.0);

  List<String> get succeededCustomerIds {
    if (items.isNotEmpty) {
      return items
          .where((it) => it['status'] == 'SUCCEEDED')
          .map((it) => it['customer_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toList();
    }
    return const <String>[];
  }

  List<String> get uncompletedCustomerIds {
    if (items.isNotEmpty) {
      return items
          .where((it) => it['status'] != 'SUCCEEDED')
          .map((it) => it['customer_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toList();
    }
    return const <String>[];
  }

  bool get hasPartialFailures =>
      successCount > 0 &&
      (failedCount > 0 ||
          needsReviewCount > 0 ||
          status == TaskStatus.needsReview ||
          status == TaskStatus.partialSuccess);

  bool get canSplitTask =>
      totalCount > 1 &&
      (uncompletedCustomerIds.isNotEmpty || failedCount > 0 || needsReviewCount > 0) &&
      successCount > 0;
}

class CustomerHardDeletePreview {
  const CustomerHardDeletePreview({
    required this.customerId,
    required this.exists,
    required this.canDelete,
    required this.blockedReasons,
    required this.storageObjectCount,
    required this.recordCounts,
  });

  final String customerId;
  final bool exists;
  final bool canDelete;
  final List<String> blockedReasons;
  final int storageObjectCount;
  final Map<String, dynamic> recordCounts;

  factory CustomerHardDeletePreview.fromJson(Map<String, dynamic> json) {
    final reasons = json['blocked_reasons'];
    final counts = json['record_counts'];
    return CustomerHardDeletePreview(
      customerId: json['customer_id']?.toString() ?? '',
      exists: json['exists'] == true,
      canDelete: json['can_delete'] == true,
      blockedReasons: reasons is List
          ? reasons.map((item) => item.toString()).toList(growable: false)
          : const <String>[],
      storageObjectCount:
          int.tryParse(json['storage_object_count']?.toString() ?? '') ?? 0,
      recordCounts: counts is Map
          ? Map<String, dynamic>.from(counts)
          : const <String, dynamic>{},
    );
  }
}

class CustomerHardDeleteBlocker {
  const CustomerHardDeleteBlocker({
    required this.customerId,
    required this.reasons,
  });

  final String customerId;
  final List<String> reasons;

  factory CustomerHardDeleteBlocker.fromJson(Map<String, dynamic> json) {
    final rawReasons = json['reasons'];
    return CustomerHardDeleteBlocker(
      customerId: json['customer_id']?.toString() ?? '',
      reasons: rawReasons is List
          ? rawReasons.map((item) => item.toString()).toList(growable: false)
          : const <String>[],
    );
  }
}

class CustomerHardDeleteOutcome {
  const CustomerHardDeleteOutcome({
    required this.created,
    this.jobId,
    this.blocked = const <CustomerHardDeleteBlocker>[],
    this.customerCount = 0,
    this.storageObjectCount = 0,
  });

  final bool created;
  final String? jobId;
  final List<CustomerHardDeleteBlocker> blocked;
  final int customerCount;
  final int storageObjectCount;
}

class MdacBatchMembership {
  const MdacBatchMembership({
    required this.batchId,
    required this.name,
    required this.createdAt,
    required this.customerIds,
  });

  final String batchId;
  final String name;
  final DateTime createdAt;
  final List<String> customerIds;

  factory MdacBatchMembership.fromMap(Map<String, dynamic> map) {
    final rawIds = map['customer_ids'];

    return MdacBatchMembership(
      batchId: map['batch_id'].toString(),
      name: (map['name']?.toString().trim().isNotEmpty ?? false)
          ? map['name'].toString().trim()
          : '1',
      createdAt: DateTime.parse(map['created_at'].toString()),
      customerIds: rawIds is List
          ? rawIds.map((e) => e.toString()).toList(growable: false)
          : const <String>[],
    );
  }
}

const johorStateCode = '01';
const defaultJohorCityCode = '0100';
const johorCityCodes = <String, String>{
  '0100': 'JOHOR',
  '0101': 'ASAHAN, JOHOR',
  '0102': 'AYER BALOI',
  '0103': 'AYER HITAM',
  '0104': 'BAKRI',
  '0105': 'BATU ANAM',
  '0106': 'BATU PAHAT',
  '0107': 'BEKOK',
  '0108': 'BENUT',
  '0109': 'BUKIT GAMBIR',
  '0110': 'BUKIT PASIR',
  '0111': 'CHAAH',
  '0112': 'ENDAU',
  '0113': 'GELANG PATAH',
  '0114': 'GEMAS',
  '0115': 'GERSEK',
  '0116': 'G. TAIB ANDAK',
  '0117': 'JEMENTAH',
  '0118': 'JOHOR BAHRU',
  '0119': 'KAHANG',
  '0120': 'KLUANG',
  '0121': 'KG KNGAN T DR',
  '0122': 'KOTA TINGGI',
  '0123': 'KUKUP',
  '0124': 'KULAI',
  '0125': 'LABIS',
  '0126': 'LAYANG-LAYANG',
  '0127': 'MASAI',
  '0128': 'MERSING',
  '0129': 'MUAR',
  '0130': 'PAGOH',
  '0131': 'PALOH',
  '0132': 'PANCHOR',
  '0133': 'PARIT JAWA',
  '0134': 'PARIT RAJA',
  '0135': 'PARIT SULONG',
  '0136': 'PASIR GUDANG',
  '0137': 'PEKAN NANAS',
  '0138': 'PENGERANG',
  '0139': 'PONTIAN',
  '0140': 'RENGIT',
  '0141': 'SEGAMAT',
  '0142': 'SKUDAI',
  '0143': 'SEMERAH',
  '0144': 'SENAI',
  '0145': 'SENGGARANG',
  '0146': 'SIMPANG RENGGAM',
  '0147': 'SUNGAI MATI',
  '0148': 'TANGKAK',
  '0149': 'ULU TIRAM',
  '0150': 'YONG PENG',
  '0151': 'SAGIL',
  '0157': 'BUKIT KEPONG',
  '0177': 'LENGA',
  '0191': 'SUNGAI BALANG',
  '0192': 'GEMAS BARU',
  '0193': 'RENGGAM',
  '0194': 'BANDAR PENAWAR',
  '0195': 'LEDANG',
  '0196': 'ISKANDAR PUTERI',
  '0197': 'KULAI JAYA',
  '0198': 'KANGKAR PULAI',
};

class MdacSettings {
  const MdacSettings({
    required this.mdacEmail,
    required this.mdacPhone,
    required this.regionCode,
    required this.travelMode,
    required this.embarkCountry,
    required this.vessel,
    required this.accommodationStay,
    required this.address1,
    required this.address2,
    required this.stateCode,
    required this.cityCode,
    required this.postcode,
    required this.pobMode,
    this.updatedAt,
  });

  factory MdacSettings.defaults() => const MdacSettings(
    mdacEmail: '',
    mdacPhone: '',
    regionCode: '60',
    travelMode: '2',
    embarkCountry: '',
    vessel: '',
    accommodationStay: '02',
    address1: '',
    address2: '',
    stateCode: johorStateCode,
    cityCode: defaultJohorCityCode,
    postcode: '',
    pobMode: 'NATIONALITY',
  );

  factory MdacSettings.fromMap(Map<String, dynamic> row) {
    String read(String key, [String fallback = '']) =>
        row[key]?.toString() ?? fallback;
    return MdacSettings(
      mdacEmail: read('mdac_email'),
      mdacPhone: read('mdac_phone'),
      regionCode: read('region_code', '60'),
      travelMode: read('travel_mode', '2'),
      embarkCountry: read('embark_country').toUpperCase(),
      vessel: read('vessel'),
      accommodationStay: read('accommodation_stay', '02'),
      address1: read('address1'),
      address2: read('address2'),
      stateCode: read('state_code'),
      cityCode: read('city_code'),
      postcode: read('postcode'),
      pobMode: read('pob_mode', 'NATIONALITY'),
      updatedAt: DateTime.tryParse(row['updated_at']?.toString() ?? ''),
    );
  }

  final String mdacEmail;
  final String mdacPhone;
  final String regionCode;
  final String travelMode;
  final String embarkCountry;
  final String vessel;
  final String accommodationStay;
  final String address1;
  final String address2;
  final String stateCode;
  final String cityCode;
  final String postcode;
  final String pobMode;
  final DateTime? updatedAt;

  bool get isComplete => [
    mdacEmail,
    mdacPhone,
    regionCode,
    travelMode,
    embarkCountry,
    vessel,
    accommodationStay,
    address1,
    stateCode,
    cityCode,
    postcode,
    pobMode,
  ].every((value) => value.trim().isNotEmpty);

  Map<String, dynamic> toRpcParams() => {
    'mdacEmail': mdacEmail.trim(),
    'mdacPhone': mdacPhone.trim(),
    'regionCode': regionCode.trim(),
    'travelMode': travelMode.trim(),
    'embarkCountry': embarkCountry.trim().toUpperCase(),
    'vessel': vessel.trim(),
    'accommodationStay': accommodationStay.trim(),
    'address1': address1.trim(),
    'address2': address2.trim(),
    'stateCode': stateCode.trim(),
    'cityCode': cityCode.trim(),
    'postcode': postcode.trim(),
    'pobMode': pobMode.trim().toUpperCase(),
  };
}

class GmailSettings {
  const GmailSettings({
    required this.gmailAddress,
    this.credentialConfigured = false,
    this.updatedAt,
  });

  factory GmailSettings.defaults() => const GmailSettings(gmailAddress: '');

  factory GmailSettings.fromMap(Map<String, dynamic> row) {
    return GmailSettings(
      gmailAddress: row['gmail_address']?.toString().trim().toLowerCase() ?? '',
      credentialConfigured: row['credential_configured'] == true,
      updatedAt: DateTime.tryParse(row['updated_at']?.toString() ?? ''),
    );
  }

  final String gmailAddress;
  final bool credentialConfigured;
  final DateTime? updatedAt;

  bool get isComplete => gmailAddress.trim().isNotEmpty && credentialConfigured;
}

class DemoRepository extends ChangeNotifier {
  DemoRepository() {
    mdacSettings = MdacSettings.defaults();
    gmailSettings = GmailSettings.defaults();
    _seed();
  }

  final List<Customer> customers = [];
  final List<OcrDraft> ocrDrafts = [];
  final List<AutomationTask> tasks = [];
  final List<AutomationTask> historyTasks = [];
  final List<Map<String, dynamic>> scheduledVisitPassBatches = [];
  final List<MdacBatchMembership> mdacBatchMemberships = [];
  final List<AppOperationalBatch> activeBatches = [];
  bool activeBatchesLoading = false;
  String? activeBatchesError;
  bool isLoadingHistory = false;
  int historyPage = 0;
  bool hasMoreHistory = true;
  final List<String> auditEvents = [];
  final List<UploadRecord> uploadRecords = [];
  final Set<String> _successfulUploadFingerprints = {};
  bool workerOnline = true;
  String workerVersion = 'fill-preview 0.1.0';
  String currentWorkerActivity = '空闲，等待任务';
  MdacSettings? mdacSettings;
  bool mdacSettingsLoading = false;
  GmailSettings? gmailSettings;
  bool gmailSettingsLoading = false;
  Map<String, dynamic> workersHealth = const {};
  bool workersHealthLoading = false;

  int get onlineWorkersCount {
    if (workersHealth.isEmpty) return 0;
    var count = 0;
    for (final v in workersHealth.values) {
      if (v is Map && v['is_online'] == true) count++;
    }
    return count;
  }

  Future<String?> syncWorkersHealthFromSupabase() async {
    if (!remoteMode) return null;
    workersHealthLoading = true;
    notifyListeners();
    try {
      final res = await SupabaseGateway.fetchWorkersHealth();
      workersHealth = res;
      final online = onlineWorkersCount;
      workerOnline = online > 0;
      currentWorkerActivity = '$online/5 个 Worker 服务在线运行中';
      return null;
    } catch (e) {
      return 'Worker 健康状态查询失败：$e';
    } finally {
      workersHealthLoading = false;
      notifyListeners();
    }
  }

  void _seed() {
    final now = DateTime.now();
    customers.addAll([
      Customer(
        id: 'c-001',
        fullName: 'TANG FUMING',
        passportNumber: 'EJ1660876',
        dateOfBirth: '18/10/1981',
        placeOfBirth: 'CHINA',
        nationality: 'CHN',
        gender: '男',
        passportExpiryDate: '23/04/2036',
        businessStatus: 'MDAC_REGISTERED',
        createdAt: now.subtract(const Duration(days: 4)),
        createdBy: '粉肠哥',
        registrationNumber: 'MDAC-240801-001',
        lastSummary: 'Registration 已提交，等待 PIN 邮件',
      ),
      Customer(
        id: 'c-002',
        fullName: 'LIM WEI JIE',
        passportNumber: 'KJ4829103',
        dateOfBirth: '03/02/1990',
        placeOfBirth: 'MALAYSIA',
        nationality: 'MYS',
        gender: '男',
        passportExpiryDate: '11/09/2031',
        businessStatus: 'PIN_RECEIVED',
        createdAt: now.subtract(const Duration(days: 3)),
        createdBy: 'Alicia',
        pin: '8pczkJDr',
        registrationNumber: 'MDAC-240801-002',
        lastSummary: 'PIN 已通过护照号唯一匹配',
      ),
      Customer(
        id: 'c-003',
        fullName: 'NUR AINA BINTI AZMAN',
        passportNumber: 'A12980461',
        dateOfBirth: '28/06/1995',
        placeOfBirth: 'MALAYSIA',
        nationality: 'MYS',
        gender: '女',
        passportExpiryDate: '07/01/2030',
        businessStatus: 'ACTION_REQUIRED',
        createdAt: now.subtract(const Duration(days: 1)),
        createdBy: 'Marcus',
        lastSummary: '上一次查询结果无法解析，需要重试',
      ),
      Customer(
        id: 'c-004',
        fullName: 'CHEN YU HAN',
        passportNumber: 'G34729104',
        dateOfBirth: '12/11/1988',
        placeOfBirth: 'CHINA',
        nationality: 'CHN',
        gender: '女',
        passportExpiryDate: '16/05/2034',
        businessStatus: 'PENDING',
        createdAt: now.subtract(const Duration(hours: 9)),
        createdBy: '粉肠哥',
      ),
    ]);

    tasks.addAll([
      AutomationTask(
        id: 'task-001',
        type: TaskType.mdacRegistration,
        customerIds: ['c-001', 'c-002'],
        createdAt: now.subtract(const Duration(hours: 2)),
        createdBy: '粉肠哥',
        entryDate: now.add(const Duration(days: 8)),
        exitDate: now.add(const Duration(days: 15)),
        status: TaskStatus.succeeded,
        successCount: 2,
        note: 'dry-run 演示批次，结果已写回客户档案',
      ),
      AutomationTask(
        id: 'task-002',
        type: TaskType.gmailPin,
        customerIds: ['c-001', 'c-003'],
        createdAt: now.subtract(const Duration(minutes: 48)),
        createdBy: 'Alicia',
        status: TaskStatus.partialSuccess,
        successCount: 1,
        failedCount: 1,
        note: '一项唯一匹配，一项因护照号未找到进入待处理',
      ),
    ]);
  }

  List<Customer> get activeCustomers =>
      customers.where((customer) => !customer.isDeleted).toList();

  Customer? findCustomer(String id) {
    for (final customer in customers) {
      if (customer.id == id) return customer;
    }
    return null;
  }

  bool get remoteMode =>
      SupabaseGateway.isConfigured && SupabaseGateway.currentUserId != null;

  bool archivedCustomersLoaded = false;
  bool archivedCustomersLoading = false;

  Future<String?> syncCustomersFromSupabase() async {
    if (!remoteMode) return null;
    try {
      final rows = await SupabaseGateway.fetchCustomers(archivedOnly: false);
      final preservedArchived = archivedCustomersLoaded
          ? customers.where((c) => c.businessStatus == 'ARCHIVED').toList()
          : <Customer>[];
      customers
        ..clear()
        ..addAll(rows.map(_customerFromRemote))
        ..addAll(preservedArchived);
      auditEvents.insert(0, '已从 Supabase 同步 ${rows.length} 个活跃客户档案');
      syncWorkersHealthFromSupabase();
      notifyListeners();
      return null;
    } catch (exception) {
      return '客户云端同步失败：$exception';
    }
  }

  Future<String?> syncArchivedCustomersFromSupabase() async {
    if (!remoteMode) return null;
    archivedCustomersLoading = true;
    notifyListeners();
    try {
      final rows = await SupabaseGateway.fetchCustomers(archivedOnly: true);
      final activeOnly = customers
          .where((c) => c.businessStatus != 'ARCHIVED')
          .toList();
      customers
        ..clear()
        ..addAll(activeOnly)
        ..addAll(rows.map(_customerFromRemote));
      archivedCustomersLoaded = true;
      auditEvents.insert(0, '已从 Supabase 按需加载 ${rows.length} 个已归档客户档案');
      return null;
    } catch (exception) {
      return '已归档客户云端同步失败：$exception';
    } finally {
      archivedCustomersLoading = false;
      notifyListeners();
    }
  }

  Future<String?> syncMdacSettingsFromSupabase() async {
    if (!remoteMode) return null;
    mdacSettingsLoading = true;
    notifyListeners();
    try {
      final row = await SupabaseGateway.fetchMdacSettings();
      mdacSettings = MdacSettings.fromMap(row);
      auditEvents.insert(0, '已从 Supabase 同步 MDAC 默认配置');
      return null;
    } catch (exception) {
      return 'MDAC 设置同步失败：$exception';
    } finally {
      mdacSettingsLoading = false;
      notifyListeners();
    }
  }

  Future<String?> syncGmailSettingsFromSupabase() async {
    if (!remoteMode) return null;
    gmailSettingsLoading = true;
    notifyListeners();
    try {
      final row = await SupabaseGateway.fetchGmailSettings();
      gmailSettings = GmailSettings.fromMap(row);
      auditEvents.insert(0, '已从 Supabase 同步 Gmail 地址配置');
      return null;
    } catch (exception) {
      return 'Gmail 地址配置同步失败：$exception';
    } finally {
      gmailSettingsLoading = false;
      notifyListeners();
    }
  }

  Future<String?> saveGmailSettings(
    GmailSettings value, {
    String appPassword = '',
  }) async {
    final password = appPassword.trim();
    if (!remoteMode) {
      gmailSettings = GmailSettings(
        gmailAddress: value.gmailAddress,
        credentialConfigured: password.isNotEmpty || value.credentialConfigured,
      );
      auditEvents.insert(0, '已保存本地 Gmail 地址和凭证状态');
      notifyListeners();
      return null;
    }
    gmailSettingsLoading = true;
    notifyListeners();
    try {
      final row = password.isNotEmpty
          ? await SupabaseGateway.saveGmailCredentials(
              gmailAddress: value.gmailAddress,
              appPassword: password,
            )
          : await SupabaseGateway.updateGmailSettings(
              gmailAddress: value.gmailAddress,
            );
      gmailSettings = GmailSettings.fromMap(row);
      auditEvents.insert(
        0,
        password.isNotEmpty
            ? '已保存 Gmail 地址和加密凭证，并写入审计日志'
            : '已保存 Gmail 地址，并写入审计日志',
      );
      return null;
    } catch (exception) {
      return 'Gmail 设置保存失败：$exception';
    } finally {
      gmailSettingsLoading = false;
      notifyListeners();
    }
  }

  Future<String?> saveMdacSettings(MdacSettings value) async {
    if (!remoteMode) {
      mdacSettings = value;
      auditEvents.insert(0, '已保存本地 MDAC 默认配置');
      notifyListeners();
      return null;
    }
    mdacSettingsLoading = true;
    notifyListeners();
    try {
      final row = await SupabaseGateway.updateMdacSettings(
        mdacEmail: value.mdacEmail,
        mdacPhone: value.mdacPhone,
        regionCode: value.regionCode,
        travelMode: value.travelMode,
        embarkCountry: value.embarkCountry,
        vessel: value.vessel,
        accommodationStay: value.accommodationStay,
        address1: value.address1,
        address2: value.address2,
        stateCode: value.stateCode,
        cityCode: value.cityCode,
        postcode: value.postcode,
        pobMode: value.pobMode,
      );
      mdacSettings = MdacSettings.fromMap(row);
      auditEvents.insert(0, '已保存 MDAC 默认配置，并写入审计日志');
      return null;
    } catch (exception) {
      return 'MDAC 设置保存失败：$exception';
    } finally {
      mdacSettingsLoading = false;
      notifyListeners();
    }
  }

  Future<String?> cancelAutomationTask(String batchId, String actor) async {
    if (!remoteMode) {
      AutomationTask? task;
      for (final item in tasks) {
        if (item.id == batchId) {
          task = item;
          break;
        }
      }
      if (task == null) return '找不到需要取消的任务。';
      if (task.status != TaskStatus.queued &&
          task.status != TaskStatus.needsReview) {
        return '只能取消排队中或待人工审核的任务。';
      }
      task.status = TaskStatus.cancelled;
      auditEvents.insert(0, '$actor 取消任务 $batchId');
      notifyListeners();
      return null;
    }
    try {
      await SupabaseGateway.cancelAutomationBatch(batchId);
      await syncAutomationTasksFromSupabase();
      await syncCustomersFromSupabase();
      auditEvents.insert(0, '$actor 取消任务 $batchId');
      notifyListeners();
      return null;
    } catch (exception) {
      return '取消任务失败：$exception';
    }
  }

  Future<String?> requeueAutomationTask(String batchId, String actor) async {
    if (!remoteMode) return null;
    try {
      await SupabaseGateway.requeueAutomationBatch(batchId);
      await syncAutomationTasksFromSupabase();
      await syncCustomersFromSupabase();
      auditEvents.insert(0, '$actor 重新排队任务 $batchId');
      notifyListeners();
      return null;
    } catch (exception) {
      return '重新排队失败：$exception';
    }
  }

  Future<String?> rescheduleVisitPassBatch(
    String batchId,
    String actor, {
    DateTime? scheduledFor,
  }) async {
    if (!remoteMode) return null;
    try {
      await SupabaseGateway.rescheduleVisitPassBatch(
        batchId,
        scheduledFor: scheduledFor,
      );
      await syncAutomationTasksFromSupabase();
      await syncCustomersFromSupabase();
      auditEvents.insert(
        0,
        scheduledFor == null
            ? '$actor 将预约 Visit Pass 批次 $batchId 改为立即执行'
            : '$actor 修改 Visit Pass 预约批次 $batchId 时间为 ${formatScheduleDateTime(scheduledFor)}',
      );
      notifyListeners();
      return null;
    } catch (exception) {
      return scheduledFor == null
          ? '提前执行失败：$exception'
          : '修改预约时间失败：$exception';
    }
  }

  Future<String?> requeueFailedAutomationItems(String batchId, String actor) async {
    if (!remoteMode) return null;
    try {
      await SupabaseGateway.requeueFailedItems(batchId);
      await syncAutomationTasksFromSupabase();
      await syncCustomersFromSupabase();
      auditEvents.insert(0, '$actor 重新排队未成功项 $batchId');
      notifyListeners();
      return null;
    } catch (exception) {
      return '重新排队未成功项失败：$exception';
    }
  }

  Future<String?> mergeAutomationBatches({
    required String sourceBatchId,
    required String targetBatchId,
    required String actor,
  }) async {
    if (!remoteMode) {
      final sourceTask = tasks.where((t) => t.id == sourceBatchId).firstOrNull;
      final targetTask = tasks.where((t) => t.id == targetBatchId).firstOrNull;
      if (sourceTask == null || targetTask == null) return '未找到指定批次。';
      for (final cid in sourceTask.customerIds) {
        if (!targetTask.customerIds.contains(cid)) {
          targetTask.customerIds.add(cid);
        }
      }
      tasks.removeWhere((t) => t.id == sourceBatchId);
      auditEvents.insert(0, '$actor 合并批次 $sourceBatchId 到 $targetBatchId');
      notifyListeners();
      return null;
    }
    try {
      await SupabaseGateway.mergeAutomationBatches(
        sourceBatchId: sourceBatchId,
        targetBatchId: targetBatchId,
        actor: actor,
      );
      await Future.wait([
        syncAutomationTasksFromSupabase(),
        syncCustomersFromSupabase(),
        syncMdacBatchMembershipsFromSupabase(),
      ]);
      auditEvents.insert(0, '$actor 合并批次 $sourceBatchId 到 $targetBatchId');
      notifyListeners();
      return null;
    } catch (exception) {
      return '合并批次失败：$exception';
    }
  }

  Future<String?> mergeCustomersIntoBatch({
    required List<String> customerIds,
    required String targetBatchId,
    required String actor,
  }) async {
    if (customerIds.isEmpty) return '请先选择客户。';
    if (!remoteMode) {
      final targetTask = tasks.where((t) => t.id == targetBatchId).firstOrNull;
      if (targetTask == null) return '目标批次不存在。';
      for (final cid in customerIds) {
        if (!targetTask.customerIds.contains(cid)) {
          targetTask.customerIds.add(cid);
        }
        for (final t in tasks) {
          if (t.id != targetBatchId) {
            t.customerIds.remove(cid);
          }
        }
      }
      notifyListeners();
      return null;
    }
    try {
      await SupabaseGateway.mergeCustomersIntoBatch(
        customerIds: customerIds,
        targetBatchId: targetBatchId,
        actor: actor,
      );
      await Future.wait([
        syncAutomationTasksFromSupabase(),
        syncCustomersFromSupabase(),
        syncMdacBatchMembershipsFromSupabase(),
      ]);
      auditEvents.insert(0, '$actor 将 ${customerIds.length} 位客户合并至批次 $targetBatchId');
      notifyListeners();
      return null;
    } catch (exception) {
      return '合并客户至批次失败：$exception';
    }
  }

  Future<({String? error, String? newBatchId})> splitCustomersFromBatch({
    required String sourceBatchId,
    required List<String> customerIds,
    String newBatchName = '1',
    required String actor,
  }) async {
    if (customerIds.isEmpty) return (error: '请先选择需要拆分的客户。', newBatchId: null);
    final finalName = newBatchName.trim().isEmpty ? '1' : newBatchName.trim();
    if (!remoteMode) {
      final sourceTask = tasks.where((t) => t.id == sourceBatchId).firstOrNull;
      if (sourceTask == null) return (error: '来源批次不存在。', newBatchId: null);
      final newId = 'task-${DateTime.now().millisecondsSinceEpoch}';
      final splitIds = customerIds.where((cid) => sourceTask.customerIds.contains(cid)).toList();
      if (splitIds.isEmpty) return (error: '选中的客户不在该批次中。', newBatchId: null);
      sourceTask.customerIds.removeWhere((cid) => splitIds.contains(cid));
      final movedItems = <Map<String, dynamic>>[];
      if (sourceTask.items.isNotEmpty) {
        final remainingItems = <Map<String, dynamic>>[];
        for (final it in sourceTask.items) {
          final cid = it['customer_id']?.toString() ?? '';
          if (splitIds.contains(cid)) {
            movedItems.add(it);
          } else {
            remainingItems.add(it);
          }
        }
        sourceTask.items
          ..clear()
          ..addAll(remainingItems);
        sourceTask.successCount = remainingItems.where((it) => it['status'] == 'SUCCEEDED').length;
        sourceTask.failedCount = remainingItems.where((it) => it['status'] == 'FAILED' || it['status'] == 'NEEDS_REVIEW').length;
        if (sourceTask.totalCount > 0 && sourceTask.successCount == sourceTask.totalCount) {
          sourceTask.status = TaskStatus.succeeded;
        }
      } else {
        sourceTask.successCount = (sourceTask.successCount - splitIds.length).clamp(0, sourceTask.customerIds.length);
        if (sourceTask.totalCount > 0 && sourceTask.successCount == sourceTask.totalCount) {
          sourceTask.status = TaskStatus.succeeded;
        }
      }
      final newSuccessCount = movedItems.isNotEmpty
          ? movedItems.where((it) => it['status'] == 'SUCCEEDED').length
          : 0;
      final newFailedCount = movedItems.isNotEmpty
          ? movedItems.where((it) => it['status'] == 'FAILED' || it['status'] == 'NEEDS_REVIEW').length
          : 0;
      final newTask = AutomationTask(
        id: newId,
        type: sourceTask.type,
        customerIds: splitIds,
        createdAt: DateTime.now(),
        createdBy: actor,
        entryDate: sourceTask.entryDate,
        exitDate: sourceTask.exitDate,
        status: newSuccessCount == splitIds.length && splitIds.isNotEmpty
            ? TaskStatus.succeeded
            : (newFailedCount > 0 ? TaskStatus.needsReview : TaskStatus.queued),
        successCount: newSuccessCount,
        failedCount: newFailedCount,
        note: finalName,
        items: movedItems,
      );
      if (sourceTask.customerIds.isEmpty) {
        tasks.removeWhere((t) => t.id == sourceBatchId);
      }
      tasks.insert(0, newTask);
      auditEvents.insert(0, '$actor 从批次 $sourceBatchId 拆分 ${splitIds.length} 位客户至新批次 $newId ($finalName)');
      notifyListeners();
      return (error: null, newBatchId: newId);
    }
    try {
      final res = await SupabaseGateway.splitCustomersFromBatch(
        sourceBatchId: sourceBatchId,
        customerIds: customerIds,
        newBatchName: finalName,
        actor: actor,
      );
      final newBatchId = res['new_batch_id']?.toString();
      await Future.wait([
        syncAutomationTasksFromSupabase(),
        syncCustomersFromSupabase(),
        syncMdacBatchMembershipsFromSupabase(),
      ]);
      auditEvents.insert(0, '$actor 从批次 $sourceBatchId 拆分 ${customerIds.length} 位客户至新批次 $newBatchId ($finalName)');
      notifyListeners();
      return (error: null, newBatchId: newBatchId);
    } catch (exception) {
      return (error: '拆分批次失败：$exception', newBatchId: null);
    }
  }

  Future<String?> updateBatchNote({
    required String batchId,
    required String note,
  }) async {
    final trimmed = note.trim().isEmpty ? '1' : note.trim();
    final task = tasks.where((t) => t.id == batchId).firstOrNull;
    if (task != null) {
      final idx = tasks.indexOf(task);
      tasks[idx] = AutomationTask(
        id: task.id,
        type: task.type,
        customerIds: task.customerIds,
        createdAt: task.createdAt,
        createdBy: task.createdBy,
        entryDate: task.entryDate,
        exitDate: task.exitDate,
        status: task.status,
        successCount: task.successCount,
        failedCount: task.failedCount,
        note: trimmed,
        items: task.items,
      );
    }
    final memIdx = mdacBatchMemberships.indexWhere((m) => m.batchId == batchId);
    if (memIdx != -1) {
      final old = mdacBatchMemberships[memIdx];
      mdacBatchMemberships[memIdx] = MdacBatchMembership(
        batchId: old.batchId,
        name: trimmed,
        createdAt: old.createdAt,
        customerIds: old.customerIds,
      );
    }
    notifyListeners();
    if (remoteMode) {
      try {
        await SupabaseGateway.updateAutomationBatchNote(
          batchId: batchId,
          note: trimmed,
        );
        await syncMdacBatchMembershipsFromSupabase();
      } catch (e) {
        // non-blocking
      }
    }
    return null;
  }

  Future<String?> syncMdacBatchMembershipsFromSupabase() async {
    if (!remoteMode) return null;
    try {
      final rows = await SupabaseGateway.fetchMdacBatchMemberships();
      mdacBatchMemberships
        ..clear()
        ..addAll(rows.map(MdacBatchMembership.fromMap));
      auditEvents.insert(
        0,
        '已同步 ${mdacBatchMemberships.length} 个 MDAC 客户批次索引',
      );
      notifyListeners();
      return null;
    } catch (exception) {
      return 'MDAC 客户批次索引同步失败：$exception';
    }
  }

  /// 同步当前进行中 (OPEN) 的排单批次及统计 (来自 get_app_active_batches)
  Future<String?> syncActiveBatchesFromSupabase() async {
    if (!remoteMode) return null;
    activeBatchesLoading = true;
    activeBatchesError = null;
    notifyListeners();
    try {
      final rows = await SupabaseGateway.fetchAppActiveBatches();
      activeBatches
        ..clear()
        ..addAll(rows.map(AppOperationalBatch.fromMap));
      activeBatchesError = null;
      auditEvents.insert(0, '已同步 ${activeBatches.length} 个活跃排单批次');
      notifyListeners();
      return null;
    } catch (exception) {
      activeBatchesError = exception.toString();
      notifyListeners();
      return '活跃批次同步失败：$exception';
    } finally {
      activeBatchesLoading = false;
      notifyListeners();
    }
  }

  /// 获取指定 OPEN 批次内当前有效的订单列表 (来自 get_app_batch_orders)
  Future<List<AppBatchOrder>> fetchBatchOrders(String batchId) async {
    if (!remoteMode) return const <AppBatchOrder>[];
    final rows = await SupabaseGateway.fetchAppBatchOrders(batchId);
    return rows.map(AppBatchOrder.fromMap).toList(growable: false);
  }

  /// 获取单笔订单的完整执行上下文 (来自 get_app_order_execution_context)
  Future<AppOrderExecutionContext?> fetchOrderExecutionContext(
    String orderId,
  ) async {
    if (!remoteMode) return null;
    final row = await SupabaseGateway.fetchAppOrderExecutionContext(orderId);
    if (row == null) return null;
    return AppOrderExecutionContext.fromMap(row);
  }

  Future<String?> syncAutomationTasksFromSupabase() async {
    if (!remoteMode) return null;
    try {
      final rows = await SupabaseGateway.fetchAutomationBatches();
      List<Map<String, dynamic>> scheduledRows = const [];
      try {
        scheduledRows = await SupabaseGateway.fetchScheduledVisitPassBatches();
      } catch (_) {}
      final remoteTasks = <AutomationTask>[];
      for (final row in rows) {
        final items = row['items'] is List
            ? (row['items'] as List)
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList()
            : <Map<String, dynamic>>[];
        final status = _taskStatusFromRemote(row['status']?.toString());
        remoteTasks.add(
          AutomationTask(
            id: row['id']?.toString() ?? 'remote-batch',
            type: _taskTypeFromRemote(row['task_type']?.toString()),
            customerIds: [
              for (final item in items)
                if (item['customer_id'] != null) item['customer_id'].toString(),
            ],
            createdAt:
                DateTime.tryParse(row['created_at']?.toString() ?? '') ??
                DateTime.now(),
            createdBy: row['created_by']?.toString() ?? 'Supabase',
            entryDate: _parseRemoteDate(row['entry_date']),
            exitDate: _parseRemoteDate(row['exit_date']),
            scheduledFor: DateTime.tryParse(
              row['scheduled_for']?.toString() ?? '',
            ),
            status: status,
            successCount: () {
              final remote =
                  int.tryParse(row['success_count']?.toString() ?? '') ?? 0;
              final fromItems = items
                  .where((it) => it['status'] == 'SUCCEEDED')
                  .length;
              return remote > fromItems ? remote : fromItems;
            }(),
            failedCount: () {
              final remote =
                  int.tryParse(row['failed_count']?.toString() ?? '') ?? 0;
              final fromItems = items
                  .where((it) =>
                      it['status'] == 'FAILED' ||
                      it['status'] == 'NEEDS_REVIEW')
                  .length;
              return remote > fromItems ? remote : fromItems;
            }(),
            totalCountOverride:
                int.tryParse(row['total_count']?.toString() ?? ''),
            note: row['note']?.toString() ?? '',
            items: items,
          ),
        );
      }
      tasks
        ..clear()
        ..addAll(remoteTasks);
      scheduledVisitPassBatches
        ..clear()
        ..addAll(scheduledRows);
      notifyListeners();
      return null;
    } catch (exception) {
      return '自动化任务同步失败：$exception';
    }
  }

  Future<void> fetchBatchHistory({bool refresh = false}) async {
    if (!remoteMode) return;
    if (refresh) {
      historyPage = 0;
      historyTasks.clear();
      hasMoreHistory = true;
    }
    if (!hasMoreHistory || isLoadingHistory) return;
    isLoadingHistory = true;
    notifyListeners();
    try {
      final rows = await SupabaseGateway.fetchBatchHistory(
        page: historyPage,
        pageSize: 20,
      );
      if (rows.length < 20) {
        hasMoreHistory = false;
      }
      for (final row in rows) {
        final status = _taskStatusFromRemote(row['status']?.toString());
        historyTasks.add(
          AutomationTask(
            id: row['id']?.toString() ?? 'remote-batch',
            type: _taskTypeFromRemote(row['task_type']?.toString()),
            customerIds: const [],
            createdAt:
                DateTime.tryParse(row['created_at']?.toString() ?? '') ??
                DateTime.now(),
            createdBy: row['created_by']?.toString() ?? 'Supabase',
            entryDate: _parseRemoteDate(row['entry_date']),
            exitDate: _parseRemoteDate(row['exit_date']),
            status: status,
            successCount:
                int.tryParse(row['success_count']?.toString() ?? '') ?? 0,
            failedCount:
                int.tryParse(row['failed_count']?.toString() ?? '') ?? 0,
            totalCountOverride:
                int.tryParse(row['total_count']?.toString() ?? ''),
            note: row['note']?.toString() ?? '',
            items: const [],
          ),
        );
      }
      historyPage++;
    } catch (_) {
      // non-fatal
    } finally {
      isLoadingHistory = false;
      notifyListeners();
    }
  }

  Future<AutomationTask> loadTaskDetailOnDemand(AutomationTask task) async {
    if (task.items.isNotEmpty || !remoteMode) return task;
    try {
      final detail = await SupabaseGateway.fetchSingleBatchDetail(task.id);
      final items = detail['items'] is List
          ? (detail['items'] as List)
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList()
          : <Map<String, dynamic>>[];
      final enriched = AutomationTask(
        id: task.id,
        type: task.type,
        customerIds: [
          for (final item in items)
            if (item['customer_id'] != null) item['customer_id'].toString(),
        ],
        createdAt: task.createdAt,
        createdBy: task.createdBy,
        entryDate: task.entryDate,
        exitDate: task.exitDate,
        status: task.status,
        successCount: () {
          final remote = task.successCount;
          final fromItems =
              items.where((it) => it['status'] == 'SUCCEEDED').length;
          return remote > fromItems ? remote : fromItems;
        }(),
        failedCount: () {
          final remote = task.failedCount;
          final fromItems = items
              .where((it) =>
                  it['status'] == 'FAILED' || it['status'] == 'NEEDS_REVIEW')
              .length;
          return remote > fromItems ? remote : fromItems;
        }(),
        totalCountOverride: task.totalCountOverride,
        note: task.note,
        items: items,
      );
      final hIdx = historyTasks.indexWhere((t) => t.id == task.id);
      if (hIdx != -1) {
        historyTasks[hIdx] = enriched;
      }
      return enriched;
    } catch (_) {
      return task;
    }
  }

  TaskType _taskTypeFromRemote(String? value) {
    switch (value) {
      case 'GMAIL_PIN':
        return TaskType.gmailPin;
      case 'REGISTRATION_CHECK':
        return TaskType.registrationCheck;
      case 'VISIT_PASS_CHECK':
        return TaskType.visitPassCheck;
      case 'MDAC_REGISTRATION':
      default:
        return TaskType.mdacRegistration;
    }
  }

  TaskStatus _taskStatusFromRemote(String? value) {
    switch (value) {
      case 'RUNNING':
      case 'CLAIMED':
        return TaskStatus.running;
      case 'SUCCEEDED':
        return TaskStatus.succeeded;
      case 'PARTIAL_SUCCESS':
        return TaskStatus.partialSuccess;
      case 'FAILED':
        return TaskStatus.failed;
      case 'CANCELLED':
        return TaskStatus.cancelled;
      case 'NEEDS_REVIEW':
        return TaskStatus.needsReview;
      case 'QUEUED':
      default:
        return TaskStatus.queued;
    }
  }

  DateTime? _parseRemoteDate(dynamic value) {
    final raw = value?.toString();
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  Future<String?> syncOcrBatchesFromSupabase() async {
    if (!remoteMode) return null;
    try {
      final rows = await SupabaseGateway.fetchOcrBatches();
      uploadRecords
        ..clear()
        ..addAll(
          rows.map((row) {
            final metadata = row['metadata'] is Map
                ? Map<String, dynamic>.from(row['metadata'] as Map)
                : <String, dynamic>{};
            final sourceType = row['source_type']?.toString() ?? 'IMAGE';
            final isFailed = row['status']?.toString() == 'FAILED';
            final record = UploadRecord(
              id: 'remote-upload-${row['id']}',
              fileName:
                  metadata['original_file_name']?.toString() ??
                  row['file_path']?.toString().split('/').last ??
                  'passport-document',
              isPdf: sourceType == 'PDF',
              sizeBytes:
                  int.tryParse(metadata['size_bytes']?.toString() ?? '') ?? 0,
              createdAt:
                  DateTime.tryParse(row['created_at']?.toString() ?? '') ??
                  DateTime.now(),
              status: isFailed ? UploadStatus.failed : UploadStatus.uploaded,
              progress: isFailed ? 0 : 1,
              batchId: row['id']?.toString(),
              filePath: row['file_path']?.toString(),
              errorMessage: row['error_message']?.toString(),
            );
            final hash = metadata['content_hash']?.toString();
            if (hash != null && hash.isNotEmpty && !isFailed) {
              _successfulUploadFingerprints.add(hash);
            }
            return record;
          }),
        );
      notifyListeners();
      return null;
    } catch (exception) {
      return 'OCR 批次同步失败：$exception';
    }
  }

  Future<String?> syncOcrResultsFromSupabase() async {
    if (!remoteMode) return null;
    try {
      final rows = await SupabaseGateway.fetchOcrResults();
      final fileNames = <String, String>{
        for (final upload in uploadRecords)
          if (upload.batchId != null) upload.batchId!: upload.fileName,
      };
      final filePaths = <String, String>{
        for (final upload in uploadRecords)
          if (upload.batchId != null && upload.filePath != null)
            upload.batchId!: upload.filePath!,
      };
      final drafts = <OcrDraft>[];
      for (final row in rows) {
        final status = row['status']?.toString() ?? 'REVIEW_REQUIRED';
        if (status != 'REVIEW_REQUIRED' && status != 'READY_TO_CREATE') {
          continue;
        }
        final extracted = row['extracted_data'] is Map
            ? Map<String, dynamic>.from(row['extracted_data'] as Map)
            : <String, dynamic>{};
        final batchId = row['batch_id']?.toString() ?? 'unknown-batch';
        final pageIndex =
            int.tryParse(row['page_index']?.toString() ?? '') ?? 0;
        final segmentIndex =
            int.tryParse(row['segment_index']?.toString() ?? '') ?? 0;
        final confidence =
            double.tryParse(row['confidence']?.toString() ?? '') ?? 0;
        final nationality =
            extracted['nationality']?.toString().trim().toUpperCase() ?? '';
        final rawFullName = extracted['full_name']?.toString() ?? '';
        final normalizedFullName = rawFullName
            .replaceAll(RegExp(r"[^A-Za-z' -]"), ' ')
            .split(RegExp(r'\s+'))
            .where((part) => part.isNotEmpty)
            .join(' ')
            .toUpperCase();
        final extractedPlace =
            extracted['place_of_birth']?.toString().trim().toUpperCase() ?? '';
        drafts.add(
          OcrDraft(
            id: 'remote-ocr-${row['id']}',
            sourceLabel: fileNames[batchId] ?? 'OCR 批次 $batchId',
            sourceIndex: '第 ${pageIndex + 1} 页 · 护照 ${segmentIndex + 1}',
            fullName: normalizedFullName,
            passportNumber: extracted['passport_number']?.toString() ?? '',
            dateOfBirth: _displayDate(
              extracted['date_of_birth'] ?? extracted['display_date_of_birth'],
            ),
            placeOfBirth: extractedPlace.isEmpty ? nationality : extractedPlace,
            nationality: nationality,
            gender: extracted['gender']?.toString() ?? '',
            passportExpiryDate: _displayDate(
              extracted['passport_expiry_date'] ??
                  extracted['display_passport_expiry_date'],
            ),
            confidence: confidence,
            passportImagePath: filePaths[batchId],
          ),
        );
      }
      ocrDrafts
        ..clear()
        ..addAll(drafts);
      notifyListeners();
      return null;
    } catch (exception) {
      return 'OCR 结果同步失败：$exception';
    }
  }

  Customer _customerFromRemote(Map<String, dynamic> row) {
    final pinRecord = row['pin_record'];
    final pin = pinRecord is Map<String, dynamic>
        ? SupabaseGateway.normalizePin(pinRecord['pin_value'] as String?)
        : null;
    final createdAt =
        DateTime.tryParse(row['created_at']?.toString() ?? '') ??
        DateTime.now();
    return Customer(
      id: row['id'].toString(),
      fullName: row['full_name'].toString(),
      passportNumber: row['passport_number'].toString(),
      dateOfBirth: _displayDate(row['date_of_birth']),
      placeOfBirth: row['place_of_birth'].toString(),
      nationality: row['nationality'].toString(),
      gender: row['gender'].toString(),
      passportExpiryDate: _displayDate(row['passport_expiry_date']),
      businessStatus: row['business_status'].toString(),
      createdAt: createdAt,
      createdBy:
          row['created_by_name']?.toString() ?? row['created_by'].toString(),
      passportImagePath: row['passport_image_path']?.toString(),
      deletedAt: row['deleted_at'] == null
          ? null
          : DateTime.tryParse(row['deleted_at'].toString()),
      pin: pin,
      lastSummary: pin == null ? null : 'PIN 已从 Supabase 云端记录读取；中间空格保留',
    );
  }

  String _displayDate(dynamic value) {
    final raw = value?.toString() ?? '';
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    return '${parsed.day.toString().padLeft(2, '0')}/'
        '${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
  }

  Future<String?> createCustomerWithSync(
    Map<String, String> values,
    String actor,
  ) async {
    if (!remoteMode) return createManualCustomer(values, actor);
    // V1.3 Section 10: 生产联机模式禁用无订单的客户直接录入，严格遵守“无订单不创建客户”规范
    return '生产联机模式已启用“无订单不创建客户”规范，请通过“导入护照”上传护照并确认生成订单。';
  }

  Future<String?> updateCustomerWithSync(
    Customer customer,
    Map<String, String> values,
    String actor,
  ) async {
    final validationError = _validateCustomerValues(
      values,
      excludeId: customer.id,
    );
    if (validationError != null) return validationError;
    if (!remoteMode || customer.id.startsWith('c-')) {
      return updateCustomer(customer, values, actor);
    }

    try {
      final nextPin = SupabaseGateway.normalizePin(values['pin']);
      final previousPin = customer.pin;
      final row = await SupabaseGateway.updateCustomer(
        id: customer.id,
        fullName: values['fullName']!,
        passportNumber: values['passportNumber']!,
        dateOfBirth: values['dateOfBirth']!,
        placeOfBirth: values['placeOfBirth']!,
        nationality: values['nationality']!,
        gender: values['gender']!,
        passportExpiryDate: values['passportExpiryDate']!,
        businessStatus: values['businessStatus'],
      );
      if (nextPin == null && previousPin != null) {
        await SupabaseGateway.clearLatestPinRecord(customer.id);
      } else if (nextPin != null) {
        await SupabaseGateway.insertPinRecord(
          customerId: customer.id,
          pin: nextPin,
          matchedBy: 'MANUAL_EDIT',
        );
      }
      final refreshed = _customerFromRemote(row);
      customer
        ..fullName = refreshed.fullName
        ..passportNumber = refreshed.passportNumber
        ..dateOfBirth = refreshed.dateOfBirth
        ..placeOfBirth = refreshed.placeOfBirth
        ..nationality = refreshed.nationality
        ..gender = refreshed.gender
        ..passportExpiryDate = refreshed.passportExpiryDate
        ..businessStatus = nextPin == null && previousPin != null
            ? 'PIN_PENDING'
            : refreshed.businessStatus
        ..pin = nextPin
        ..lastSummary = nextPin == null ? null : 'PIN 已写入 Supabase；中间空格保留';
      auditEvents.insert(0, '$actor 在 Supabase 编辑客户 ${customer.fullName}');
      notifyListeners();
      return null;
    } catch (exception) {
      return '客户修改失败，云端未保存：$exception';
    }
  }

  Future<String?> updateCustomersCreatedAtWithSync(
    List<String> ids,
    DateTime createdAt,
    String actor,
  ) async {
    final uniqueIds = ids
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (uniqueIds.isEmpty) return '请先选择客户。';
    if (uniqueIds.length > 200) return '一次最多修改 200 位客户。';
    if (!isValidCustomerCreatedAt(createdAt)) {
      return '创建时间必须在 01/01/2000 至当前时间之间。';
    }

    final selected = <Customer>[];
    for (final id in uniqueIds) {
      final customer = findCustomer(id);
      if (customer == null || customer.isDeleted) {
        return '选中的客户已不存在或已被删除，请刷新后重试。';
      }
      selected.add(customer);
    }

    if (remoteMode) {
      if (selected.any((customer) => customer.id.startsWith('c-'))) {
        return '远程模式不能修改尚未同步的本地演示客户。';
      }
      try {
        final result = await SupabaseGateway.bulkUpdateCustomerCreatedAt(
          customerIds: selected.map((customer) => customer.id).toList(),
          createdAt: createdAt,
        );
        if (result.length != selected.length) {
          return 'Supabase 返回的更新数量不一致，已阻止本地状态更新。';
        }
        await syncCustomersFromSupabase();
        auditEvents.insert(
          0,
          '$actor 批量修改 ${selected.length} 位客户的系统创建时间为 ${formatDateTime(createdAt.toLocal())}',
        );
        notifyListeners();
        return null;
      } catch (exception) {
        return '客户创建时间批量修改失败，云端未确认：$exception';
      }
    }

    for (final customer in selected) {
      customer.createdAt = createdAt;
    }
    auditEvents.insert(
      0,
      '$actor 批量修改 ${selected.length} 位客户的系统创建时间为 ${formatDateTime(createdAt.toLocal())}',
    );
    notifyListeners();
    return null;
  }

  Future<String?> updateCustomersBusinessStatusWithSync(
    List<String> ids,
    String businessStatus,
    String actor,
  ) async {
    final uniqueIds = ids
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (uniqueIds.isEmpty) return '请先选择客户。';
    if (!customerBusinessStatusOptions.contains(businessStatus)) {
      return '业务状态无效，请重新选择。';
    }

    final selected = <Customer>[];
    for (final id in uniqueIds) {
      final customer = findCustomer(id);
      if (customer == null || customer.isDeleted) {
        return '选中的客户已不存在或已被删除，请刷新后重试。';
      }
      selected.add(customer);
    }

    final statusText = businessStatusLabel(businessStatus);

    if (remoteMode) {
      if (selected.any((customer) => customer.id.startsWith('c-'))) {
        return '远程模式不能修改尚未同步的本地演示客户。';
      }
      try {
        final result = await SupabaseGateway.bulkUpdateCustomerBusinessStatus(
          customerIds: selected.map((customer) => customer.id).toList(),
          businessStatus: businessStatus,
        );
        if (result.length != selected.length) {
          return 'Supabase 返回的更新数量不一致，已阻止本地状态更新。';
        }
        await syncCustomersFromSupabase();
        if (archivedCustomersLoaded) {
          await syncArchivedCustomersFromSupabase();
        }
        await syncAutomationTasksFromSupabase();
        auditEvents.insert(
          0,
          '$actor 批量修改 ${selected.length} 位客户的业务状态为“$statusText”',
        );
        notifyListeners();
        return null;
      } catch (exception) {
        return '客户业务状态批量修改失败，云端未确认：$exception';
      }
    }

    for (final customer in selected) {
      customer.businessStatus = businessStatus;
    }
    auditEvents.insert(
      0,
      '$actor 批量修改 ${selected.length} 位客户的业务状态为“$statusText”',
    );
    notifyListeners();
    return null;
  }

  Future<List<CustomerHardDeletePreview>> previewHardDeleteWithSync(
    List<String> ids,
  ) async {
    final uniqueIds = ids
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (uniqueIds.isEmpty) return const <CustomerHardDeletePreview>[];
    if (uniqueIds.length > 100) {
      throw const FormatException('一次最多删除 100 位客户。');
    }
    if (remoteMode && uniqueIds.every((id) => !id.startsWith('c-'))) {
      final response = await SupabaseGateway.previewCustomerHardDelete(
        customerIds: uniqueIds,
      );
      final rows = response['rows'];
      if (rows is! List) {
        throw const FormatException('Supabase 未返回永久删除资格明细。');
      }
      return rows
          .whereType<Map>()
          .map(
            (item) => CustomerHardDeletePreview.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .toList(growable: false);
    }

    return uniqueIds
        .map((id) {
          final customer = findCustomer(id);
          if (customer == null) {
            return CustomerHardDeletePreview(
              customerId: id,
              exists: false,
              canDelete: false,
              blockedReasons: const ['NOT_FOUND'],
              storageObjectCount: 0,
              recordCounts: const <String, dynamic>{},
            );
          }
          final reasons = _localHardDeleteBlockers(id);
          return CustomerHardDeletePreview(
            customerId: id,
            exists: true,
            canDelete: reasons.isEmpty,
            blockedReasons: reasons,
            storageObjectCount:
                customer.passportImagePath?.trim().isNotEmpty == true ? 1 : 0,
            recordCounts: const <String, dynamic>{},
          );
        })
        .toList(growable: false);
  }

  Future<CustomerHardDeleteOutcome> hardDeleteCustomersWithSync(
    List<String> ids,
    String actor,
  ) async {
    final uniqueIds = ids
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (uniqueIds.isEmpty) {
      return const CustomerHardDeleteOutcome(
        created: false,
        blocked: [
          CustomerHardDeleteBlocker(customerId: '', reasons: ['NO_SELECTION']),
        ],
      );
    }
    if (uniqueIds.length > 100) {
      return const CustomerHardDeleteOutcome(
        created: false,
        blocked: [
          CustomerHardDeleteBlocker(
            customerId: '',
            reasons: ['MAXIMUM_100_CUSTOMERS'],
          ),
        ],
      );
    }

    if (!remoteMode) {
      return _hardDeleteLocally(uniqueIds, actor);
    }
    if (uniqueIds.any((id) => id.startsWith('c-'))) {
      return const CustomerHardDeleteOutcome(
        created: false,
        blocked: [
          CustomerHardDeleteBlocker(
            customerId: '',
            reasons: ['LOCAL_DEMO_CUSTOMER_NOT_SYNCED'],
          ),
        ],
      );
    }

    String? jobId;
    try {
      final job = await SupabaseGateway.createCustomerHardDeleteJob(
        customerIds: uniqueIds,
      );
      final created = job['created'] == true;
      final blocked = _parseHardDeleteBlockers(job['blocked']);
      if (!created) {
        return CustomerHardDeleteOutcome(created: false, blocked: blocked);
      }
      jobId = job['job_id']?.toString();
      if (jobId == null || jobId.isEmpty) {
        throw const FormatException('Supabase 未返回永久删除任务 ID。');
      }
      final rawPaths = job['storage_paths'];
      final paths = rawPaths is List
          ? rawPaths
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList(growable: false)
          : const <Map<String, dynamic>>[];
      await SupabaseGateway.removeCustomerStorageObjects(paths);
      await SupabaseGateway.markCustomerHardDeleteStorageCleaned(jobId);
      final completed = await SupabaseGateway.completeCustomerHardDelete(jobId);
      await syncCustomersFromSupabase();
      await syncOcrBatchesFromSupabase();
      await syncOcrResultsFromSupabase();
      auditEvents.insert(
        0,
        '$actor 永久删除 ${uniqueIds.length} 位客户及其护照资料；Storage ${paths.length} 个对象已清理',
      );
      notifyListeners();
      return CustomerHardDeleteOutcome(
        created: true,
        jobId: jobId,
        customerCount:
            int.tryParse(completed['customer_count']?.toString() ?? '') ??
            uniqueIds.length,
        storageObjectCount:
            int.tryParse(completed['storage_object_count']?.toString() ?? '') ??
            paths.length,
      );
    } catch (exception) {
      if (jobId != null && jobId.isNotEmpty) {
        try {
          await SupabaseGateway.failCustomerHardDelete(
            jobId: jobId,
            errorMessage: exception.toString(),
          );
        } catch (_) {
          // Preserve the original failure; the Owner can retry the job later.
        }
      }
      return CustomerHardDeleteOutcome(
        created: false,
        jobId: jobId,
        blocked: [
          CustomerHardDeleteBlocker(
            customerId: '',
            reasons: ['PURGE_FAILED:$exception'],
          ),
        ],
      );
    }
  }

  CustomerHardDeleteOutcome _hardDeleteLocally(List<String> ids, String actor) {
    final blocked = <CustomerHardDeleteBlocker>[];
    for (final id in ids) {
      final customer = findCustomer(id);
      if (customer == null) {
        blocked.add(
          CustomerHardDeleteBlocker(
            customerId: id,
            reasons: const ['NOT_FOUND'],
          ),
        );
        continue;
      }
      final reasons = _localHardDeleteBlockers(id);
      if (reasons.isNotEmpty) {
        blocked.add(
          CustomerHardDeleteBlocker(customerId: id, reasons: reasons),
        );
      }
    }
    if (blocked.isNotEmpty) {
      return CustomerHardDeleteOutcome(created: false, blocked: blocked);
    }

    final idSet = ids.toSet();
    for (final task in tasks) {
      task.customerIds.removeWhere(idSet.contains);
    }
    tasks.removeWhere((task) => task.customerIds.isEmpty);
    customers.removeWhere((customer) => idSet.contains(customer.id));
    auditEvents.insert(0, '$actor 永久删除 ${ids.length} 位客户及其本地演示资料');
    notifyListeners();
    return CustomerHardDeleteOutcome(created: true, customerCount: ids.length);
  }

  List<String> _localHardDeleteBlockers(String customerId) {
    return tasks
        .where(
          (task) =>
              task.customerIds.contains(customerId) &&
              _isInProgressTaskStatus(task.status),
        )
        .map((task) => 'AUTOMATION_ITEM:${task.status.name.toUpperCase()}')
        .toList(growable: false);
  }

  List<CustomerHardDeleteBlocker> _parseHardDeleteBlockers(dynamic raw) {
    if (raw is! List) return const <CustomerHardDeleteBlocker>[];
    return raw
        .whereType<Map>()
        .map(
          (item) => CustomerHardDeleteBlocker.fromJson(
            Map<String, dynamic>.from(item),
          ),
        )
        .toList(growable: false);
  }

  Future<PickAndUploadResult?> pickAndUploadDocument(
    String actor, {
    bool fromPhotoLibrary = false,
  }) async {
    final result = await FilePicker.platform.pickFiles(
      type: fromPhotoLibrary ? FileType.image : FileType.custom,
      allowedExtensions:
          fromPhotoLibrary ? null : ['jpg', 'jpeg', 'png', 'pdf'],
      allowMultiple: true,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;

    final files = result.files;
    int successCount = 0;
    final List<String> errors = [];
    final seenInBatch = <String>{};

    for (final file in files) {
      Uint8List? bytes = file.bytes;
      if ((bytes == null || bytes.isEmpty) &&
          file.path != null &&
          file.path!.isNotEmpty) {
        try {
          bytes = await File(file.path!).readAsBytes();
        } catch (_) {}
      }

      if (bytes == null || bytes.isEmpty) {
        errors.add('${file.name}: 无法读取文件内容，已跳过');
        continue;
      }
      var uploadFileName = file.name;
      var lowerName = uploadFileName.toLowerCase();

      // iPhone 相册照片可能为 HEIC/HEIF 格式，在客户端转为 PNG 以兼容 OCR 流程
      if (lowerName.endsWith('.heic') || lowerName.endsWith('.heif')) {
        try {
          final codec = await ui.instantiateImageCodec(bytes);
          final frame = await codec.getNextFrame();
          final pngData = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          frame.image.dispose();
          codec.dispose();
          if (pngData == null) {
            errors.add('${file.name}: HEIC 图片转换失败，请改用 JPG/PNG');
            continue;
          }
          bytes = pngData.buffer.asUint8List();
          uploadFileName = uploadFileName.replaceFirst(
            RegExp(r'\.(heic|heif)$', caseSensitive: false),
            '.png',
          );
          lowerName = uploadFileName.toLowerCase();
        } catch (_) {
          errors.add('${file.name}: HEIC 图片转换失败，请改用 JPG/PNG');
          continue;
        }
      }

      final isPdf = lowerName.endsWith('.pdf');
      final allowed =
          isPdf ||
          lowerName.endsWith('.jpg') ||
          lowerName.endsWith('.jpeg') ||
          lowerName.endsWith('.png');
      if (!allowed) {
        errors.add('$uploadFileName: 只支持 JPG、PNG 或 PDF 文件');
        continue;
      }
      if (bytes.length > 15 * 1024 * 1024) {
        errors.add('$uploadFileName: 文件超过 15 MB 限制');
        continue;
      }

      final contentHash = sha256.convert(bytes).toString();
      if (seenInBatch.contains(contentHash)) {
        errors.add('$uploadFileName: 本次选择中包含重复文件，已跳过');
        continue;
      }
      seenInBatch.add(contentHash);

      final record = UploadRecord(
        id: 'upload-${DateTime.now().microsecondsSinceEpoch}',
        fileName: uploadFileName,
        isPdf: isPdf,
        sizeBytes: bytes.length,
        createdAt: DateTime.now(),
        retryBytes: bytes,
      );
      uploadRecords.insert(0, record);
      notifyListeners();

      final uploadError = await _uploadRecord(record, bytes, actor, contentHash);
      if (uploadError == null) {
        successCount++;
      } else {
        errors.add('$uploadFileName: $uploadError');
      }
    }

    return PickAndUploadResult(
      totalSelected: files.length,
      successCount: successCount,
      errors: errors,
    );
  }

  Future<String?> retryUpload(UploadRecord record, String actor) async {
    final bytes = record.retryBytes;
    if (bytes == null || bytes.isEmpty) return '原文件内容已过期，请重新选择文件。';
    final contentHash = sha256.convert(bytes).toString();
    record.status = UploadStatus.uploading;
    record.progress = 0.05;
    record.errorMessage = null;
    notifyListeners();
    return _uploadRecord(record, bytes, actor, contentHash);
  }

  Future<String?> _uploadRecord(
    UploadRecord record,
    Uint8List bytes,
    String actor,
    String contentHash,
  ) async {
    try {
      record.status = UploadStatus.uploading;
      record.progress = 0.1;
      notifyListeners();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      record.progress = 0.35;
      notifyListeners();

      if (remoteMode) {
        final row = await SupabaseGateway.uploadOcrBatch(
          bytes: bytes,
          fileName: record.fileName,
          isPdf: record.isPdf,
          contentHash: contentHash,
        );
        record.batchId = row['id']?.toString();
        record.filePath = row['file_path']?.toString();
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 260));
        importDemoDocument(isPdf: record.isPdf);
        record.batchId = 'demo-batch-${record.id}';
        record.filePath = 'demo/${record.fileName}';
      }

      record.progress = 1;
      record.status = UploadStatus.uploaded;
      record.errorMessage = null;
      record.retryBytes = null;
      _successfulUploadFingerprints.add(contentHash);
      auditEvents.insert(
        0,
        '$actor 上传 ${record.fileName}，已建立 ${record.isPdf ? 'PDF' : '图片'} OCR 批次',
      );
      notifyListeners();
      return null;
    } catch (exception) {
      record.status = UploadStatus.failed;
      record.progress = 0;
      record.errorMessage = '上传失败：$exception';
      record.retryBytes = bytes;
      auditEvents.insert(0, '$actor 上传 ${record.fileName} 失败，可重试');
      notifyListeners();
      return record.errorMessage;
    }
  }

  void importDemoDocument({required bool isPdf}) {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final drafts = isPdf
        ? [
            OcrDraft(
              id: 'ocr-$stamp-a',
              sourceLabel:
                  'passport_batch_${stamp.toString().substring(7)}.pdf',
              sourceIndex: '第 1 页 · 护照 1',
              fullName: 'WONG JIA HAO',
              passportNumber: 'EJ${stamp.toString().substring(8)}',
              dateOfBirth: '09/09/1992',
              placeOfBirth: 'CHINA',
              nationality: 'CHN',
              gender: '男',
              passportExpiryDate: '04/12/2033',
              confidence: 0.94,
            ),
            OcrDraft(
              id: 'ocr-$stamp-b',
              sourceLabel:
                  'passport_batch_${stamp.toString().substring(7)}.pdf',
              sourceIndex: '第 2 页 · 护照 1',
              fullName: 'GOH MEI XIN',
              passportNumber: 'K${stamp.toString().substring(7)}',
              dateOfBirth: '21/04/1997',
              placeOfBirth: 'MALAYSIA',
              nationality: 'MYS',
              gender: '女',
              passportExpiryDate: '18/08/2035',
              confidence: 0.86,
            ),
          ]
        : [
            OcrDraft(
              id: 'ocr-$stamp',
              sourceLabel:
                  'passport_photo_${stamp.toString().substring(7)}.jpg',
              sourceIndex: '图片 1',
              fullName: 'LEE SHU FEN',
              passportNumber: 'EJ${stamp.toString().substring(8)}',
              dateOfBirth: '14/07/1989',
              placeOfBirth: 'CHINA',
              nationality: 'CHN',
              gender: '女',
              passportExpiryDate: '26/10/2032',
              confidence: 0.91,
            ),
          ];
    ocrDrafts.addAll(drafts);
    auditEvents.insert(
      0,
      '上传 ${isPdf ? '多护照 PDF' : '护照图片'}，产生 ${drafts.length} 个 OCR 识别草稿',
    );
    notifyListeners();
  }

  String? confirmOcr(OcrDraft draft, Map<String, String> values, String actor) {
    final validationError = _validateCustomerValues(values);
    if (validationError != null) return validationError;
    final normalizedPassport = values['passportNumber']!.trim().toUpperCase();
    final duplicate = activeCustomers.any(
      (customer) => customer.passportNumber.toUpperCase() == normalizedPassport,
    );
    if (duplicate) return '护照号码 $normalizedPassport 已存在，未创建重复档案。';

    final customer = Customer(
      id: 'c-${DateTime.now().microsecondsSinceEpoch}',
      fullName: values['fullName']!
          .replaceAll(RegExp(r"[^A-Za-z' -]"), ' ')
          .split(RegExp(r'\s+'))
          .where((part) => part.isNotEmpty)
          .join(' ')
          .toUpperCase(),
      passportNumber: normalizedPassport,
      dateOfBirth: values['dateOfBirth']!.trim(),
      placeOfBirth: values['placeOfBirth']!.trim().toUpperCase(),
      nationality: values['nationality']!.trim().toUpperCase(),
      gender: values['gender']!.trim(),
      passportExpiryDate: values['passportExpiryDate']!.trim(),
      businessStatus: values['businessStatus'] ?? 'PENDING',
      createdAt: DateTime.now(),
      createdBy: actor,
      passportImagePath: draft.passportImagePath,
    );
    customers.insert(0, customer);
    ocrDrafts.removeWhere((item) => item.id == draft.id);
    auditEvents.insert(0, '确认 OCR 结果并创建客户 ${customer.fullName}');
    notifyListeners();
    return null;
  }

  String? lastConfirmedOrderSummary;

  Future<String?> confirmOcrWithSync(
    OcrDraft draft,
    Map<String, String> values,
    String actor,
  ) async {
    if (!remoteMode) return confirmOcr(draft, values, actor);
    final validationError =
        _validateCustomerValues(values, checkDuplicate: false);
    if (validationError != null) return validationError;

    final resultId = draft.id.startsWith('remote-ocr-')
        ? draft.id.substring('remote-ocr-'.length)
        : draft.id;

    try {
      final res = await SupabaseGateway.createOrderFromOcr(
        ocrResultId: resultId,
        fullName: values['fullName']!,
        passportNumber: values['passportNumber']!,
        dateOfBirth: values['dateOfBirth']!,
        placeOfBirth: values['placeOfBirth']!,
        nationality: values['nationality']!,
        gender: values['gender']!,
        passportExpiryDate: values['passportExpiryDate']!,
      );

      final orderNo = res['order_no']?.toString() ?? '';
      final reused = res['customer_reused'] == true;

      // 1. 移除已确认建单的 OCR 草稿
      ocrDrafts.removeWhere((item) => item.id == draft.id);

      // 2. 刷新云端客户档案与批次列表（Website Master List 即时可见该新 Order）
      await Future.wait([
        syncCustomersFromSupabase(),
        syncActiveBatchesFromSupabase(),
      ]);

      final summary = '已创建订单 $orderNo，客户：${reused ? "REUSED (复用)" : "NEW (新客户)"}';
      lastConfirmedOrderSummary = summary;
      auditEvents.insert(
        0,
        '$actor 确认 OCR 已通过云端创建订单 $orderNo (客户: ${reused ? "REUSED" : "NEW"})',
      );
      notifyListeners();
      return null;
    } catch (exception) {
      return 'OCR 订单创建失败，云端未保存：$exception';
    }
  }

  void discardOcrDraft(OcrDraft draft, String actor) {
    ocrDrafts.removeWhere((item) => item.id == draft.id);
    auditEvents.insert(
      0,
      '$actor 废弃了 OCR 草稿：${draft.fullName.isEmpty ? draft.passportNumber : draft.fullName}',
    );
    notifyListeners();
  }

  Future<String?> discardOcrDraftWithSync(OcrDraft draft, String actor) async {
    ocrDrafts.removeWhere((item) => item.id == draft.id);
    final resultId = draft.id.startsWith('remote-ocr-')
        ? draft.id.substring('remote-ocr-'.length)
        : null;
    if (remoteMode && resultId != null) {
      try {
        await SupabaseGateway.discardOcrResult(resultId);
      } catch (_) {}
    }
    auditEvents.insert(
      0,
      '$actor 废弃了 OCR 草稿：${draft.fullName.isEmpty ? draft.passportNumber : draft.fullName}',
    );
    notifyListeners();
    return null;
  }

  String? createManualCustomer(Map<String, String> values, String actor) {
    final error = _validateCustomerValues(values);
    if (error != null) return error;

    final customer = Customer(
      id: 'c-${DateTime.now().microsecondsSinceEpoch}',
      fullName: values['fullName']!.trim().toUpperCase(),
      passportNumber: values['passportNumber']!.trim().toUpperCase(),
      dateOfBirth: values['dateOfBirth']!.trim(),
      placeOfBirth: values['placeOfBirth']!.trim().toUpperCase(),
      nationality: values['nationality']!.trim().toUpperCase(),
      gender: values['gender']!.trim(),
      passportExpiryDate: values['passportExpiryDate']!.trim(),
      businessStatus: values['businessStatus'] ?? 'PENDING',
      createdAt: DateTime.now(),
      createdBy: actor,
      pin: _pinForStorage(values['pin']),
    );
    customers.insert(0, customer);
    auditEvents.insert(0, '$actor 手动创建客户 ${customer.fullName}');
    notifyListeners();
    return null;
  }

  String? updateCustomer(
    Customer customer,
    Map<String, String> values,
    String actor,
  ) {
    final error = _validateCustomerValues(values, excludeId: customer.id);
    if (error != null) return error;

    customer.fullName = values['fullName']!.trim().toUpperCase();
    customer.passportNumber = values['passportNumber']!.trim().toUpperCase();
    customer.dateOfBirth = values['dateOfBirth']!.trim();
    customer.placeOfBirth = values['placeOfBirth']!.trim().toUpperCase();
    customer.nationality = values['nationality']!.trim().toUpperCase();
    customer.gender = values['gender']!.trim();
    customer.passportExpiryDate = values['passportExpiryDate']!.trim();
    customer.businessStatus =
        values['businessStatus'] ?? customer.businessStatus;
    customer.pin = _pinForStorage(values['pin']);
    auditEvents.insert(0, '$actor 编辑客户 ${customer.fullName}');
    notifyListeners();
    return null;
  }

  String? _validateCustomerValues(
    Map<String, String> values, {
    String? excludeId,
    bool checkDuplicate = true,
  }) {
    const requiredKeys = [
      'fullName',
      'passportNumber',
      'dateOfBirth',
      'placeOfBirth',
      'nationality',
      'gender',
      'passportExpiryDate',
    ];
    for (final key in requiredKeys) {
      if ((values[key] ?? '').trim().isEmpty) {
        return '缺少必填字段：${fieldLabel(key)}';
      }
    }
    for (final key in ['dateOfBirth', 'passportExpiryDate']) {
      if (!isMdacDate(values[key]!.trim())) {
        return '${fieldLabel(key)}必须是 DD/MM/YYYY，例如 09/08/1990。';
      }
    }
    if (!customerGenderOptions.contains(values['gender']!.trim())) {
      return '性别请选择“男”或“女”。';
    }
    final businessStatus = values['businessStatus'] ?? 'PENDING';
    if (!customerBusinessStatusOptions.contains(businessStatus)) {
      return '业务状态选择无效，请重新选择。';
    }
    if (checkDuplicate) {
      final passport = values['passportNumber']!.trim().toUpperCase();
      final duplicate = activeCustomers.any(
        (item) =>
            item.id != excludeId && item.passportNumber.toUpperCase() == passport,
      );
      if (duplicate) return '护照号码 $passport 已存在，未保存重复档案。';
    }
    return null;
  }

  String? _pinForStorage(String? value) {
    if (value == null || value.isEmpty) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  String? recordPin(String customerId, String pin, String actor) {
    final customer = findCustomer(customerId);
    final storedPin = _pinForStorage(pin);
    if (customer == null || customer.isDeleted) return '客户不存在或已被删除。';
    if (storedPin == null) return 'PIN 不能为空。';

    customer.pin = storedPin;
    customer.businessStatus = 'PIN_RECEIVED';
    customer.lastSummary = 'PIN 已写入客户档案；保留内部空格';
    auditEvents.insert(0, '$actor 写入客户 ${customer.fullName} 的 Gmail PIN');
    notifyListeners();
    return null;
  }

  List<String> deleteCustomers(List<String> ids, String actor) {
    final outcome = _hardDeleteLocally(ids, actor);
    return outcome.blocked
        .where((item) => item.customerId.isNotEmpty)
        .map((item) => item.customerId)
        .toList(growable: false);
  }

  AutomationTask? activeTaskForCustomer(String customerId) {
    for (final task in tasks) {
      if ((task.status == TaskStatus.queued ||
              task.status == TaskStatus.running) &&
          task.customerIds.contains(customerId)) {
        if (task.items.isNotEmpty) {
          final item = task.items.firstWhere(
            (it) => it['customer_id']?.toString() == customerId,
            orElse: () => const <String, dynamic>{},
          );
          if (item.isNotEmpty && item['status'] == 'SUCCEEDED') {
            continue;
          }
        }
        return task;
      }
    }
    return null;
  }

  Future<String?> createTaskAsync({
    required TaskType type,
    required List<String> customerIds,
    required String actor,
    DateTime? entryDate,
    DateTime? exitDate,
    DateTime? scheduledFor,
  }) async {
    if (!remoteMode) {
      return createTask(
        type: type,
        customerIds: customerIds,
        actor: actor,
        entryDate: entryDate,
        exitDate: exitDate,
      );
    }
    if (type != TaskType.mdacRegistration &&
        type != TaskType.gmailPin &&
        type != TaskType.registrationCheck &&
        type != TaskType.visitPassCheck) {
      return '当前只有 MDAC、Gmail PIN、Check Registration 和 Check Visit Pass Worker 已接入。';
    }
    if (customerIds.isEmpty) return '请先选择客户。';
    if (type == TaskType.mdacRegistration &&
        (entryDate == null || exitDate == null)) {
      return 'MDAC 注册必须提供入境和出境日期。';
    }
    if (type == TaskType.mdacRegistration && exitDate!.isBefore(entryDate!)) {
      return '出境日期不能早于入境日期。';
    }

    final selected = <Customer>[];
    for (final id in customerIds) {
      final customer = findCustomer(id);
      if (customer == null || customer.isDeleted) {
        return '选中的客户已不存在或已被删除，请刷新后重试。';
      }
      if (type == TaskType.mdacRegistration && !customer.hasMdacFields) {
        return '${customer.fullName} 缺少 MDAC 必填资料，不能启动任务。';
      }
      if (type != TaskType.mdacRegistration && !customer.hasQueryFields) {
        return '${customer.fullName} 缺少护照号或国籍，不能启动查询任务。';
      }
      if (activeTaskForCustomer(id) != null) {
        return '${customer.fullName} 已有运行中的任务，系统阻止重复创建。';
      }
      selected.add(customer);
    }

    final customerPayloads = [
      for (final customer in selected)
        {
          'id': customer.id,
          'full_name': customer.fullName,
          'passport_number': customer.passportNumber,
          'date_of_birth': customer.dateOfBirth,
          'place_of_birth': customer.placeOfBirth,
          'nationality': customer.nationality,
          'gender': customer.gender,
          'passport_expiry_date': customer.passportExpiryDate,
        },
    ];

    try {
      if (type == TaskType.gmailPin) {
        await SupabaseGateway.createGmailPinBatch(
          customers: customerPayloads,
          note: '$actor 创建 Gmail PIN 获取批次；PIN 不写入日志',
        );
        auditEvents.insert(
          0,
          '$actor 创建 Gmail PIN 获取批次，共 ${selected.length} 位客户',
        );
        currentWorkerActivity = '已排队，等待本地 Gmail PIN Worker';
      } else if (type == TaskType.registrationCheck) {
        await SupabaseGateway.createRegistrationCheckBatch(
          customers: customerPayloads,
          note: '$actor 创建 Check Registration 批次；只填写不提交',
        );
        auditEvents.insert(
          0,
          '$actor 创建 Check Registration 批次，共 ${selected.length} 位客户；未提交',
        );
        currentWorkerActivity = '已排队，等待本地 Check Registration Worker';
      } else if (type == TaskType.visitPassCheck) {
        final settings = mdacSettings;
        if (settings == null ||
            settings.mdacEmail.trim().isEmpty ||
            settings.mdacPhone.trim().isEmpty ||
            settings.regionCode.trim().isEmpty) {
          return '请先在 MDAC 默认业务配置中填写邮箱、手机号和国家/地区代码。';
        }
        await SupabaseGateway.createVisitPassCheckBatch(
          customers: customerPayloads,
          email: settings.mdacEmail,
          regionCode: settings.regionCode,
          mobile: settings.mdacPhone,
          note: scheduledFor != null
              ? '$actor 预约 Check Visit Pass（${formatScheduleDateTime(scheduledFor)} 自动执行）'
              : '$actor 创建 Check Visit Pass 批次；只填写不提交',
          scheduledFor: scheduledFor,
        );
        auditEvents.insert(
          0,
          scheduledFor != null
              ? '$actor 预约 Check Visit Pass 批次，共 ${selected.length} 位客户，定时 ${formatScheduleDateTime(scheduledFor)}'
              : '$actor 创建 Check Visit Pass 批次，共 ${selected.length} 位客户；未提交',
        );
        currentWorkerActivity = scheduledFor != null
            ? '已预约 ${formatScheduleShort(scheduledFor)} 自动执行 Check Visit Pass'
            : '已排队，等待本地 Check Visit Pass Worker';
      } else {
        await SupabaseGateway.createMdacRegistrationBatch(
          entryDate: entryDate!,
          exitDate: exitDate!,
          customers: customerPayloads,
          note: '$actor 创建 MDAC fill-preview 批次；真实页面只填写不提交',
        );
        auditEvents.insert(
          0,
          '$actor 创建 MDAC fill-preview 批次，共 ${selected.length} 位客户；未提交',
        );
        currentWorkerActivity = '已排队，等待本地 MDAC Worker';
      }
      await Future.wait([
        syncAutomationTasksFromSupabase(),
        syncCustomersFromSupabase(),
        syncMdacBatchMembershipsFromSupabase(),
        syncActiveBatchesFromSupabase(),
      ]);
      notifyListeners();
      return null;
    } catch (exception) {
      return '${taskTypeLabel(type)} 批次创建失败：$exception';
    }
  }

  /// Batch-driven strict task execution (V1.1 Contract)
  /// 严格绑定稳定的 Order ID / Case ID，严禁推测或创建新 Case
  Future<String?> createBatchDrivenTaskAsync({
    required TaskType type,
    required String batchId,
    required List<AppBatchOrder> orders,
    required String actor,
    DateTime? entryDate,
    DateTime? exitDate,
    DateTime? scheduledFor,
  }) async {
    if (!remoteMode) {
      return '离线模式不支持批次驱动任务执行。';
    }
    if (orders.isEmpty) return '请先选择需要执行的订单。';
    if (type != TaskType.mdacRegistration &&
        type != TaskType.gmailPin &&
        type != TaskType.registrationCheck &&
        type != TaskType.visitPassCheck) {
      return '当前只有 MDAC、Gmail PIN、Check Registration 和 Check Visit Pass Worker 已接入。';
    }
    if (type == TaskType.mdacRegistration &&
        (entryDate == null || exitDate == null)) {
      return 'MDAC 注册必须提供入境和出境日期。';
    }
    if (type == TaskType.mdacRegistration && exitDate!.isBefore(entryDate!)) {
      return '出境日期不能早于入境日期。';
    }

    // 1. 执行前严格二次确认当前批次状态及所选订单 (Section 4 双保险)
    final syncErr = await syncActiveBatchesFromSupabase();
    if (syncErr != null) {
      return '无法确认批次当前状态，请检查网络后刷新';
    }
    final isBatchActive = activeBatches.any((b) => b.batchId == batchId);
    if (!isBatchActive) {
      return '当前批次已在管理后台关闭或已归档，无法继续执行任务。';
    }

    final latestBatchOrders = await fetchBatchOrders(batchId);
    final activeCaseIds = latestBatchOrders.map((o) => o.caseId).toSet();
    final invalidOrders =
        orders.where((o) => !activeCaseIds.contains(o.caseId)).toList();
    if (invalidOrders.isNotEmpty) {
      return '所选订单中有 ${invalidOrders.length} 单已被管理后台 Release 或不再属于当前批次，请刷新后重试。';
    }

    // 2. V1.2 Section 10: 执行前逐单重新校验 Execution Context (双重校验 case_id, membership_id, batch_id)
    for (final order in orders) {
      final ctx = await fetchOrderExecutionContext(order.orderId);
      if (ctx == null ||
          ctx.caseId != order.caseId ||
          ctx.membershipId != order.membershipId ||
          ctx.batchId != order.batchId) {
        return '订单已被重新排单或当前批次状态已变化，请刷新后重试。';
      }
    }

    // 3. 构造携带 stable case_id, membership_id, operational_batch_id 的 payload (V1.2 Contract Section 9)
    final customerPayloads = [
      for (final order in orders)
        {
          'id': order.customerId,
          'customer_id': order.customerId,
          'case_id': order.caseId, // 绑定稳定的 customer_cases.id
          'membership_id': order.membershipId, // 绑定当前 unreleased membership
          'operational_batch_id': order.batchId, // 绑定当前 OPEN operational batch
          'full_name': order.displayName,
          'passport_number': order.passportNumber,
          'date_of_birth': findCustomer(order.customerId)?.dateOfBirth ?? '',
          'place_of_birth': findCustomer(order.customerId)?.placeOfBirth ?? '',
          'nationality': findCustomer(order.customerId)?.nationality ?? '',
          'gender': findCustomer(order.customerId)?.gender ?? '',
          'passport_expiry_date':
              findCustomer(order.customerId)?.passportExpiryDate ?? '',
        },
    ];

    try {
      if (type == TaskType.gmailPin) {
        await SupabaseGateway.createGmailPinBatch(
          customers: customerPayloads,
          note: '$actor 从批次 $batchId 触发 Gmail PIN 获取；绑定稳定 Case',
        );
        auditEvents.insert(
          0,
          '$actor 从批次 $batchId 触发 Gmail PIN 获取，共 ${orders.length} 单',
        );
        currentWorkerActivity = '已排队，等待本地 Gmail PIN Worker';
      } else if (type == TaskType.registrationCheck) {
        await SupabaseGateway.createRegistrationCheckBatch(
          customers: customerPayloads,
          note: '$actor 从批次 $batchId 触发 Check Registration；绑定稳定 Case',
        );
        auditEvents.insert(
          0,
          '$actor 从批次 $batchId 触发 Check Registration，共 ${orders.length} 单',
        );
        currentWorkerActivity = '已排队，等待本地 Check Registration Worker';
      } else if (type == TaskType.visitPassCheck) {
        final settings = mdacSettings;
        if (settings == null ||
            settings.mdacEmail.trim().isEmpty ||
            settings.mdacPhone.trim().isEmpty ||
            settings.regionCode.trim().isEmpty) {
          return '请先在 MDAC 默认业务配置中填写邮箱、手机号和国家/地区代码。';
        }
        await SupabaseGateway.createVisitPassCheckBatch(
          customers: customerPayloads,
          email: settings.mdacEmail,
          regionCode: settings.regionCode,
          mobile: settings.mdacPhone,
          note: scheduledFor != null
              ? '$actor 从批次 $batchId 预约 Check Visit Pass（${formatScheduleDateTime(scheduledFor)} 自动执行）'
              : '$actor 从批次 $batchId 触发 Check Visit Pass；绑定稳定 Case',
          scheduledFor: scheduledFor,
        );
        auditEvents.insert(
          0,
          scheduledFor != null
              ? '$actor 从批次 $batchId 预约 Check Visit Pass，共 ${orders.length} 单，定时 ${formatScheduleDateTime(scheduledFor)}'
              : '$actor 从批次 $batchId 触发 Check Visit Pass，共 ${orders.length} 单',
        );
        currentWorkerActivity = scheduledFor != null
            ? '已预约 ${formatScheduleShort(scheduledFor)} 自动执行 Check Visit Pass'
            : '已排队，等待本地 Check Visit Pass Worker';
      } else {
        await SupabaseGateway.createMdacRegistrationBatch(
          entryDate: entryDate!,
          exitDate: exitDate!,
          customers: customerPayloads,
          note: '$actor 从批次 $batchId 触发 MDAC fill-preview；绑定稳定 Case',
        );
        auditEvents.insert(
          0,
          '$actor 从批次 $batchId 触发 MDAC 注册，共 ${orders.length} 单',
        );
        currentWorkerActivity = '已排队，等待本地 MDAC Worker';
      }

      await Future.wait([
        syncAutomationTasksFromSupabase(),
        syncCustomersFromSupabase(),
        syncActiveBatchesFromSupabase(),
      ]);
      notifyListeners();
      return null;
    } catch (exception) {
      return '${taskTypeLabel(type)} 批次执行失败：$exception';
    }
  }

  String? createTask({
    required TaskType type,
    required List<String> customerIds,
    required String actor,
    DateTime? entryDate,
    DateTime? exitDate,
  }) {
    if (customerIds.isEmpty) return '请先选择客户。';
    final selected = <Customer>[];
    for (final id in customerIds) {
      final customer = findCustomer(id);
      if (customer == null || customer.isDeleted) {
        return '选中的客户已不存在或已被删除，请刷新后重试。';
      }
      if (!customer.hasMdacFields) {
        return '${customer.fullName} 缺少 MDAC 必填资料，不能启动任务。';
      }
      if (activeTaskForCustomer(id) != null) {
        return '${customer.fullName} 已有运行中的任务，系统阻止重复创建。';
      }
      selected.add(customer);
    }
    if (type == TaskType.mdacRegistration &&
        (entryDate == null || exitDate == null)) {
      return 'MDAC 注册必须提供入境和出境日期。';
    }
    if (type == TaskType.mdacRegistration && exitDate!.isBefore(entryDate!)) {
      return '出境日期不能早于入境日期。';
    }

    final task = AutomationTask(
      id: 'task-${DateTime.now().microsecondsSinceEpoch}',
      type: type,
      customerIds: selected.map((customer) => customer.id).toList(),
      createdAt: DateTime.now(),
      createdBy: actor,
      entryDate: entryDate,
      exitDate: exitDate,
      note: '已写入客户快照，等待离线测试 Worker 领取',
    );
    tasks.insert(0, task);
    auditEvents.insert(
      0,
      '$actor 创建 ${taskTypeLabel(type)} 批次，共 ${selected.length} 位客户',
    );
    notifyListeners();
    _runDryWorker(task);
    return null;
  }

  Future<void> _runDryWorker(AutomationTask task) async {
    await Future<void>.delayed(const Duration(milliseconds: 700));
    task.status = TaskStatus.running;
    task.note = 'Worker 已领取任务，逐项执行中';
    currentWorkerActivity =
        '${taskTypeLabel(task.type)} · ${task.customerIds.length} 项处理中';
    notifyListeners();

    for (final customerId in task.customerIds) {
      await Future<void>.delayed(const Duration(milliseconds: 650));
      final customer = findCustomer(customerId);
      if (customer == null ||
          customer.isDeleted ||
          customer.businessStatus == 'ACTION_REQUIRED') {
        task.failedCount += 1;
      } else {
        task.successCount += 1;
        if (task.type == TaskType.mdacRegistration) {
          customer.businessStatus = 'MDAC_REGISTERED';
          customer.registrationNumber =
              'DRY-${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}';
          customer.lastSummary = 'dry-run 注册成功；真实网页执行尚未启用';
        } else if (task.type == TaskType.gmailPin) {
          recordPin(customer.id, 'DRY-PIN', 'dry-run Worker');
          customer.lastSummary = 'dry-run IMAP 匹配成功；真实邮箱尚未接入';
        } else if (task.type == TaskType.registrationCheck) {
          customer.businessStatus = 'REGISTRATION_CHECKED';
          customer.lastSummary = 'dry-run 查询结果：保存原始摘要';
        } else if (task.type == TaskType.visitPassCheck) {
          customer.businessStatus = 'VISIT_PASS_CHECKED';
          customer.lastSummary = 'dry-run 查询结果：保存原始摘要';
        }
      }
      notifyListeners();
    }

    if (task.failedCount == task.totalCount) {
      task.status = TaskStatus.failed;
    } else if (task.failedCount > 0) {
      task.status = TaskStatus.partialSuccess;
    } else {
      task.status = TaskStatus.succeeded;
    }
    task.note = task.failedCount > 0
        ? '失败项已停止，不伪装为成功；可按规则重试'
        : '批次完成，结果已逐项写回演示数据层';
    currentWorkerActivity = '空闲，等待任务';
    auditEvents.insert(
      0,
      'Worker 完成 ${taskTypeLabel(task.type)} 批次 ${task.id}',
    );
    notifyListeners();
  }

  void recordExport(List<String> ids, String actor) {
    auditEvents.insert(
      0,
      '$actor 导出选定客户 Excel/CSV 清单，共 ${ids.length} 位（已获 PIN）；字段：姓名、护照号、PIN、注册 Gmail、注册手机号',
    );
    notifyListeners();
  }

  void addAccount(String name, UserRole role, String actor) {
    auditEvents.insert(
      0,
      '$actor 创建演示账号 $name（${roleLabel(role)}），首次登录须修改临时密码',
    );
    notifyListeners();
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({required this.onLogin, super.key});

  final Future<void> Function(String name, UserRole role) onLogin;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final identifierController = TextEditingController(text: 'owner@mdac.local');
  final passwordController = TextEditingController(text: 'demo123');
  bool obscure = true;
  String? error;

  @override
  void dispose() {
    identifierController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final identifier = identifierController.text.trim().toLowerCase();
    final password = passwordController.text;
    if (SupabaseGateway.isConfigured) {
      try {
        final session = await SupabaseGateway.signIn(
          email: identifier,
          password: password,
        );
        await widget.onLogin(
          session.name,
          session.role == 'OWNER' ? UserRole.owner : UserRole.operator,
        );
      } catch (exception) {
        if (!mounted) return;
        setState(
          () =>
              error = exception.toString().replaceFirst('AuthException: ', ''),
        );
      }
      return;
    }
    if (password.trim() != 'demo123' ||
        ![
          'owner@mdac.local',
          'operator1@mdac.local',
          'operator2@mdac.local',
        ].contains(identifier)) {
      setState(() => error = '演示账号或密码不正确。可使用 demo123 登录。');
      return;
    }
    final isOwner = identifier.startsWith('owner');
    widget.onLogin(
      isOwner
          ? '粉肠哥'
          : identifier.startsWith('operator1')
          ? 'Alicia'
          : 'Marcus',
      isOwner ? UserRole.owner : UserRole.operator,
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 760;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [AppTheme.deep, Color(0xFF0A5D62)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 980),
                child: Row(
                  children: [
                    if (!compact)
                      Expanded(
                        flex: 5,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 48, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const BrandMark(inverted: true),
                              const SizedBox(height: 40),
                              Text(
                                '护照资料与\nMDAC 任务，一处掌握。',
                                style: Theme.of(context).textTheme.headlineLarge
                                    ?.copyWith(
                                      color: Colors.white,
                                      fontSize: 42,
                                    ),
                              ),
                              const SizedBox(height: 18),
                              Text(
                                '从 OCR 审核、客户档案到批量任务队列，\n让办公室 Worker 安静地在后台工作。',
                                style: Theme.of(context).textTheme.bodyLarge
                                    ?.copyWith(
                                      color: Colors.white70,
                                      height: 1.6,
                                    ),
                              ),
                              const SizedBox(height: 38),
                              const LoginFeature(
                                icon: Icons.document_scanner_outlined,
                                title: 'OCR 先审后建档',
                                caption: '低置信度字段不会直接进入业务流程',
                              ),
                              const LoginFeature(
                                icon: Icons.alt_route_rounded,
                                title: '任务与客户状态分离',
                                caption: '每个批次都保留可追溯的执行历史',
                              ),
                              const LoginFeature(
                                icon: Icons.lock_outline_rounded,
                                title: '私密资料边界',
                                caption: '演示版本不连接真实护照或邮箱数据',
                              ),
                            ],
                          ),
                        ),
                      ),
                    Expanded(
                      flex: 4,
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '欢迎回来',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineMedium,
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                '登录 MDAC Desk 演示工作区',
                                style: TextStyle(color: AppTheme.muted),
                              ),
                              const SizedBox(height: 28),
                              TextField(
                                controller: identifierController,
                                keyboardType: TextInputType.emailAddress,
                                decoration: const InputDecoration(
                                  labelText: '登录标识',
                                  prefixIcon: Icon(
                                    Icons.alternate_email_rounded,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              TextField(
                                controller: passwordController,
                                obscureText: obscure,
                                onSubmitted: (_) => submit(),
                                decoration: InputDecoration(
                                  labelText: '密码',
                                  prefixIcon: const Icon(Icons.key_rounded),
                                  suffixIcon: IconButton(
                                    onPressed: () =>
                                        setState(() => obscure = !obscure),
                                    icon: Icon(
                                      obscure
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                  ),
                                ),
                              ),
                              if (error != null) ...[
                                const SizedBox(height: 12),
                                Text(
                                  error!,
                                  style: const TextStyle(
                                    color: AppTheme.danger,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 20),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: submit,
                                  icon: const Icon(Icons.arrow_forward_rounded),
                                  label: const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 13),
                                    child: Text('进入工作区'),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: AppTheme.canvas,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Text(
                                  '演示账号\nowner@mdac.local / demo123\noperator1@mdac.local / demo123',
                                  style: TextStyle(
                                    color: AppTheme.muted,
                                    height: 1.5,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MdacShell extends StatefulWidget {
  const MdacShell({
    required this.repository,
    required this.userName,
    required this.role,
    required this.onSignOut,
    super.key,
  });

  final DemoRepository repository;
  final String userName;
  final UserRole role;
  final VoidCallback onSignOut;

  @override
  State<MdacShell> createState() => _MdacShellState();
}

class _MdacShellState extends State<MdacShell> {
  AppSection section = AppSection.overview;
  String? customerStatusFilter;
  List<String>? preSelectedCustomerIds;

  void open(AppSection target) => setState(() {
    section = target;
    if (target != AppSection.customers) {
      customerStatusFilter = null;
      preSelectedCustomerIds = null;
    }
  });

  void openCustomers([String? statusFilter]) => setState(() {
    customerStatusFilter = statusFilter;
    preSelectedCustomerIds = null;
    section = AppSection.customers;
  });

  void openCustomersWithSelection(List<String> customerIds) => setState(() {
    customerStatusFilter = null;
    preSelectedCustomerIds = List<String>.from(customerIds);
    section = AppSection.customers;
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 840;
        final content = AnimatedBuilder(
          animation: widget.repository,
          builder: (context, _) => _sectionContent(),
        );
        return Scaffold(
          body: wide
              ? Row(
                  children: [
                    SideRail(
                      current: section,
                      onSelect: open,
                      userName: widget.userName,
                      role: widget.role,
                      onSignOut: widget.onSignOut,
                      repository: widget.repository,
                    ),
                    Expanded(child: content),
                  ],
                )
              : content,
          bottomNavigationBar: wide
              ? null
              : MobileNav(current: section, onSelect: open),
        );
      },
    );
  }

  Widget _sectionContent() {
    switch (section) {
      case AppSection.overview:
        return ActiveBatchesScreen(
          repository: widget.repository,
          userName: widget.userName,
          role: widget.role,
          onNavigate: open,
        );
      case AppSection.customers:
        return CustomersScreen(
          repository: widget.repository,
          actor: widget.userName,
          role: widget.role,
          initialBusinessStatusFilter: customerStatusFilter,
          initialSelectedCustomerIds: preSelectedCustomerIds,
        );
      case AppSection.tasks:
        return TasksScreen(
          repository: widget.repository,
          onOpenCustomersWithSelection: openCustomersWithSelection,
        );
      case AppSection.settings:
        return SettingsScreen(
          repository: widget.repository,
          actor: widget.userName,
          role: widget.role,
          onSignOut: widget.onSignOut,
        );
    }
  }
}

class SideRail extends StatelessWidget {
  const SideRail({
    required this.current,
    required this.onSelect,
    required this.userName,
    required this.role,
    required this.onSignOut,
    required this.repository,
    super.key,
  });

  final AppSection current;
  final ValueChanged<AppSection> onSelect;
  final String userName;
  final UserRole role;
  final VoidCallback onSignOut;
  final DemoRepository repository;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 248,
      color: AppTheme.deep,
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const BrandMark(inverted: true),
          const SizedBox(height: 44),
          const Text(
            'WORKSPACE',
            style: TextStyle(
              color: Color(0xFF8FB8B5),
              fontWeight: FontWeight.w700,
              fontSize: 11,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          RailItem(
            icon: Icons.view_agenda_rounded,
            label: '批次工作台',
            selected: current == AppSection.overview,
            onTap: () => onSelect(AppSection.overview),
          ),
          RailItem(
            icon: Icons.people_alt_outlined,
            label: '客户总库 (历史)',
            selected: current == AppSection.customers,
            onTap: () => onSelect(AppSection.customers),
          ),
          RailItem(
            icon: Icons.layers_outlined,
            label: '任务队列',
            selected: current == AppSection.tasks,
            onTap: () => onSelect(AppSection.tasks),
          ),
          const SizedBox(height: 26),
          const Text(
            'SYSTEM',
            style: TextStyle(
              color: Color(0xFF8FB8B5),
              fontWeight: FontWeight.w700,
              fontSize: 11,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          RailItem(
            icon: Icons.tune_rounded,
            label: '系统设置',
            selected: current == AppSection.settings,
            onTap: () => onSelect(AppSection.settings),
          ),
          const Spacer(),
          InkWell(
            onTap: () => showWorkersHealthDialog(context, repository),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: repository.onlineWorkersCount == 5
                      ? const Color(0xFF35B778).withValues(alpha: .35)
                      : Colors.white.withValues(alpha: .15),
                ),
              ),
              child: Row(
                children: [
                  WorkerDot(
                    active: repository.onlineWorkersCount > 0,
                    light: repository.onlineWorkersCount == 5,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${repository.onlineWorkersCount}/5 Worker 在线',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          repository.onlineWorkersCount == 5
                              ? '全部 5 项服务就绪 · 点击查看'
                              : '点击查看各 Worker 详细心跳',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .55),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Colors.white38,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Avatar(name: userName, dark: true),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      userName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      roleLabel(role),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: .55),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onSignOut,
                tooltip: '退出登录',
                color: Colors.white70,
                icon: const Icon(Icons.logout_rounded, size: 18),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class MobileNav extends StatelessWidget {
  const MobileNav({required this.current, required this.onSelect, super.key});

  final AppSection current;
  final ValueChanged<AppSection> onSelect;

  @override
  Widget build(BuildContext context) {
    final index = AppSection.values.indexOf(current);
    return NavigationBar(
      selectedIndex: index,
      onDestinationSelected: (value) => onSelect(AppSection.values[value]),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.view_agenda_outlined),
          selectedIcon: Icon(Icons.view_agenda_rounded),
          label: '批次工作台',
        ),
        NavigationDestination(
          icon: Icon(Icons.people_outline),
          selectedIcon: Icon(Icons.people_alt_rounded),
          label: '客户总库',
        ),
        NavigationDestination(
          icon: Icon(Icons.layers_outlined),
          selectedIcon: Icon(Icons.layers_rounded),
          label: '任务',
        ),
        NavigationDestination(
          icon: Icon(Icons.tune_outlined),
          selectedIcon: Icon(Icons.tune_rounded),
          label: '设置',
        ),
      ],
    );
  }
}

void showWorkersHealthDialog(BuildContext context, DemoRepository repository) {
  showDialog<void>(
    context: context,
    builder: (dlgCtx) => StatefulBuilder(
      builder: (dlgCtx, setDlgState) {
        final health = repository.workersHealth;
        final services = [
          ('mdac', 'MDAC 自动注册', Icons.app_registration_rounded),
          ('reg_check', '登记核验 (Registration)', Icons.how_to_reg_rounded),
          ('visit_pass', 'Visit Pass 核验', Icons.badge_outlined),
          ('ocr', 'Azure 护照 OCR', Icons.document_scanner_rounded),
          ('gmail_pin', 'Gmail PIN 抓取', Icons.mark_email_read_rounded),
        ];

        return AlertDialog(
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.teal.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.monitor_heart_rounded, color: AppTheme.teal),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Worker 运行健康监控', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    Text(
                      '${repository.onlineWorkersCount}/5 项服务在线运行',
                      style: TextStyle(
                        fontSize: 12,
                        color: repository.onlineWorkersCount == 5 ? const Color(0xFF16A34A) : AppTheme.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...services.map((item) {
                    final key = item.$1;
                    final title = item.$2;
                    final icon = item.$3;
                    final info = health[key] is Map ? Map<String, dynamic>.from(health[key] as Map) : null;
                    final isOnline = info?['is_online'] == true;
                    final lastSeen = info?['last_seen_at'] != null
                        ? DateTime.tryParse(info!['last_seen_at'].toString())?.toLocal()
                        : null;
                    final hostname = info?['hostname']?.toString() ?? '未知';

                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                      decoration: BoxDecoration(
                        color: isOnline ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isOnline ? const Color(0xFFBBF7D0) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            icon,
                            size: 22,
                            color: isOnline ? const Color(0xFF16A34A) : Colors.grey,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      title,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: isOnline ? const Color(0xFF15803D) : AppTheme.ink,
                                      ),
                                    ),
                                    const Spacer(),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: isOnline ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 7,
                                            height: 7,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: isOnline ? const Color(0xFF16A34A) : Colors.grey,
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            isOnline ? '正常在线' : '离线未运行',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: isOnline ? const Color(0xFF15803D) : Colors.grey.shade600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  lastSeen != null
                                      ? '主机: $hostname · 最近心跳: ${formatDateTime(lastSeen)}'
                                      : '主机: $hostname · 暂无心跳',
                                  style: const TextStyle(fontSize: 11, color: AppTheme.muted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFF2563EB)),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '提示：本地 Worker 心跳间隔为 60 秒。若服务显示离线，请双击电脑桌面的「一键重启Workers.bat」即可启动。已包含单实例防重复保护。',
                            style: TextStyle(fontSize: 11, color: Color(0xFF1E40AF), height: 1.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                await repository.syncWorkersHealthFromSupabase();
                setDlgState(() {});
              },
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('刷新状态'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dlgCtx),
              child: const Text('我知道了'),
            ),
          ],
        );
      },
    ),
  );
}

class WorkerStatusChip extends StatelessWidget {
  const WorkerStatusChip({required this.repository, super.key});
  final DemoRepository repository;

  @override
  Widget build(BuildContext context) {
    final online = repository.onlineWorkersCount;
    final allGood = online == 5;
    return InkWell(
      onTap: () => showWorkersHealthDialog(context, repository),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: allGood ? const Color(0xFFECFDF5) : const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: allGood ? const Color(0xFFA7F3D0) : const Color(0xFFFDE68A),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: allGood ? const Color(0xFF10B981) : (online > 0 ? const Color(0xFFF59E0B) : Colors.grey),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              'Worker $online/5 在线',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: allGood ? const Color(0xFF047857) : (online > 0 ? const Color(0xFFB45309) : Colors.grey.shade700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class OverviewScreen extends StatelessWidget {
  const OverviewScreen({
    required this.repository,
    required this.userName,
    required this.onNavigate,
    required this.onOpenCustomers,
    super.key,
  });

  final DemoRepository repository;
  final String userName;
  final ValueChanged<AppSection> onNavigate;
  final ValueChanged<String?> onOpenCustomers;

  @override
  Widget build(BuildContext context) {
    final active = repository.activeCustomers;
    final pending = active
        .where((customer) => customer.businessStatus == 'PENDING')
        .length;
    final attention = active
        .where((customer) => customer.businessStatus == 'ACTION_REQUIRED')
        .length;
    final running = repository.tasks
        .where(
          (task) =>
              task.status == TaskStatus.queued ||
              task.status == TaskStatus.running,
        )
        .length;
    return AppPage(
      eyebrow: 'SATURDAY · 22 AUG 2026',
      title: '早上好，$userName',
      subtitle: '把今天的资料处理，拆成清晰而可追踪的下一步。',
      trailing: WorkerStatus(repository: repository),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 0, 28, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final cardWidth = constraints.maxWidth < 680
                    ? constraints.maxWidth
                    : 210.0;
                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    StatCard(
                      width: cardWidth,
                      label: '活跃客户',
                      value: '${active.length}',
                      caption: '软删除记录不计入',
                      icon: Icons.people_alt_outlined,
                      tint: AppTheme.mint,
                      onTap: () => onOpenCustomers(null),
                    ),
                    StatCard(
                      width: cardWidth,
                      label: '待处理资料',
                      value: '$pending',
                      caption: '可以开始下一步',
                      icon: Icons.pending_actions_rounded,
                      tint: const Color(0xFFFFEBD8),
                      onTap: () =>
                          onOpenCustomers(businessStatusLabel('PENDING')),
                    ),
                    StatCard(
                      width: cardWidth,
                      label: '运行中任务',
                      value: '$running',
                      caption: '手机与 Worker 已解耦',
                      icon: Icons.sync_rounded,
                      tint: const Color(0xFFE0EDF8),
                      onTap: () => onNavigate(AppSection.tasks),
                    ),
                    StatCard(
                      width: cardWidth,
                      label: '需要关注',
                      value: '$attention',
                      caption: '不确定结果不会伪装成功',
                      icon: Icons.error_outline_rounded,
                      tint: const Color(0xFFFFE2E0),
                      onTap: () => onOpenCustomers(
                        businessStatusLabel('ACTION_REQUIRED'),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 28),
            LayoutBuilder(
              builder: (context, constraints) {
                final quickStart = SectionCard(
                  title: '快速开始',
                  actionLabel: '查看客户',
                  onAction: () => onNavigate(AppSection.customers),
                  child: Column(
                    children: [
                      QuickAction(
                        icon: Icons.document_scanner_outlined,
                        title: '导入护照并审核 OCR',
                        caption: '图片或多护照 PDF · 先确认再建档',
                        color: AppTheme.teal,
                        onTap: () => onNavigate(AppSection.customers),
                      ),
                      const Divider(height: 24),
                      QuickAction(
                        icon: Icons.flight_takeoff_outlined,
                        title: '启动 MDAC 批量注册',
                        caption: '选择客户 · 统一输入出入境日期',
                        color: AppTheme.orange,
                        onTap: () => onNavigate(AppSection.customers),
                      ),
                      const Divider(height: 24),
                      QuickAction(
                        icon: Icons.mark_email_read_outlined,
                        title: '获取 Gmail PIN',
                        caption: '未部署云端邮箱 Worker',

                        color: const Color(0xFF6B78D6),
                        onTap: () => onNavigate(AppSection.customers),
                      ),
                    ],
                  ),
                );
                final taskStatus = SectionCard(
                  title: '任务状态',
                  actionLabel: '打开队列',
                  onAction: () => onNavigate(AppSection.tasks),
                  child: Column(
                    children: repository.tasks
                        .take(3)
                        .map((task) => TaskMiniRow(task: task))
                        .toList(),
                  ),
                );
                if (constraints.maxWidth < 680) {
                  return Column(
                    children: [
                      quickStart,
                      const SizedBox(height: 18),
                      taskStatus,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: quickStart),
                    const SizedBox(width: 18),
                    Expanded(flex: 4, child: taskStatus),
                  ],
                );
              },
            ),
            const SizedBox(height: 28),
            LayoutBuilder(
              builder: (context, constraints) {
                final principles = [
                  Principle(
                    icon: Icons.fact_check_outlined,
                    title: '先审核',
                    body: 'OCR 结果必须经过人工确认，缺少字段或重复护照号时阻止建档。',
                  ),
                  Principle(
                    icon: Icons.lock_clock_outlined,
                    title: '可追溯',
                    body: '客户状态与任务状态分离，批次、逐项结果和审计动作都保留。',
                  ),
                  Principle(
                    icon: Icons.shield_outlined,
                    title: '不冒险',
                    body: 'fill-preview、失败和不确定结果不会写成真实成功。',
                  ),
                ];
                final content = constraints.maxWidth < 680
                    ? Column(
                        children: [
                          for (
                            var index = 0;
                            index < principles.length;
                            index++
                          ) ...[
                            principles[index],
                            if (index < principles.length - 1)
                              const SizedBox(height: 12),
                          ],
                        ],
                      )
                    : Row(
                        children: [
                          for (
                            var index = 0;
                            index < principles.length;
                            index++
                          ) ...[
                            Expanded(child: principles[index]),
                            if (index < principles.length - 1)
                              const SizedBox(width: 16),
                          ],
                        ],
                      );
                return SectionCard(title: '处理原则', child: content);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomerBatchGroup {
  _CustomerBatchGroup({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconColor,
    required this.badgeColor,
    required this.customers,
    this.batchTime,
    this.customName,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color iconColor;
  final Color badgeColor;
  final List<Customer> customers;
  final DateTime? batchTime;
  final String? customName;
}

class _BatchBucket {
  _BatchBucket({
    this.task,
    this.membership,
    required this.batchTime,
    required this.customers,
  });

  final AutomationTask? task;
  final MdacBatchMembership? membership;
  final DateTime batchTime;
  final List<Customer> customers;
}

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({
    required this.repository,
    required this.actor,
    required this.role,
    this.initialBusinessStatusFilter,
    this.initialSelectedCustomerIds,
    super.key,
  });

  final DemoRepository repository;
  final String actor;
  final UserRole role;
  final String? initialBusinessStatusFilter;
  final List<String>? initialSelectedCustomerIds;

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final searchController = TextEditingController();
  final selected = <String>{};
  final Set<String> _expandedGroupIds = <String>{};
  final Map<String, String> _customGroupNames = <String, String>{};
  late String businessStatusFilter;
  String customerFunnelFilter = 'ALL';
  String createdDateFilter = '全部日期';
  String nationalityFilter = '全部国家';
  DateTimeRange? createdDateRange;
  bool onlyWithPinFilter = false;
  String sortOption = 'DEFAULT'; // 'DEFAULT' (录入时间倒序), 'NAME_ASC' (姓名 A-Z), 'NAME_DESC' (姓名 Z-A)

  Iterable<Customer> get _unarchivedActiveCustomers =>
      widget.repository.activeCustomers.where(
        (c) => c.businessStatus != 'ARCHIVED',
      );

  int get allCount => _unarchivedActiveCustomers.length;
  int get needMdacCount => _unarchivedActiveCustomers
      .where((c) => c.businessStatus == 'PENDING')
      .length;
  int get needPinCount => _unarchivedActiveCustomers
      .where((c) => c.businessStatus != 'PENDING' && (c.pin ?? '').trim().isEmpty)
      .length;
  int get needVisitPassCount => _unarchivedActiveCustomers
      .where((c) => (c.pin ?? '').trim().isNotEmpty && c.businessStatus != 'VISIT_PASS_CHECKED')
      .length;
  int get completedCount => _unarchivedActiveCustomers
      .where((c) => c.businessStatus == 'VISIT_PASS_CHECKED')
      .length;
  int get archivedCount => widget.repository.activeCustomers
      .where((c) => c.businessStatus == 'ARCHIVED')
      .length;

  Widget _buildFunnelBar() {
    final tabs = [
      ('ALL', '全部客户', allCount, Icons.people_alt_rounded, AppTheme.teal),
      ('NEED_MDAC', '待办 MDAC', needMdacCount, Icons.hourglass_top_rounded, const Color(0xFFEA580C)),
      ('NEED_PIN', '待取 PIN', needPinCount, Icons.vpn_key_rounded, const Color(0xFF2563EB)),
      ('NEED_VISIT_PASS', '待查 Visit Pass', needVisitPassCount, Icons.badge_outlined, const Color(0xFF0D9488)),
      ('COMPLETED', '已完成', completedCount, Icons.check_circle_rounded, const Color(0xFF16A34A)),
      ('ARCHIVED', '已归档', archivedCount, Icons.inventory_2_rounded, const Color(0xFF64748B)),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: tabs.map((tab) {
          final key = tab.$1;
          final title = tab.$2;
          final count = tab.$3;
          final icon = tab.$4;
          final themeColor = tab.$5;
          final isSelected = customerFunnelFilter == key;

          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              onTap: () {
                setState(() {
                  customerFunnelFilter = key;
                  selected.clear();
                });
                if (key == 'ARCHIVED' &&
                    widget.repository.remoteMode &&
                    !widget.repository.archivedCustomersLoaded &&
                    !widget.repository.archivedCustomersLoading) {
                  widget.repository.syncArchivedCustomersFromSupabase().then((err) {
                    if (err != null && mounted) {
                      showToast(context, err, error: true);
                    }
                  });
                }
              },
              borderRadius: BorderRadius.circular(12),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: isSelected ? themeColor : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected ? themeColor : AppTheme.line,
                    width: isSelected ? 1.5 : 1,
                  ),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: themeColor.withValues(alpha: 0.25),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: 16,
                      color: isSelected ? Colors.white : themeColor,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                        color: isSelected ? Colors.white : AppTheme.ink,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? Colors.white.withValues(alpha: 0.25)
                            : (count > 0 ? themeColor.withValues(alpha: 0.12) : const Color(0xFFF1F5F9)),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        key == 'ARCHIVED' &&
                                widget.repository.remoteMode &&
                                !widget.repository.archivedCustomersLoaded
                            ? (widget.repository.archivedCustomersLoading ? '...' : '按需')
                            : '$count',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: isSelected
                              ? Colors.white
                              : (count > 0 ? themeColor : AppTheme.muted),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    businessStatusFilter = widget.initialBusinessStatusFilter ?? '全部';
    if (widget.initialSelectedCustomerIds != null &&
        widget.initialSelectedCustomerIds!.isNotEmpty) {
      selected.addAll(widget.initialSelectedCustomerIds!);
    }
    if (widget.repository.remoteMode) {
      widget.repository.syncMdacBatchMembershipsFromSupabase().then((_) {
        if (mounted) setState(() {});
      });
      if (widget.repository.tasks.isEmpty) {
        widget.repository.syncAutomationTasksFromSupabase().then((_) {
          if (mounted) setState(() {});
        });
      }
    }
  }

  @override
  void didUpdateWidget(CustomersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSelectedCustomerIds != null &&
        widget.initialSelectedCustomerIds!.isNotEmpty &&
        widget.initialSelectedCustomerIds != oldWidget.initialSelectedCustomerIds) {
      setState(() {
        selected.addAll(widget.initialSelectedCustomerIds!);
      });
    }
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  List<String> get availableNationalities {
    final values =
        widget.repository.activeCustomers
            .map((customer) => customer.nationality.trim().toUpperCase())
            .where((value) => value.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    return ['全部国家', ...values];
  }

  List<Customer> get filtered {
    final query = searchController.text.trim().toLowerCase();
    final viewingArchived = customerFunnelFilter == 'ARCHIVED' ||
        businessStatusFilter == businessStatusLabel('ARCHIVED');
    final result = widget.repository.activeCustomers.where((customer) {
      final isArchived = customer.businessStatus == 'ARCHIVED';
      if (viewingArchived && !isArchived) return false;
      if (!viewingArchived && isArchived) return false;

      final matchesQuery =
          query.isEmpty ||
          customer.fullName.toLowerCase().contains(query) ||
          customer.passportNumber.toLowerCase().contains(query);

      final matchesFunnel = switch (customerFunnelFilter) {
        'NEED_MDAC' => customer.businessStatus == 'PENDING',
        'NEED_PIN' => customer.businessStatus != 'PENDING' && (customer.pin ?? '').trim().isEmpty,
        'NEED_VISIT_PASS' => (customer.pin ?? '').trim().isNotEmpty && customer.businessStatus != 'VISIT_PASS_CHECKED',
        'COMPLETED' => customer.businessStatus == 'VISIT_PASS_CHECKED',
        'ARCHIVED' => customer.businessStatus == 'ARCHIVED',
        _ => true,
      };

      final matchesStatus =
          businessStatusFilter == '全部' ||
          businessStatusLabel(customer.businessStatus) == businessStatusFilter;
      final matchesDate = matchesCustomerCreatedDateFilter(
        customer.createdAt,
        createdDateFilter,
        customRange: createdDateRange,
      );
      final matchesNationality =
          nationalityFilter == '全部国家' ||
          customer.nationality.trim().toUpperCase() == nationalityFilter;
      final matchesPin =
          !onlyWithPinFilter || (customer.pin ?? '').trim().isNotEmpty;
      return matchesQuery &&
          matchesFunnel &&
          matchesStatus &&
          matchesDate &&
          matchesNationality &&
          matchesPin;
    }).toList();
    if (sortOption == 'NAME_ASC') {
      result.sort((left, right) => left.fullName.trim().toLowerCase().compareTo(right.fullName.trim().toLowerCase()));
    } else if (sortOption == 'NAME_DESC') {
      result.sort((left, right) => right.fullName.trim().toLowerCase().compareTo(left.fullName.trim().toLowerCase()));
    } else {
      result.sort((left, right) => right.createdAt.compareTo(left.createdAt));
    }
    return result;
  }

  Future<void> selectCreatedDateFilter(String value) async {
    if (value != '自定义范围') {
      setState(() {
        createdDateFilter = value;
        createdDateRange = null;
      });
      return;
    }
    final today = _dateOnly(DateTime.now());
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: today,
      initialDateRange:
          createdDateRange ??
          DateTimeRange(
            start: today.subtract(const Duration(days: 29)),
            end: today,
          ),
      helpText: '选择客户录入日期范围',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (!mounted || range == null) return;
    setState(() {
      createdDateFilter = value;
      createdDateRange = range;
    });
  }

  String get createdDateFilterLabel {
    if (createdDateFilter == '自定义范围' && createdDateRange != null) {
      return '录入：${formatShortDate(createdDateRange!.start)} - '
          '${formatShortDate(createdDateRange!.end)}';
    }
    return createdDateFilter == '全部日期' ? '录入日期' : '录入：$createdDateFilter';
  }

  void clearCustomerFilters() {
    setState(() {
      customerFunnelFilter = 'ALL';
      businessStatusFilter = '全部';
      createdDateFilter = '全部日期';
      nationalityFilter = '全部国家';
      createdDateRange = null;
      onlyWithPinFilter = false;
      sortOption = 'DEFAULT';
    });
  }

  void toggleAll(List<Customer> list) {
    setState(() {
      if (list.isNotEmpty &&
          list.every((customer) => selected.contains(customer.id))) {
        selected.removeAll(list.map((customer) => customer.id));
      } else {
        selected.addAll(list.map((customer) => customer.id));
      }
    });
  }

  String _formatBatchTitle(DateTime batchTime) {
    final localTime = batchTime.toLocal();
    final now = DateTime.now();
    final today = _dateOnly(now);
    final targetDay = _dateOnly(localTime);
    final difference = today.difference(targetDay).inDays;
    final timeStr =
        '${localTime.hour.toString().padLeft(2, '0')}:${localTime.minute.toString().padLeft(2, '0')}';

    if (difference == 0) {
      return '今日 MDAC 注册 · $timeStr 批次';
    } else if (difference == 1) {
      return '昨日 MDAC 注册 · $timeStr 批次';
    } else if (localTime.year == now.year) {
      return '${localTime.month}月${localTime.day}日 MDAC 注册 · $timeStr 批次';
    } else {
      return '${localTime.year}年${localTime.month}月${localTime.day}日 MDAC 注册 · $timeStr 批次';
    }
  }

  List<_CustomerBatchGroup> _buildCustomerGroups(List<Customer> customerList) {
    // 1. Map customerId -> latest MDAC batch membership from remote DB
    final customerMdacBatch = <String, MdacBatchMembership>{};
    for (final batch in widget.repository.mdacBatchMemberships) {
      for (final customerId in batch.customerIds) {
        final existing = customerMdacBatch[customerId];
        if (existing == null || batch.createdAt.isAfter(existing.createdAt)) {
          customerMdacBatch[customerId] = batch;
        }
      }
    }

    // 2. Map customerId -> latest MDAC registration task (fallback for mock or freshly created local tasks)
    final customerMdacTask = <String, AutomationTask>{};
    for (final task in widget.repository.tasks) {
      if (task.type == TaskType.mdacRegistration) {
        for (final cid in task.customerIds) {
          final existing = customerMdacTask[cid];
          if (existing == null || task.createdAt.isAfter(existing.createdAt)) {
            customerMdacTask[cid] = task;
          }
        }
      }
    }

    final unregistered = <Customer>[];
    final rolledBack = <Customer>[];
    final batchBuckets = <String, _BatchBucket>{};

    for (final customer in customerList) {
      final batch = customerMdacBatch[customer.id];
      final task = customerMdacTask[customer.id];
      final hasBatch = batch != null || task != null;
      final isPending = customer.businessStatus == 'PENDING';
      final isActionRequired = customer.businessStatus == 'ACTION_REQUIRED';

      if (isActionRequired || (hasBatch && isPending)) {
        rolledBack.add(customer);
      } else if (isPending && !hasBatch) {
        unregistered.add(customer);
      } else {
        final batchKey = batch != null
            ? 'batch_${batch.batchId}'
            : (task != null
                ? 'batch_${task.id}'
                : 'date_${_dateOnly(customer.createdAt).toIso8601String()}');
        final batchTime = batch?.createdAt ?? task?.createdAt ?? customer.createdAt;
        final bucket = batchBuckets[batchKey];
        if (bucket == null) {
          batchBuckets[batchKey] = _BatchBucket(
            task: task,
            membership: batch,
            batchTime: batchTime,
            customers: [customer],
          );
        } else {
          bucket.customers.add(customer);
        }
      }
    }

    final groups = <_CustomerBatchGroup>[];

    if (unregistered.isNotEmpty) {
      groups.add(
        _CustomerBatchGroup(
          id: 'unregistered',
          title: '未注册客户',
          subtitle: '尚未提交 MDAC 注册 · 共 ${unregistered.length} 位',
          icon: Icons.hourglass_top_rounded,
          iconColor: const Color(0xFF64748B),
          badgeColor: const Color(0xFFF1F5F9),
          customers: unregistered,
        ),
      );
    }

    if (rolledBack.isNotEmpty) {
      groups.add(
        _CustomerBatchGroup(
          id: 'rolled_back',
          title: '已回退客户',
          subtitle: '已回退状态，待重新提交或处理 · 共 ${rolledBack.length} 位',
          icon: Icons.replay_rounded,
          iconColor: const Color(0xFFD97706),
          badgeColor: const Color(0xFFFEF3C7),
          customers: rolledBack,
        ),
      );
    }

    final sortedBatches = batchBuckets.entries.toList()
      ..sort((a, b) => b.value.batchTime.compareTo(a.value.batchTime));

    for (final entry in sortedBatches) {
      final bucket = entry.value;
      final customName = _customGroupNames[entry.key] ??
          ((bucket.membership?.name.trim().isNotEmpty ?? false)
              ? bucket.membership!.name.trim()
              : ((bucket.task?.note.trim().isNotEmpty ?? false)
                  ? bucket.task!.note.trim()
                  : '1'));
      final baseTitle = _formatBatchTitle(bucket.batchTime);
      final title = '【$customName】 $baseTitle';
      final batchId = bucket.membership?.batchId ?? bucket.task?.id;
      final batchIdShort = batchId != null && batchId.length > 8
          ? batchId.substring(0, 8)
          : batchId;
      final subtitle = batchIdShort != null
          ? '批次: $batchIdShort · 提交时间: ${formatDateTime(bucket.batchTime.toLocal())}'
          : '提交时间: ${formatDateTime(bucket.batchTime.toLocal())}';

      groups.add(
        _CustomerBatchGroup(
          id: entry.key,
          title: title,
          subtitle: subtitle,
          icon: Icons.verified_rounded,
          iconColor: AppTheme.teal,
          badgeColor: AppTheme.mint,
          customers: bucket.customers,
          batchTime: bucket.batchTime,
          customName: customName,
        ),
      );
    }

    return groups;
  }

  void _toggleGroupSelection(_CustomerBatchGroup group) {
    setState(() {
      final groupIds = group.customers.map((c) => c.id).toSet();
      final allSelected = group.customers.every((c) => selected.contains(c.id));
      if (allSelected) {
        selected.removeAll(groupIds);
      } else {
        selected.addAll(groupIds);
      }
    });
  }

  bool _allExpanded(List<_CustomerBatchGroup> groups) {
    if (groups.isEmpty) return false;
    return groups.every((g) => _expandedGroupIds.contains(g.id));
  }

  Widget _buildGroupCard(
    _CustomerBatchGroup group,
    bool compact,
    bool isSearching,
  ) {
    final isExpanded = isSearching || _expandedGroupIds.contains(group.id);
    final allSelected = group.customers.isNotEmpty &&
        group.customers.every((c) => selected.contains(c.id));
    final someSelected = group.customers.isNotEmpty &&
        group.customers.any((c) => selected.contains(c.id)) &&
        !allSelected;
    final selectedInGroup =
        group.customers.where((c) => selected.contains(c.id)).length;

    final isBatch = group.id.startsWith('batch_');
    final displayName = isBatch
        ? (group.customName?.trim().isNotEmpty == true
            ? group.customName!.trim()
            : (_customGroupNames[group.id]?.trim().isNotEmpty == true
                ? _customGroupNames[group.id]!.trim()
                : '1'))
        : group.title;
    final dateSubtitle = isBatch && group.batchTime != null
        ? '创建日期: ${formatDateTime(group.batchTime!.toLocal())}'
        : group.subtitle;

    final allArchived = group.customers.isNotEmpty &&
        group.customers.every((c) => c.businessStatus == 'ARCHIVED');

    Widget buildBatchActionChip({
      required VoidCallback onTap,
      required IconData icon,
      required String label,
      required Color color,
      required Color bgColor,
      required Color borderColor,
    }) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 8,
            vertical: compact ? 5 : 2.5,
          ),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: borderColor, width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: compact ? 14 : 13, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: compact ? 12 : 11,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final mergeChip = buildBatchActionChip(
      onTap: () => _showMergeBatchDialog(group),
      icon: Icons.merge_type_rounded,
      label: '合并',
      color: AppTheme.teal,
      bgColor: AppTheme.teal.withValues(alpha: 0.08),
      borderColor: AppTheme.teal.withValues(alpha: 0.25),
    );
    final splitChip = buildBatchActionChip(
      onTap: () => _showSplitBatchDialog(group),
      icon: Icons.call_split_rounded,
      label: '拆分',
      color: const Color(0xFF0D9488),
      bgColor: const Color(0xFF0D9488).withValues(alpha: 0.08),
      borderColor: const Color(0xFF0D9488).withValues(alpha: 0.25),
    );
    final archiveChip = buildBatchActionChip(
      onTap: () => _toggleGroupArchive(group),
      icon: allArchived ? Icons.unarchive_outlined : Icons.inventory_2_outlined,
      label: allArchived ? '移出归档' : '一键归档',
      color: const Color(0xFF475569),
      bgColor: const Color(0xFF64748B).withValues(alpha: 0.10),
      borderColor: const Color(0xFF64748B).withValues(alpha: 0.30),
    );

    return Container(
      key: ValueKey(group.id),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isExpanded ? AppTheme.teal.withValues(alpha: 0.35) : AppTheme.line,
          width: isExpanded ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: isExpanded ? const Color(0xFFF9FBFA) : Colors.white,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 12 : 16,
                vertical: 10,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 28,
                        child: Checkbox(
                          value: allSelected,
                          tristate: someSelected,
                          onChanged: (_) => _toggleGroupSelection(group),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              if (_expandedGroupIds.contains(group.id)) {
                                _expandedGroupIds.remove(group.id);
                              } else {
                                _expandedGroupIds.add(group.id);
                              }
                            });
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(7),
                                  decoration: BoxDecoration(
                                    color: group.badgeColor,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(group.icon, size: 20, color: group.iconColor),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              displayName,
                                              style: TextStyle(
                                                fontSize: compact ? 14 : 15,
                                                fontWeight: FontWeight.w800,
                                                color: AppTheme.ink,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          if (isBatch) ...[
                                            const SizedBox(width: 4),
                                            GestureDetector(
                                              onTap: () => _renameGroupDialog(group),
                                              child: const Padding(
                                                padding: EdgeInsets.all(2),
                                                child: Icon(
                                                  Icons.edit_outlined,
                                                  size: 14,
                                                  color: AppTheme.teal,
                                                ),
                                              ),
                                            ),
                                          ],
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: selectedInGroup > 0
                                                  ? AppTheme.teal.withValues(alpha: 0.12)
                                                  : const Color(0xFFF1F5F9),
                                              borderRadius: BorderRadius.circular(6),
                                              border: Border.all(
                                                color: selectedInGroup > 0
                                                    ? AppTheme.teal.withValues(alpha: 0.4)
                                                    : const Color(0xFFCBD5E1),
                                                width: 0.8,
                                              ),
                                            ),
                                            child: Text(
                                              selectedInGroup > 0
                                                  ? '$selectedInGroup / ${group.customers.length} 已选'
                                                  : '${group.customers.length} 人',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: selectedInGroup > 0
                                                    ? AppTheme.teal
                                                    : AppTheme.ink,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        dateSubtitle,
                                        style: TextStyle(
                                          fontSize: compact ? 11.5 : 12,
                                          color: AppTheme.muted,
                                        ),
                                        maxLines: compact ? 2 : 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (isBatch && !compact) ...[
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            mergeChip,
                            const SizedBox(width: 6),
                            splitChip,
                            const SizedBox(width: 6),
                            archiveChip,
                          ],
                        ),
                      ],
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            if (_expandedGroupIds.contains(group.id)) {
                              _expandedGroupIds.remove(group.id);
                            } else {
                              _expandedGroupIds.add(group.id);
                            }
                          });
                        },
                        child: AnimatedRotation(
                          turns: isExpanded ? 0.5 : 0.0,
                          duration: const Duration(milliseconds: 200),
                          child: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: AppTheme.muted,
                            size: 22,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (isBatch && compact) ...[
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.only(left: 34),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          mergeChip,
                          splitChip,
                          archiveChip,
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (isExpanded) ...[
            const Divider(height: 1, color: AppTheme.line),
            if (!compact)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                decoration: const BoxDecoration(
                  color: Color(0xFFF9FBFA),
                  border: Border(bottom: BorderSide(color: AppTheme.line)),
                ),
                child: const Row(
                  children: [
                    SizedBox(width: 30),
                    SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: Text(
                        '客户姓名',
                        style: TextStyle(
                          color: AppTheme.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        '护照号码',
                        style: TextStyle(
                          color: AppTheme.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        '业务状态',
                        style: TextStyle(
                          color: AppTheme.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 100,
                      child: Text(
                        '录入日期',
                        style: TextStyle(
                          color: AppTheme.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    SizedBox(width: 28),
                  ],
                ),
              ),
            ...group.customers.map(
              (customer) => CustomerRow(
                customer: customer,
                checked: selected.contains(customer.id),
                onCheck: (value) => setState(
                  () => value == true
                      ? selected.add(customer.id)
                      : selected.remove(customer.id),
                ),
                onOpen: () => showCustomerDetail(
                  context,
                  customer,
                  repository: widget.repository,
                  onEdit: () => editCustomer(customer),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _renameGroupDialog(_CustomerBatchGroup group) async {
    final currentName = group.customName ?? _customGroupNames[group.id] ?? '1';
    final controller = TextEditingController(text: currentName);

    final newName = await showDialog<String>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.edit_outlined, color: AppTheme.teal),
            SizedBox(width: 8),
            Text('重命名分类卡片'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '请输入该批次卡片的自定义名称（默认为“1”）：',
              style: TextStyle(fontSize: 13, color: AppTheme.muted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(
                hintText: '例如：1、VIP旅行团、9月18批次等',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () => controller.clear(),
                ),
              ),
              onSubmitted: (val) => Navigator.pop(dlgCtx, val.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dlgCtx, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (newName != null && mounted) {
      final finalName = newName.isEmpty ? '1' : newName;
      setState(() {
        _customGroupNames[group.id] = finalName;
      });
      if (group.id.startsWith('batch_')) {
        final batchId = group.id.replaceFirst('batch_', '');
        await widget.repository.updateBatchNote(
          batchId: batchId,
          note: finalName,
        );
      }
      showToast(context, '已将卡片命名为“$finalName”');
    }
  }

  Future<void> _showMergeBatchDialog(_CustomerBatchGroup sourceGroup) async {
    final allGroups = _buildCustomerGroups(widget.repository.activeCustomers);
    final targetCandidates = allGroups
        .where((g) => g.id.startsWith('batch_') && g.id != sourceGroup.id)
        .toList();

    if (targetCandidates.isEmpty) {
      showToast(context, '当前没有其他可合并的 MDAC 批次。', error: true);
      return;
    }

    String selectedTargetGroupId = targetCandidates.first.id;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) => AlertDialog(
          title: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.merge_type_rounded, color: AppTheme.teal),
              SizedBox(width: 8),
              Text('合并客户批次'),
            ],
          ),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '来源批次：',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.muted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.verified_rounded,
                          size: 18,
                          color: AppTheme.teal,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${sourceGroup.title} (${sourceGroup.customers.length} 位客户)',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppTheme.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '合并并入的目标批次：',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.muted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: selectedTargetGroupId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    items: targetCandidates.map((g) {
                      return DropdownMenuItem<String>(
                        value: g.id,
                        child: Text(
                          '${g.title} (${g.customers.length} 位客户)',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDlgState(() => selectedTargetGroupId = val);
                      }
                    },
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: Color(0xFF2563EB),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '确认后，【${sourceGroup.title}】的 ${sourceGroup.customers.length} 位客户将全部合并到目标批次中，原来源批次卡片将被移除，统一在目标批次卡片中展开管理。',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF1D4ED8),
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dlgCtx, false),
              child: const Text('取消'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(dlgCtx, true),
              icon: const Icon(Icons.merge_type_rounded, size: 16),
              label: const Text('确认合并'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    final sourceBatchId = sourceGroup.id.replaceFirst('batch_', '');
    final targetBatchId = selectedTargetGroupId.replaceFirst('batch_', '');

    final error = await widget.repository.mergeAutomationBatches(
      sourceBatchId: sourceBatchId,
      targetBatchId: targetBatchId,
      actor: widget.actor,
    );

    if (!mounted) return;
    if (error != null) {
      showToast(context, error, error: true);
    } else {
      setState(() {
        _expandedGroupIds.remove(sourceGroup.id);
        _expandedGroupIds.add(selectedTargetGroupId);
      });
      showToast(context, '已成功合并批次！');
    }
  }

  Future<void> mergeSelectedBatches() async {
    if (selected.isEmpty) {
      showToast(context, '请先选择要合并的客户。');
      return;
    }

    final allGroups = _buildCustomerGroups(widget.repository.activeCustomers);
    final targetCandidates =
        allGroups.where((g) => g.id.startsWith('batch_')).toList();

    if (targetCandidates.isEmpty) {
      showToast(context, '当前没有已存在的 MDAC 注册批次供合并。', error: true);
      return;
    }

    String selectedTargetGroupId = targetCandidates.first.id;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.merge_type_rounded, color: AppTheme.teal),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('合并已选客户至批次', overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '已选择 ${selected.length} 位客户，请选择要合并并入的目标 MDAC 批次：',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: selectedTargetGroupId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    items: targetCandidates.map((g) {
                      return DropdownMenuItem<String>(
                        value: g.id,
                        child: Text(
                          '${g.title} (${g.customers.length} 位客户)',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDlgState(() => selectedTargetGroupId = val);
                      }
                    },
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: Color(0xFF2563EB),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '确认后，所选 ${selected.length} 位客户将统一归入目标批次中，并在同个批次卡片中管理。',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF1D4ED8),
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dlgCtx, false),
              child: const Text('取消'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(dlgCtx, true),
              icon: const Icon(Icons.merge_type_rounded, size: 16),
              label: const Text('确认合并'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    final targetBatchId = selectedTargetGroupId.replaceFirst('batch_', '');
    final customerIds = selected.toList();

    final error = await widget.repository.mergeCustomersIntoBatch(
      customerIds: customerIds,
      targetBatchId: targetBatchId,
      actor: widget.actor,
    );

    if (!mounted) return;
    if (error != null) {
      showToast(context, error, error: true);
    } else {
      setState(() {
        selected.clear();
        _expandedGroupIds.add(selectedTargetGroupId);
      });
      showToast(context, '已成功将 ${customerIds.length} 位客户合并至目标批次！');
    }
  }

  Future<void> _showSplitBatchDialog(_CustomerBatchGroup sourceGroup) async {
    if (sourceGroup.customers.isEmpty) {
      showToast(context, '该批次卡片内暂无客户可拆分。', error: true);
      return;
    }

    final groupCustomerIds = sourceGroup.customers.map((c) => c.id).toSet();
    final initialSelected = selected.intersection(groupCustomerIds);
    final selectedIds = Set<String>.from(initialSelected);

    final nameController = TextEditingController(text: '1');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) => AlertDialog(
          title: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.call_split_rounded, color: AppTheme.teal),
              SizedBox(width: 8),
              Text('拆分客户批次'),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '来源批次：',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.muted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.verified_rounded,
                          size: 18,
                          color: AppTheme.teal,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${sourceGroup.title} (${sourceGroup.customers.length} 位客户)',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppTheme.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '选择要拆出的客户 (${selectedIds.length} / ${sourceGroup.customers.length})：',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.muted,
                        ),
                      ),
                      Wrap(
                        spacing: 2,
                        children: [
                          if (sourceGroup.customers.any((c) => c.businessStatus != 'MDAC_REGISTERED'))
                            TextButton(
                              onPressed: () {
                                setDlgState(() {
                                  selectedIds.clear();
                                  selectedIds.addAll(
                                    sourceGroup.customers
                                        .where((c) => c.businessStatus != 'MDAC_REGISTERED')
                                        .map((c) => c.id),
                                  );
                                });
                              },
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                              ),
                              child: const Text('仅未完成', style: TextStyle(fontSize: 12)),
                            ),
                          TextButton(
                            onPressed: () {
                              setDlgState(() {
                                selectedIds.addAll(sourceGroup.customers.map((c) => c.id));
                              });
                            },
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            ),
                            child: const Text('全选', style: TextStyle(fontSize: 12)),
                          ),
                          TextButton(
                            onPressed: () {
                              setDlgState(() {
                                selectedIds.clear();
                              });
                            },
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            ),
                            child: const Text('清空', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 220),
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      borderRadius: BorderRadius.circular(8),
                      color: Colors.white,
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: sourceGroup.customers.length,
                      separatorBuilder: (_, __) => const Divider(height: 1, color: AppTheme.line),
                      itemBuilder: (context, index) {
                        final customer = sourceGroup.customers[index];
                        final isChecked = selectedIds.contains(customer.id);
                        return CheckboxListTile(
                          value: isChecked,
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                          title: Text(
                            customer.fullName,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            '护照: ${customer.passportNumber} · 状态: ${customer.businessStatus}',
                            style: const TextStyle(fontSize: 11, color: AppTheme.muted),
                          ),
                          onChanged: (val) {
                            setDlgState(() {
                              if (val == true) {
                                selectedIds.add(customer.id);
                              } else {
                                selectedIds.remove(customer.id);
                              }
                            });
                          },
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '新批次卡片名称（自定义命名）：',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.muted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameController,
                    decoration: InputDecoration(
                      hintText: '默认为“1”，可自由输入新卡片名称',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () => nameController.clear(),
                      ),
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: Color(0xFF16A34A),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            selectedIds.length == sourceGroup.customers.length
                                ? '确认后，原批次的全部 ${selectedIds.length} 位客户将转移至新卡片【${nameController.text.trim().isEmpty ? '1' : nameController.text.trim()}】中。'
                                : '确认后，选中的 ${selectedIds.length} 位客户将拆分并生成新卡片【${nameController.text.trim().isEmpty ? '1' : nameController.text.trim()}】，原卡片保留剩余 ${sourceGroup.customers.length - selectedIds.length} 位客户。',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF15803D),
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dlgCtx, false),
              child: const Text('取消'),
            ),
            FilledButton.icon(
              onPressed: selectedIds.isEmpty
                  ? null
                  : () => Navigator.pop(dlgCtx, true),
              icon: const Icon(Icons.call_split_rounded, size: 16),
              label: const Text('确认拆分'),
            ),
          ],
        ),
      ),
    );

    final finalNewName = nameController.text.trim().isEmpty ? '1' : nameController.text.trim();
    nameController.dispose();

    if (confirmed != true || !mounted) return;

    final sourceBatchId = sourceGroup.id.replaceFirst('batch_', '');
    final customerIds = selectedIds.toList();

    final result = await widget.repository.splitCustomersFromBatch(
      sourceBatchId: sourceBatchId,
      customerIds: customerIds,
      newBatchName: finalNewName,
      actor: widget.actor,
    );

    if (!mounted) return;
    if (result.error != null) {
      showToast(context, result.error!, error: true);
    } else {
      setState(() {
        if (result.newBatchId != null) {
          final newGroupId = 'batch_${result.newBatchId}';
          _customGroupNames[newGroupId] = finalNewName;
          _expandedGroupIds.add(newGroupId);
        }
        selected.removeAll(customerIds);
      });
      showToast(context, '已成功拆分 ${customerIds.length} 位客户至新卡片“$finalNewName”！');
    }
  }

  Future<void> splitSelectedBatches() async {
    if (selected.isEmpty) {
      showToast(context, '请先选择要拆分的客户。');
      return;
    }

    final allGroups = _buildCustomerGroups(widget.repository.activeCustomers);
    final batchGroups = allGroups.where((g) => g.id.startsWith('batch_')).toList();

    final involvedGroups = batchGroups.where((g) {
      return g.customers.any((c) => selected.contains(c.id));
    }).toList();

    if (involvedGroups.isEmpty) {
      showToast(context, '所选客户不属于任何已提交的 MDAC 批次卡片。', error: true);
      return;
    }

    if (involvedGroups.length == 1) {
      await _showSplitBatchDialog(involvedGroups.first);
      return;
    }

    _CustomerBatchGroup chosenGroup = involvedGroups.first;
    final chosen = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.call_split_rounded, color: AppTheme.teal),
              SizedBox(width: 8),
              Text('选择要拆分的批次卡片'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '当前勾选的客户分布在多个不同的批次卡片中，请选择要操作的来源批次：',
                style: TextStyle(fontSize: 13, color: AppTheme.muted),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<_CustomerBatchGroup>(
                value: chosenGroup,
                isExpanded: true,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                items: involvedGroups.map((g) {
                  final selCountInGroup = g.customers.where((c) => selected.contains(c.id)).length;
                  return DropdownMenuItem<_CustomerBatchGroup>(
                    value: g,
                    child: Text('${g.title} (已选 $selCountInGroup / ${g.customers.length} 位)'),
                  );
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    setDlgState(() => chosenGroup = val);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dlgCtx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dlgCtx, true),
              child: const Text('下一步'),
            ),
          ],
        ),
      ),
    );

    if (chosen == true && mounted) {
      await _showSplitBatchDialog(chosenGroup);
    }
  }

  Future<void> createManualCustomer() async {
    if (widget.repository.remoteMode) {
      showToast(
        context,
        '生产联机模式已启用“无订单不创建客户”规范，请通过“导入护照”上传并确认生成订单。',
        error: true,
      );
      return;
    }
    final values = await showCustomerForm(context);
    if (values == null || !mounted) return;
    final error = await widget.repository.createCustomerWithSync(
      values,
      widget.actor,
    );
    if (!mounted) return;
    if (error != null) {
      showToast(context, error, error: true);
    } else {
      showToast(context, '客户档案已创建。');
    }
  }

  Future<void> editCustomer(Customer customer) async {
    final values = await showCustomerForm(context, customer: customer);
    if (values == null || !mounted) return;
    final error = await widget.repository.updateCustomerWithSync(
      customer,
      values,
      widget.actor,
    );
    if (!mounted) return;
    if (error != null) {
      showToast(context, error, error: true);
    } else {
      setState(() {});
      showToast(context, '客户档案已更新并同步到 Supabase。');
    }
  }

  Future<void> importDocument() async {
    if (widget.repository.remoteMode) {
      bool fromPhotoLibrary = false;
      if (Platform.isIOS) {
        final choice = await showModalBottomSheet<String>(
          context: context,
          showDragHandle: true,
          builder: (sheetCtx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.photo_library_outlined,
                    color: AppTheme.teal,
                  ),
                  title: const Text('从相册选择护照照片'),
                  subtitle: const Text('支持多选 iPhone 相册图片'),
                  onTap: () => Navigator.pop(sheetCtx, 'photo'),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.folder_open_outlined,
                    color: AppTheme.teal,
                  ),
                  title: const Text('从「文件」选择（图片 / PDF）'),
                  subtitle: const Text('支持 JPG、PNG、PDF 护照文件'),
                  onTap: () => Navigator.pop(sheetCtx, 'file'),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
        if (!mounted || choice == null) return;
        fromPhotoLibrary = choice == 'photo';
      }

      final beforeDraftIds =
          widget.repository.ocrDrafts.map((d) => d.id).toSet();
      final result = await widget.repository.pickAndUploadDocument(
        widget.actor,
        fromPhotoLibrary: fromPhotoLibrary,
      );
      if (!mounted || result == null) return;

      if (result.successCount == 0) {
        showToast(
          context,
          result.errors.length == 1
              ? result.errors.first
              : '全部 ${result.errors.length} 个文件上传失败：\n${result.errors.first}',
          error: true,
        );
        return;
      }

      if (result.hasPartialSuccess) {
        showToast(
          context,
          '成功上传 ${result.successCount} 个文件，${result.errors.length} 个失败。\n${result.errors.first}',
          error: true,
        );
      }

      // 显示正在识别的进度提示框
      bool dialogClosed = false;
      showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => AlertDialog(
          content: Row(
            children: [
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  color: AppTheme.teal,
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text(
                      'AI 正在识别护照信息',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      '文件已成功上传，正在自动提取姓名、护照号与机读码，请稍候...',
                      style: TextStyle(color: AppTheme.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ).then((_) {
        dialogClosed = true;
      });

      // 轮询检查识别结果，通常 Azure AI 需 2~4 秒，最多等待 18 次（约 25 秒）
      List<OcrDraft> newDrafts = [];
      for (int i = 0; i < 18; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 1400));
        if (!mounted || dialogClosed) break;
        await widget.repository.syncOcrResultsFromSupabase();
        newDrafts = widget.repository.ocrDrafts
            .where((d) => !beforeDraftIds.contains(d.id))
            .toList();
        if (newDrafts.isNotEmpty) {
          break;
        }
      }

      // 关闭等待识别进度框
      if (mounted && !dialogClosed && Navigator.canPop(context)) {
        Navigator.pop(context);
      }

      if (!mounted) return;

      if (newDrafts.isNotEmpty) {
        // 自动弹出新识别草稿的人工审核确认弹窗
        for (final draft in newDrafts) {
          if (!mounted) break;
          await showOcrDraftReviewDialog(
            context,
            widget.repository,
            widget.actor,
            draft,
          );
        }
      } else {
        showToast(
          context,
          '护照文件已上传，识别仍在后台处理中；完成后将自动显示在页面顶部的待审核卡片中。',
        );
      }
      return;
    }


    final choice = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('导入护照资料', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              const Text(
                '当前为演示模式，将生成可编辑的 OCR 识别草稿。',
                style: TextStyle(color: AppTheme.muted),
              ),
              const SizedBox(height: 18),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: AppTheme.mint,
                  child: Icon(Icons.image_outlined, color: AppTheme.teal),
                ),
                title: const Text('选择单张图片'),
                subtitle: const Text('JPG / PNG · 单个识别结果'),
                onTap: () => Navigator.pop(context, false),
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFFFEBD8),
                  child: Icon(
                    Icons.picture_as_pdf_outlined,
                    color: AppTheme.orange,
                  ),
                ),
                title: const Text('选择多护照 PDF'),
                subtitle: const Text('按页面产生多个识别结果并保留来源索引'),
                onTap: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    widget.repository.importDemoDocument(isPdf: choice);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('已进入 OCR 审核队列'),
        content: const Text('识别草稿已生成。请在“待审核 OCR”区域打开并确认字段后，才会创建正式客户档案。'),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('查看草稿'),
          ),
        ],
      ),
    );
  }

  Future<void> startMdac() async {
    if (selected.isEmpty) {
      showToast(context, '请先选择客户。');
      return;
    }
    DateTime? entry;
    DateTime? exit;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('MDAC 批量注册'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '已选择 ${selected.length} 位客户',
                  style: const TextStyle(color: AppTheme.muted),
                ),
                const SizedBox(height: 18),
                DateField(
                  label: '入境日期',
                  value: entry,
                  onTap: () async {
                    final date = await pickDate(context, entry);
                    if (date != null) setDialogState(() => entry = date);
                  },
                ),
                const SizedBox(height: 12),
                DateField(
                  label: '出境日期',
                  value: exit,
                  onTap: () async {
                    final date = await pickDate(context, exit ?? entry);
                    if (date != null) setDialogState(() => exit = date);
                  },
                ),
                const SizedBox(height: 14),
                const Text(
                  '任务建立后会保存日期快照；远程模式由本地 Worker 自动执行。',
                  style: TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: entry == null || exit == null
                  ? null
                  : () => Navigator.pop(context),
              child: const Text('确认并排队'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || entry == null || exit == null) return;
    final error = await widget.repository.createTaskAsync(
      type: TaskType.mdacRegistration,
      customerIds: selected.toList(),
      actor: widget.actor,
      entryDate: entry,
      exitDate: exit,
    );
    if (error != null) {
      showToast(context, error, error: true);
    } else {
      setState(() => selected.clear());
      showToast(context, 'MDAC 批次已排队，Worker 将在后台逐项执行。');
    }
  }

  Future<void> startSimpleTask(TaskType type) async {
    if (selected.isEmpty) {
      showToast(context, '请先选择客户。');
      return;
    }
    if (type == TaskType.registrationCheck || type == TaskType.visitPassCheck) {
      final customers = selected
          .map(widget.repository.findCustomer)
          .whereType<Customer>()
          .toList(growable: false);
      for (final customer in customers) {
        if ((customer.pin ?? '').trim().isEmpty) {
          showToast(context, '${customer.fullName} 尚未获取 PIN，无法查询。', error: true);
          return;
        }
      }
      final visitPass = type == TaskType.visitPassCheck;
      final settings = widget.repository.mdacSettings;
      if (visitPass &&
          (settings == null ||
              settings.mdacEmail.trim().isEmpty ||
              settings.regionCode.trim().isEmpty ||
              settings.mdacPhone.trim().isEmpty)) {
        showToast(context, '请先在 MDAC 默认业务配置填写邮箱、国家/地区代码和手机号。', error: true);
        return;
      }
      DateTime? scheduledFor;
      if (visitPass) {
        final choice = await showVisitPassLaunchDialog(
          context,
          count: customers.length,
        );
        if (choice == null || !choice.confirmed || !mounted) return;
        scheduledFor = choice.scheduledFor;
      } else {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Row(
              children: [
                const Icon(
                  Icons.manage_search_rounded,
                  color: AppTheme.teal,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '启动 ${taskTypeLabel(type)}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            content: Text(
              '将为已选 ${customers.length} 位客户排队自动查询任务：\n\n'
              '• 自动填入护照号码与 6 位 PIN 码\n'
              '• 自动完成官方滑块拼图验证\n'
              '• 自动核对并下载官方电子凭证 PDF\n\n'
              '确认立即排队并交由 Worker 自动执行吗？',
              style: const TextStyle(height: 1.5),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('取消'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.pop(dialogContext, true),
                icon: const Icon(Icons.rocket_launch_rounded, size: 16),
                label: const Text('确认并排队'),
              ),
            ],
          ),
        );
        if (proceed != true || !mounted) return;
      }

      final error = await widget.repository.createTaskAsync(
        type: type,
        customerIds: selected.toList(),
        actor: widget.actor,
        scheduledFor: scheduledFor,
      );
      if (!mounted) return;
      if (error != null) {
        showToast(context, error, error: true);
      } else {
        final count = selected.length;
        setState(() => selected.clear());
        showToast(
          context,
          scheduledFor != null
              ? '已预约 ${formatScheduleDateTime(scheduledFor)} 自动执行 Check Visit Pass（共 $count 人），可在「任务」页管理。'
              : '${taskTypeLabel(type)} 批次已排队，后台 Worker 将自动执行。',
        );
      }
      return;
    }

    final error = await widget.repository.createTaskAsync(
      type: type,
      customerIds: selected.toList(),
      actor: widget.actor,
    );
    if (!mounted) return;
    if (error != null) {
      showToast(context, error, error: true);
    } else {
      setState(() => selected.clear());
      showToast(context, '${taskTypeLabel(type)} 批次已排队，后台 Worker 将自动执行。');
    }
  }

  Future<void> updateSelectedCreatedAt() async {
    if (widget.role != UserRole.owner) {
      showToast(context, '只有 OWNER 可以批量修改系统创建时间。', error: true);
      return;
    }
    if (selected.isEmpty) {
      showToast(context, '请先选择客户。');
      return;
    }

    final today = _dateOnly(DateTime.now());
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: today,
      initialDate: today,
      helpText: '选择新的创建日期',
      cancelText: '取消',
      confirmText: '下一步',
    );
    if (!mounted || date == null) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(DateTime.now()),
      helpText: '选择新的创建时间',
      cancelText: '取消',
      confirmText: '下一步',
    );
    if (!mounted || time == null) return;

    final createdAt = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (!isValidCustomerCreatedAt(createdAt)) {
      showToast(context, '创建时间必须在 01/01/2000 至当前时间之后一天以内。', error: true);
      return;
    }

    final count = selected.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认批量修改系统创建时间？'),
        content: Text(
          '将直接修改 $count 位客户的 customers.created_at：\n\n'
          '${formatDateTime(createdAt)}\n\n'
          '原始创建时间会写入审计记录。此操作会影响录入日期筛选和列表排序。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认修改'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final error = await widget.repository.updateCustomersCreatedAtWithSync(
      selected.toList(),
      createdAt,
      widget.actor,
    );
    if (!mounted) return;
    if (error != null) {
      showToast(context, error, error: true);
      return;
    }
    setState(() => selected.clear());
    showToast(context, '$count 位客户的系统创建时间已更新并写入审计记录。');
  }

  Future<void> updateSelectedBusinessStatus() async {
    if (selected.isEmpty) {
      showToast(context, '请先选择客户。');
      return;
    }

    String chosenStatus = 'PENDING';
    final count = selected.length;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('批量修改 $count 位客户的业务状态'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '选择新的目标业务状态：',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  ...customerBusinessStatusOptions.map(
                    (status) => RadioListTile<String>(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        businessStatusLabel(status),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        status,
                        style: const TextStyle(fontSize: 11, color: AppTheme.muted),
                      ),
                      value: status,
                      groupValue: chosenStatus,
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() => chosenStatus = val);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认修改'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    final error = await widget.repository.updateCustomersBusinessStatusWithSync(
      selected.toList(),
      chosenStatus,
      widget.actor,
    );
    if (!mounted) return;
    if (error != null) {
      showToast(context, error, error: true);
      return;
    }
    setState(() => selected.clear());
    showToast(
      context,
      chosenStatus == 'ARCHIVED'
          ? '已将 $count 位客户归档，可在顶部「已归档」栏查看'
          : '已将 $count 位客户的状态批量更新为“${businessStatusLabel(chosenStatus)}”',
    );
  }

  Future<void> _toggleGroupArchive(_CustomerBatchGroup group) async {
    final ids = group.customers.map((c) => c.id).toList();
    if (ids.isEmpty) return;
    final allArchived =
        group.customers.every((c) => c.businessStatus == 'ARCHIVED');
    final targetStatus = allArchived ? 'VISIT_PASS_CHECKED' : 'ARCHIVED';
    final error = await widget.repository.updateCustomersBusinessStatusWithSync(
      ids,
      targetStatus,
      widget.actor,
    );
    if (!mounted) return;
    if (error != null) {
      showToast(context, error, error: true);
      return;
    }
    setState(() => selected.removeAll(ids));
    showToast(
      context,
      allArchived
          ? '已将该批次 ${ids.length} 位客户移出归档'
          : '已将该批次 ${ids.length} 位客户收入「已归档」栏',
    );
  }

  Future<void> toggleArchiveSelected() async {
    if (selected.isEmpty) {
      showToast(context, '请先选择客户。');
      return;
    }
    final ids = selected.toList();
    final selectedCustomers = widget.repository.activeCustomers
        .where((c) => selected.contains(c.id))
        .toList();
    final allArchived = selectedCustomers.isNotEmpty &&
        selectedCustomers.every((c) => c.businessStatus == 'ARCHIVED');
    final targetStatus = allArchived ? 'VISIT_PASS_CHECKED' : 'ARCHIVED';
    final error = await widget.repository.updateCustomersBusinessStatusWithSync(
      ids,
      targetStatus,
      widget.actor,
    );
    if (!mounted) return;
    if (error != null) {
      showToast(context, error, error: true);
      return;
    }
    setState(() => selected.clear());
    showToast(
      context,
      allArchived
          ? '已将 ${ids.length} 位客户移出归档'
          : '已将 ${ids.length} 位客户收入「已归档」栏',
    );
  }

  Future<void> deleteSelected() async {
    if (widget.role != UserRole.owner) {
      showToast(context, '只有 OWNER 可以永久删除客户。', error: true);
      return;
    }
    if (selected.isEmpty) {
      showToast(context, '请先选择客户。');
      return;
    }
    final selectedIds = selected.toList(growable: false);
    List<CustomerHardDeletePreview> previews;
    try {
      previews = await widget.repository.previewHardDeleteWithSync(selectedIds);
    } catch (exception) {
      if (mounted) showToast(context, '无法取得永久删除资格：$exception', error: true);
      return;
    }
    if (!mounted) return;

    final eligible = previews
        .where((item) => item.exists && item.canDelete)
        .toList(growable: false);
    final blocked = previews
        .where((item) => !item.exists || !item.canDelete)
        .toList(growable: false);
    final storageCount = eligible.fold<int>(
      0,
      (sum, item) => sum + item.storageObjectCount,
    );
    final customerNames = <String, String>{
      for (final item in previews)
        item.customerId:
            widget.repository.findCustomer(item.customerId)?.fullName ??
            item.customerId,
    };
    String reasonLabel(String reason) {
      final status = reason.contains(':')
          ? reason.substring(reason.indexOf(':') + 1)
          : reason;
      switch (status) {
        case 'QUEUED':
          return '任务排队中';
        case 'CLAIMED':
          return '任务已领取';
        case 'RUNNING':
          return '任务执行中';
        case 'NEEDS_REVIEW':
          return '等待人工审核';
        case 'REVIEW_REQUIRED':
          return 'OCR 等待审核';
        case 'READY_TO_CREATE':
          return 'OCR 等待建档';
        case 'NOT_FOUND':
          return '客户不存在';
        default:
          return status;
      }
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认永久删除客户？'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '已选择 ${previews.length} 位客户，可删除 ${eligible.length} 位。',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                if (blocked.isNotEmpty) ...[
                  const Text(
                    '以下客户有进行中任务，本次整批操作将被阻止：',
                    style: TextStyle(color: Colors.deepOrange),
                  ),
                  const SizedBox(height: 6),
                  ...blocked.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '• ${customerNames[item.customerId] ?? item.customerId}：'
                        '${item.blockedReasons.map(reasonLabel).join('、')}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                const Text(
                  'Owner 确认后将永久清除：客户档案、护照图片/PDF、OCR 原文与 MRZ、任务快照、PIN 记录、流程结果和私有截图。',
                ),
                const SizedBox(height: 8),
                Text(
                  '预计清理私有 Storage 对象：$storageCount 个。\n'
                  '此操作不可恢复，系统不会自动删除其他客户。',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton.tonal(
            onPressed: blocked.isNotEmpty || eligible.isEmpty
                ? null
                : () => Navigator.pop(context, true),
            child: const Text('确认永久删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final outcome = await widget.repository.hardDeleteCustomersWithSync(
      selectedIds,
      widget.actor,
    );
    if (!mounted) return;
    if (!outcome.created) {
      final failure = outcome.blocked
          .map(
            (item) => item.reasons.isEmpty
                ? item.customerId
                : '${item.customerId}: ${item.reasons.join('、')}',
          )
          .join('；');
      showToast(
        context,
        '永久删除未完成${failure.isEmpty ? '' : '：$failure'}。可刷新资格后重试。',
        error: true,
      );
      return;
    }
    setState(() => selected.clear());
    showToast(
      context,
      '${outcome.customerCount} 位客户及 ${outcome.storageObjectCount} 个私有文件已永久删除。',
    );
  }

  String _formatMdacPhone(MdacSettings? settings) {
    if (settings == null) return '';
    final rawPhone = settings.mdacPhone.trim();
    final region = settings.regionCode.trim().replaceAll('+', '');
    if (rawPhone.isEmpty) return '';
    if (region.isEmpty) return rawPhone;
    if (rawPhone.startsWith('+')) return rawPhone;
    if (rawPhone.startsWith(region)) return '+$rawPhone';
    return '+$region $rawPhone';
  }

  String _escapeCsv(String value) {
    if (value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  Future<void> exportSelected() async {
    if (selected.isEmpty) {
      showToast(context, '请先在列表中勾选需要导出的客户。');
      return;
    }
    final selectedCustomers = widget.repository.activeCustomers
        .where((customer) => selected.contains(customer.id))
        .toList();
    final withPinCustomers = selectedCustomers
        .where((customer) => (customer.pin ?? '').trim().isNotEmpty)
        .toList();

    if (withPinCustomers.isEmpty) {
      showToast(
        context,
        '选中的 ${selectedCustomers.length} 位客户均未获取 PIN。此导出功能仅限于已获取 PIN 的客户。',
        error: true,
      );
      return;
    }

    final excludedCount = selectedCustomers.length - withPinCustomers.length;
    final settings = widget.repository.mdacSettings;
    final mdacEmail = (settings?.mdacEmail ?? '').trim();
    final formattedPhone = _formatMdacPhone(settings);

    // 1. 生成 TSV (用于剪贴板直接粘贴 Excel)
    final tsvBuffer = StringBuffer();
    tsvBuffer.writeln('名字\t护照号\tpin\t注册使用的gmail\t注册使用的手机号码');
    for (final c in withPinCustomers) {
      tsvBuffer.writeln(
        '${c.fullName}\t${c.passportNumber}\t${c.pin!.trim()}\t$mdacEmail\t$formattedPhone',
      );
    }
    final tsvContent = tsvBuffer.toString();

    // 2. 生成 CSV (UTF-8 with BOM)
    final csvBuffer = StringBuffer();
    csvBuffer.write('\uFEFF');
    csvBuffer.writeln('名字,护照号,pin,注册使用的gmail,注册使用的手机号码');
    for (final c in withPinCustomers) {
      csvBuffer.writeln(
        '${_escapeCsv(c.fullName)},'
        '${_escapeCsv(c.passportNumber)},'
        '${_escapeCsv(c.pin!.trim())},'
        '${_escapeCsv(mdacEmail)},'
        '${_escapeCsv(formattedPhone)}',
      );
    }
    final csvBytes = Uint8List.fromList(utf8.encode(csvBuffer.toString()));

    // 3. 生成 Excel (.xlsx)
    final exportItems = withPinCustomers
        .map(
          (c) => CustomerExportItem(
            fullName: c.fullName,
            passportNumber: c.passportNumber,
            pin: (c.pin ?? '').trim(),
            mdacEmail: mdacEmail,
            formattedPhone: formattedPhone,
          ),
        )
        .toList();
    final xlsxBytes =
        CustomerExcelExporter.exportCustomersToXlsx(items: exportItems);

    final now = DateTime.now();
    final dateSuffix =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final fileNameXlsx = 'mdac_pin_customers_$dateSuffix.xlsx';
    final fileNameCsv = 'mdac_pin_customers_$dateSuffix.csv';

    Future<void> saveExportFile(String fileName, Uint8List bytes, String ext) async {
      try {
        final path = await FilePicker.platform.saveFile(
          dialogTitle: '保存 $fileName',
          fileName: fileName,
          type: FileType.custom,
          allowedExtensions: [ext],
          bytes: bytes,
        );
        if (path != null) {
          if (mounted) {
            widget.repository.recordExport(
              withPinCustomers.map((c) => c.id).toList(),
              widget.actor,
            );
            Navigator.of(context, rootNavigator: true).pop();
            showToast(context, '导出成功！已保存文件：$fileName');
          }
        }
      } catch (e) {
        if (mounted) {
          showToast(context, '保存文件失败：$e', error: true);
        }
      }
    }

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.table_chart_rounded, color: AppTheme.teal),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '导出客户 PIN 清单',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppTheme.teal.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${withPinCustomers.length} 位有 PIN',
                style: const TextStyle(
                  color: AppTheme.teal,
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 580,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
              if (excludedCount > 0) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline_rounded, size: 18, color: Color(0xFFD97706)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '勾选的 ${selectedCustomers.length} 位客户中，有 $excludedCount 位未获取 PIN，已自动排除。',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF92400E),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.canvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '导出字段对照（严格固定 5 列）：',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    const Text('A 列 (名字)：客户姓名', style: TextStyle(color: AppTheme.muted, fontSize: 12)),
                    const Text('B 列 (护照号)：客户护照号码', style: TextStyle(color: AppTheme.muted, fontSize: 12)),
                    const Text('C 列 (pin)：已获取的 6 位 PIN 码', style: TextStyle(color: AppTheme.muted, fontSize: 12)),
                    Text(
                      'D 列 (注册使用的gmail)：${mdacEmail.isEmpty ? "未配置" : mdacEmail}',
                      style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                    ),
                    Text(
                      'E 列 (注册使用的手机号码)：${formattedPhone.isEmpty ? "未配置" : formattedPhone}',
                      style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text('数据预览（前 5 条）：', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 160),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.line),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    children: withPinCustomers.take(5).map((c) {
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Text(
                                c.fullName,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                c.passportNumber,
                                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.teal.withValues(alpha: .1),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                c.pin!.trim(),
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.teal,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              if (withPinCustomers.length > 5) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '… 还有 ${withPinCustomers.length - 5} 条数据未展开',
                    style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('取消'),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: tsvContent));
              if (dialogCtx.mounted) {
                widget.repository.recordExport(
                  withPinCustomers.map((c) => c.id).toList(),
                  widget.actor,
                );
                Navigator.pop(dialogCtx);
                showToast(
                  context,
                  '已复制 ${withPinCustomers.length} 条数据到剪贴板！可在 Excel/WPS 直接按 Ctrl+V 粘贴。',
                );
              }
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('复制表格'),
          ),
          OutlinedButton.icon(
            onPressed: () => saveExportFile(fileNameCsv, csvBytes, 'csv'),
            icon: const Icon(Icons.description_outlined, size: 16),
            label: const Text('保存 CSV'),
          ),
          FilledButton.icon(
            onPressed: () => saveExportFile(fileNameXlsx, xlsxBytes, 'xlsx'),
            icon: const Icon(Icons.table_chart_rounded, size: 16),
            label: const Text('保存 Excel (.xlsx)'),
          ),
        ],
      ),
    );
  }

  Future<void> bundleSelectedPdf() async {
    if (selected.isEmpty) {
      showToast(context, '请先在列表中勾选需要打包的客户。');
      return;
    }
    final selectedCustomers = widget.repository.activeCustomers
        .where((customer) => selected.contains(customer.id))
        .toList();

    // 筛选已查或完成核验流程的客户
    final eligibleCustomers = selectedCustomers.where((c) {
      return c.businessStatus == 'VISIT_PASS_CHECKED' ||
          c.businessStatus == 'REGISTRATION_CHECKED';
    }).toList();

    if (eligibleCustomers.isEmpty) {
      showToast(
        context,
        '选中的 ${selectedCustomers.length} 位客户中，没有已完成核验流程（Visit Pass 已查 / Registration 已查）的客户。',
        error: true,
      );
      return;
    }

    final excludedCount = selectedCustomers.length - eligibleCustomers.length;

    // 显示确认弹窗
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.picture_as_pdf_outlined, color: AppTheme.teal),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '批量打包归档 PDF',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '已选 ${selectedCustomers.length} 位客户，其中可打包 ${eligibleCustomers.length} 位：',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  '• 每个客户生成独立 PDF：1页 Visit Pass 截图 + 1页护照原图 + 官方 Registration PDF\n'
                  '• 单个客户文件命名：YYYYMMDD_客户姓名.pdf\n'
                  '${eligibleCustomers.length > 1 ? "• 多人导出时：自动打包为一个 ZIP 压缩包下载" : "• 单人导出时：直接保存为 PDF 文件"}',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 13, height: 1.5),
                ),
                if (excludedCount > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFFD97706)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '有 $excludedCount 位客户尚未完成全部流程，将自动跳过。',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx, false),
            child: const Text('取消'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dlgCtx, true),
            icon: const Icon(Icons.download_rounded, size: 16),
            label: Text('开始打包 (${eligibleCustomers.length} 位)'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    // 显示打包进度对话框
    int progressIndex = 0;
    String currentAction = '正在准备打包...';
    StateSetter? dialogSetState;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (progressCtx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          dialogSetState = setDlgState;
          return AlertDialog(
            title: Row(
              children: [
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                const SizedBox(width: 12),
                const Text('正在打包归档 PDF...'),
              ],
            ),
            content: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '进度：$progressIndex / ${eligibleCustomers.length}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: eligibleCustomers.isEmpty ? 0 : progressIndex / eligibleCustomers.length,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    currentAction,
                    style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    final generatedFiles = <String, Uint8List>{};
    final errorCustomers = <String>[];

    try {
      for (int i = 0; i < eligibleCustomers.length; i++) {
        final c = eligibleCustomers[i];
        if (dialogSetState != null) {
          dialogSetState!(() {
            progressIndex = i + 1;
            currentAction = '正在下载并合成：${c.fullName} (${i + 1}/${eligibleCustomers.length})';
          });
        }

        try {
          final evidence = await CustomerBundleExporter.loadCustomerEvidence(
            customerId: c.id,
            customerName: c.fullName,
            fallbackPassportImagePath: c.passportImagePath,
          );
          final pdfBytes = await CustomerBundleExporter.generateCustomerPdf(evidence);
          final fileName = CustomerBundleExporter.formatCustomerPdfName(c.fullName);
          generatedFiles[fileName] = pdfBytes;
        } catch (e) {
          errorCustomers.add('${c.fullName}: $e');
        }
      }
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop(); // 关闭进度条
      }
    }

    if (generatedFiles.isEmpty) {
      if (mounted) {
        showToast(
          context,
          '打包失败，未能生成任何 PDF 文件：${errorCustomers.join("；")}',
          error: true,
        );
      }
      return;
    }

    // 保存文件（1人直接保存PDF，多人保存ZIP）
    if (generatedFiles.length == 1) {
      final entry = generatedFiles.entries.first;
      try {
        final path = await FilePicker.platform.saveFile(
          dialogTitle: '保存 ${entry.key}',
          fileName: entry.key,
          type: FileType.custom,
          allowedExtensions: ['pdf'],
          bytes: entry.value,
        );
        if (path != null && mounted) {
          showToast(context, 'PDF 导出成功：${entry.key}');
        }
      } catch (e) {
        if (mounted) showToast(context, '保存 PDF 失败：$e', error: true);
      }
    } else {
      final now = DateTime.now();
      final dateSuffix = '${now.year}${now.month.toString().padLeft(2, "0")}${now.day.toString().padLeft(2, "0")}_${now.hour.toString().padLeft(2, "0")}${now.minute.toString().padLeft(2, "0")}';
      final zipName = 'mdac_bundles_$dateSuffix.zip';
      try {
        final zipBytes = CustomerBundleExporter.createZipArchive(generatedFiles);
        final path = await FilePicker.platform.saveFile(
          dialogTitle: '保存 $zipName',
          fileName: zipName,
          type: FileType.custom,
          allowedExtensions: ['zip'],
          bytes: zipBytes,
        );
        if (path != null && mounted) {
          showToast(context, '成功导出 ${generatedFiles.length} 位客户档案包：$zipName');
        }
      } catch (e) {
        if (mounted) showToast(context, '保存 ZIP 压缩包失败：$e', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = filtered;
    final groups = _buildCustomerGroups(list);
    final compact = MediaQuery.sizeOf(context).width < 700;
    final isSearching = searchController.text.trim().isNotEmpty;
    return AppPage(
      eyebrow: 'CUSTOMERS · ${widget.repository.activeCustomers.length} ACTIVE',
      title: '客户档案',
      subtitle: '所有 MDAC 必填字段在进入自动化前都需要完整且已确认。',
      trailing: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          WorkerStatusChip(repository: widget.repository),
          IconButton.outlined(
            onPressed: () async {
              final results = await Future.wait([
                customerFunnelFilter == 'ARCHIVED'
                    ? widget.repository.syncArchivedCustomersFromSupabase()
                    : widget.repository.syncCustomersFromSupabase(),
                widget.repository.syncMdacBatchMembershipsFromSupabase(),
                widget.repository.syncAutomationTasksFromSupabase(),
                widget.repository.syncWorkersHealthFromSupabase(),
              ]);
              if (!context.mounted) return;
              final error =
                  results.firstWhere((e) => e != null, orElse: () => null);
              if (error != null) {
                showToast(context, error, error: true);
              } else {
                setState(() {});
                showToast(context, '已刷新客户档案、批次与 Worker 状态。');
              }
            },
            icon: const Icon(Icons.refresh_rounded, color: AppTheme.teal),
            tooltip: '刷新客户档案、批次与 Worker 状态',
          ),
          if (!widget.repository.remoteMode)
            OutlinedButton.icon(
              onPressed: createManualCustomer,
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('手动录入'),
            ),
          FilledButton.icon(
            onPressed: importDocument,
            icon: const Icon(Icons.add_rounded),
            label: const Text('导入护照'),
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          children: [
            if (widget.repository.ocrDrafts.isNotEmpty)
              OcrDraftSection(
                repository: widget.repository,
                actor: widget.actor,
              ),
            if (widget.repository.uploadRecords.isNotEmpty)
              UploadHistorySection(
                repository: widget.repository,
                actor: widget.actor,
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 14),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final search = TextField(
                    controller: searchController,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      hintText: '搜索姓名或护照号码',
                      prefixIcon: Icon(Icons.search_rounded),
                      isDense: true,
                    ),
                  );
                  final dateMenu = PopupMenuButton<String>(
                    initialValue: createdDateFilter,
                    onSelected: selectCreatedDateFilter,
                    itemBuilder: (context) => customerCreatedDateFilters
                        .map(
                          (item) =>
                              PopupMenuItem(value: item, child: Text(item)),
                        )
                        .toList(),
                    child: OutlinedButton.icon(
                      onPressed: null,
                      icon: const Icon(Icons.calendar_month_outlined),
                      label: Text(createdDateFilterLabel),
                    ),
                  );
                  final countryMenu = PopupMenuButton<String>(
                    initialValue: nationalityFilter,
                    onSelected: (value) =>
                        setState(() => nationalityFilter = value),
                    itemBuilder: (context) => availableNationalities
                        .map(
                          (item) =>
                              PopupMenuItem(value: item, child: Text(item)),
                        )
                        .toList(),
                    child: OutlinedButton.icon(
                      onPressed: null,
                      icon: const Icon(Icons.public_outlined),
                      label: Text(
                        nationalityFilter == '全部国家'
                            ? '国家'
                            : '国家：$nationalityFilter',
                      ),
                    ),
                  );
                  final withPinTotal = widget.repository.activeCustomers
                      .where((c) => (c.pin ?? '').trim().isNotEmpty)
                      .length;
                  final sortMenu = PopupMenuButton<String>(
                    initialValue: sortOption,
                    onSelected: (value) => setState(() => sortOption = value),
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: 'DEFAULT',
                        child: Text('默认排序 (录入时间最新)'),
                      ),
                      PopupMenuItem(
                        value: 'NAME_ASC',
                        child: Text('姓名升序 (A → Z)'),
                      ),
                      PopupMenuItem(
                        value: 'NAME_DESC',
                        child: Text('姓名降序 (Z → A)'),
                      ),
                    ],
                    child: OutlinedButton.icon(
                      onPressed: null,
                      icon: const Icon(Icons.sort_by_alpha_rounded),
                      label: Text(
                        sortOption == 'NAME_ASC'
                            ? '排序：姓名 (A-Z)'
                            : sortOption == 'NAME_DESC'
                                ? '排序：姓名 (Z-A)'
                                : '排序',
                      ),
                    ),
                  );
                  final hasCategoryFilters =
                      customerFunnelFilter != 'ALL' ||
                      businessStatusFilter != '全部' ||
                      createdDateFilter != '全部日期' ||
                      nationalityFilter != '全部国家' ||
                      onlyWithPinFilter ||
                      sortOption != 'DEFAULT';
                  final categoryFilters = Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      dateMenu,
                      countryMenu,
                      sortMenu,
                      FilterChip(
                        selected: onlyWithPinFilter,
                        showCheckmark: true,
                        avatar: Icon(
                          Icons.vpn_key_rounded,
                          size: 16,
                          color: onlyWithPinFilter
                              ? Colors.white
                              : AppTheme.teal,
                        ),
                        label: Text('只看已获取 PIN ($withPinTotal)'),
                        selectedColor: AppTheme.teal,
                        labelStyle: TextStyle(
                          color: onlyWithPinFilter
                              ? Colors.white
                              : AppTheme.ink,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                        onSelected: (val) {
                          setState(() {
                            onlyWithPinFilter = val;
                          });
                        },
                      ),
                      ActionChip(
                        avatar: Icon(
                          list.isNotEmpty && list.every((c) => selected.contains(c.id))
                              ? Icons.check_box_rounded
                              : Icons.select_all_rounded,
                          size: 16,
                          color: AppTheme.teal,
                        ),
                        label: Text(
                          list.isNotEmpty && list.every((c) => selected.contains(c.id))
                              ? '取消全选 (${list.length})'
                              : '全选当前 (${list.length})',
                        ),
                        onPressed: list.isEmpty ? null : () => toggleAll(list),
                      ),
                      if (hasCategoryFilters)
                        TextButton.icon(
                          onPressed: clearCustomerFilters,
                          icon: const Icon(Icons.clear_rounded, size: 17),
                          label: const Text('清除分类'),
                        ),
                    ],
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildFunnelBar(),
                      const SizedBox(height: 12),
                      search,
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: categoryFilters,
                      ),
                    ],
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '共 ${list.length} 位客户 · ${groups.length} 个分类卡片',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (groups.isNotEmpty)
                    TextButton.icon(
                      onPressed: () {
                        setState(() {
                          if (_allExpanded(groups)) {
                            _expandedGroupIds.clear();
                          } else {
                            _expandedGroupIds.addAll(groups.map((g) => g.id));
                          }
                        });
                      },
                      icon: Icon(
                        _allExpanded(groups)
                            ? Icons.unfold_less_rounded
                            : Icons.unfold_more_rounded,
                        size: 16,
                        color: AppTheme.teal,
                      ),
                      label: Text(
                        _allExpanded(groups) ? '全部收起' : '全部展开',
                        style: const TextStyle(
                          color: AppTheme.teal,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: (customerFunnelFilter == 'ARCHIVED' &&
                      widget.repository.archivedCustomersLoading &&
                      groups.isEmpty)
                  ? const SectionCard(
                      padding: EdgeInsets.all(32),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 12),
                            Text(
                              '正在从云端加载已归档客户...',
                              style: TextStyle(
                                color: AppTheme.muted,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : groups.isEmpty
                      ? const SectionCard(
                          padding: EdgeInsets.all(32),
                          child: EmptyState(
                            icon: Icons.people_outline_rounded,
                            title: '没有符合条件的客户',
                            body: '可以导入护照资料，或清除当前搜索条件。',
                          ),
                        )
                      : Column(
                          children: groups
                              .map((group) => _buildGroupCard(
                                    group,
                                    compact,
                                    isSearching,
                                  ))
                              .toList(),
                        ),
            ),
            if (selected.isNotEmpty)
              SelectionBar(
                count: selected.length,
                onMdac: startMdac,
                onPin: () => startSimpleTask(TaskType.gmailPin),
                onRegistration: () =>
                    startSimpleTask(TaskType.registrationCheck),
                onVisitPass: () => startSimpleTask(TaskType.visitPassCheck),
                onBundlePdf: bundleSelectedPdf,
                onArchive: toggleArchiveSelected,
                isArchiveView: customerFunnelFilter == 'ARCHIVED',
                onStatus: updateSelectedBusinessStatus,
                onCreatedAt: widget.role == UserRole.owner
                    ? updateSelectedCreatedAt
                    : null,
                onMergeBatch: mergeSelectedBatches,
                onSplitBatch: splitSelectedBatches,
                onExport: exportSelected,
                onDelete: widget.role == UserRole.owner ? deleteSelected : null,
              ),
            const SizedBox(height: 28),
          ],
        ),
      ),
    );
  }
}

class UploadHistorySection extends StatefulWidget {
  const UploadHistorySection({
    required this.repository,
    required this.actor,
    super.key,
  });

  final DemoRepository repository;
  final String actor;

  @override
  State<UploadHistorySection> createState() => _UploadHistorySectionState();
}

class _UploadHistorySectionState extends State<UploadHistorySection> {
  bool _expanded = false;

  DemoRepository get repository => widget.repository;
  String get actor => widget.actor;

  String _statusLabel(UploadStatus status) {
    switch (status) {
      case UploadStatus.selecting:
        return '准备中';
      case UploadStatus.uploading:
        return '上传中';
      case UploadStatus.uploaded:
        return '已上传';
      case UploadStatus.failed:
        return '上传失败';
    }
  }

  String _sizeLabel(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).ceil()} KB';
  }

  Color _statusColor(UploadRecord record) {
    if (record.status == UploadStatus.failed) return AppTheme.danger;
    if (record.status == UploadStatus.uploaded) return AppTheme.teal;
    return AppTheme.orange;
  }

  Future<void> _retry(BuildContext context, UploadRecord record) async {
    if (record.retryBytes == null) return;
    final error = await repository.retryUpload(record, actor);
    if (error != null && context.mounted) {
      showToast(context, error, error: true);
    }
  }

  void _showDetails(BuildContext context, UploadRecord record) {
    final color = _statusColor(record);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                record.fileName,
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${record.isPdf ? 'PDF' : '图片'} · ${_sizeLabel(record.sizeBytes)} · ${_statusLabel(record.status)}',
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
              if (record.batchId != null) ...[
                const SizedBox(height: 10),
                SelectableText(
                  'OCR 批次：${record.batchId}',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ],
              if (record.errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  record.errorMessage!,
                  style: const TextStyle(color: AppTheme.danger),
                ),
              ],
              if (record.status == UploadStatus.failed &&
                  record.retryBytes != null) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    _retry(context, record);
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('重新上传'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _recordRow(BuildContext context, UploadRecord record) {
    final color = _statusColor(record);
    return Material(
      color: const Color(0xFFF8FBFA),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _showDetails(context, record),
        child: Container(
          constraints: const BoxConstraints(minHeight: 58),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.line),
          ),
          child: Row(
            children: [
              Icon(
                record.isPdf
                    ? Icons.picture_as_pdf_outlined
                    : Icons.image_outlined,
                color: color,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      record.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.ink,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 3),
                    if (record.status == UploadStatus.uploading)
                      LinearProgressIndicator(
                        value: record.progress,
                        minHeight: 4,
                        borderRadius: BorderRadius.circular(4),
                        color: AppTheme.teal,
                        backgroundColor: AppTheme.mint,
                      )
                    else
                      Text(
                        '${record.isPdf ? 'PDF' : '图片'} · ${_sizeLabel(record.sizeBytes)}',
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                _statusLabel(record.status),
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                ),
              ),
              const SizedBox(width: 2),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppTheme.muted,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAll(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.78,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '全部上传记录',
                        style: TextStyle(
                          color: AppTheme.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      '${repository.uploadRecords.length} 条',
                      style: const TextStyle(color: AppTheme.muted),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: repository.uploadRecords.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, index) =>
                      _recordRow(sheetContext, repository.uploadRecords[index]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final records = repository.uploadRecords;
    final visible = records.take(3).toList(growable: false);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 14),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 17,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '上传记录 · ${records.length}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    AnimatedRotation(
                      turns: _expanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: AppTheme.teal,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeInOut,
              child: _expanded
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                      child: Column(
                        children: [
                          for (
                            var index = 0;
                            index < visible.length;
                            index++
                          ) ...[
                            _recordRow(context, visible[index]),
                            if (index < visible.length - 1)
                              const SizedBox(height: 8),
                          ],
                          if (records.length > visible.length) ...[
                            const SizedBox(height: 10),
                            TextButton.icon(
                              onPressed: () => _showAll(context),
                              icon: const Icon(Icons.list_alt_rounded),
                              label: Text('查看全部 ${records.length} 条'),
                            ),
                          ],
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool?> showOcrDraftReviewDialog(
  BuildContext context,
  DemoRepository repository,
  String actor,
  OcrDraft draft,
) async {
  final controllers = {
    'fullName': TextEditingController(text: draft.fullName),
    'passportNumber': TextEditingController(text: draft.passportNumber),
    'dateOfBirth': TextEditingController(text: draft.dateOfBirth),
    'placeOfBirth': TextEditingController(text: draft.placeOfBirth),
    'nationality': TextEditingController(text: draft.nationality),
    'passportExpiryDate': TextEditingController(
      text: draft.passportExpiryDate,
    ),
  };
  final formKey = GlobalKey<FormState>();
  String? selectedGender = customerGenderOptions.contains(draft.gender)
      ? draft.gender
      : null;

  Widget fieldBlock(String label, Widget field) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppTheme.muted,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        field,
      ],
    ),
  );

  TextFormField textField(String key, String label) => TextFormField(
    controller: controllers[key],
    validator: (value) =>
        value == null || value.trim().isEmpty ? '请输入$label' : null,
    decoration: const InputDecoration(
      isDense: true,
      border: OutlineInputBorder(),
    ),
  );

  TextFormField dateField(String key) => TextFormField(
    controller: controllers[key],
    keyboardType: TextInputType.number,
    maxLength: 10,
    inputFormatters: [MdacDateInputFormatter()],
    validator: (value) =>
        isMdacDate(value?.trim() ?? '') ? null : '请输入有效日期，格式为 DD/MM/YYYY',
    decoration: const InputDecoration(
      hintText: '输入 8 位数字，自动加入 /',
      counterText: '',
      isDense: true,
      border: OutlineInputBorder(),
    ),
  );

  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: const Text('人工确认 OCR 结果'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${draft.sourceLabel} · ${draft.sourceIndex}',
                    style: const TextStyle(
                      color: AppTheme.muted,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ConfidenceBanner(confidence: draft.confidence),
                  const SizedBox(height: 16),
                  fieldBlock('姓名', textField('fullName', '姓名')),
                  fieldBlock('护照号码', textField('passportNumber', '护照号码')),
                  fieldBlock('出生日期（DD/MM/YYYY）', dateField('dateOfBirth')),
                  fieldBlock('出生地点', textField('placeOfBirth', '出生地点')),
                  fieldBlock('国籍代码', textField('nationality', '国籍代码')),
                  fieldBlock(
                    '性别',
                    DropdownButtonFormField<String>(
                      initialValue: selectedGender,
                      decoration: const InputDecoration(
                        hintText: '请选择性别',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: customerGenderOptions
                          .map(
                            (gender) => DropdownMenuItem(
                              value: gender,
                              child: Text(gender),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        setDialogState(() => selectedGender = value);
                      },
                      validator: (value) => value == null ? '请选择性别' : null,
                    ),
                  ),
                  fieldBlock(
                    '护照有效期（DD/MM/YYYY）',
                    dateField('passportExpiryDate'),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final confirm = await showDialog<bool>(
                context: dialogContext,
                builder: (ctx) => AlertDialog(
                  title: const Text('废弃此识别草稿？'),
                  content: Text(
                    '确定要废弃 ${draft.fullName.isEmpty ? draft.passportNumber : draft.fullName} 的识别草稿吗？废弃后将不再显示。',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('返回'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.danger,
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('确认废弃'),
                    ),
                  ],
                ),
              );
              if (confirm == true) {
                await repository.discardOcrDraftWithSync(draft, actor);
                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext, false);
                  showToast(context, '已废弃该识别草稿。');
                }
              }
            },
            style: TextButton.styleFrom(foregroundColor: AppTheme.danger),
            child: const Text('废弃草稿'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              if (!(formKey.currentState?.validate() ?? false)) return;
              final values = controllers.map(
                (key, controller) => MapEntry(key, controller.text),
              )..['gender'] = selectedGender ?? '';
              final error = await repository.confirmOcrWithSync(
                draft,
                values,
                actor,
              );
              if (!dialogContext.mounted) return;
              if (error != null) {
                showToast(dialogContext, error, error: true);
              } else {
                Navigator.pop(dialogContext, true);
              }
            },
            child: const Text('确认并建档'),
          ),
        ],
      ),
    ),
  );
  await Future<void>.delayed(const Duration(milliseconds: 350));
  for (final controller in controllers.values) {
    controller.dispose();
  }
  if (result == true && context.mounted) {
    final msg = repository.lastConfirmedOrderSummary ?? '已创建客户档案与订单，初始状态为待处理。';
    showToast(context, msg);
  }
  return result;
}

class OcrDraftSection extends StatelessWidget {
  const OcrDraftSection({
    required this.repository,
    required this.actor,
    super.key,
  });

  final DemoRepository repository;
  final String actor;

  Future<void> review(BuildContext context, OcrDraft draft) =>
      showOcrDraftReviewDialog(context, repository, actor, draft);


  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 14),
      child: SectionCard(
        title: '待审核 OCR · ${repository.ocrDrafts.length}',
        actionLabel: '规则说明',
        onAction: () =>
            showToast(context, '必填字段：姓名、出生日期、出生地点、国籍、性别、护照号、护照过期日期。'),
        child: Column(
          children: repository.ocrDrafts
              .map(
                (draft) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: draft.isLowConfidence
                              ? const Color(0xFFFFEBD8)
                              : AppTheme.mint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          draft.sourceLabel.endsWith('.pdf')
                              ? Icons.picture_as_pdf_outlined
                              : Icons.image_outlined,
                          color: draft.isLowConfidence
                              ? AppTheme.orange
                              : AppTheme.teal,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              draft.fullName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppTheme.ink,
                              ),
                            ),
                            Text(
                              '${draft.passportNumber} · ${draft.sourceIndex}',
                              style: const TextStyle(
                                color: AppTheme.muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ConfidencePill(value: draft.confidence),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: '废弃草稿',
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: AppTheme.danger,
                          size: 20,
                        ),
                        onPressed: () async {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('废弃此识别草稿？'),
                              content: Text(
                                '确定要废弃 ${draft.fullName.isEmpty ? draft.passportNumber : draft.fullName} 的识别草稿吗？废弃后将不再显示。',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('取消'),
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppTheme.danger,
                                  ),
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('确认废弃'),
                                ),
                              ],
                            ),
                          );
                          if (confirm == true) {
                            await repository.discardOcrDraftWithSync(draft, actor);
                            if (context.mounted) {
                              showToast(context, '已废弃该识别草稿。');
                            }
                          }
                        },
                      ),
                      const SizedBox(width: 4),
                      OutlinedButton(
                        onPressed: () => review(context, draft),
                        child: const Text('审核'),
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

class TasksScreen extends StatefulWidget {
  const TasksScreen({
    required this.repository,
    this.onOpenCustomersWithSelection,
    super.key,
  });

  final DemoRepository repository;
  final void Function(List<String> customerIds)? onOpenCustomersWithSelection;

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  int _activeTab = 0; // 0: 最新批次, 1: 历史任务
  Timer? _pollTimer;

  DemoRepository get repository => widget.repository;

  @override
  void initState() {
    super.initState();
    if (repository.remoteMode) {
      repository.syncAutomationTasksFromSupabase();
      _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        if (mounted && repository.remoteMode && _activeTab == 0) {
          repository.syncAutomationTasksFromSupabase();
        }
      });
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {

    return AppPage(
      eyebrow: 'AUTOMATION QUEUE · ${repository.tasks.length} LATEST BATCHES',
      title: '任务队列',
      subtitle: '手机负责创建任务，Worker 负责领取、逐项执行和写回结果。',
      trailing: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.end,
        children: [
          IconButton.outlined(
            onPressed: () async {
              if (_activeTab == 0) {
                final error = await repository.syncAutomationTasksFromSupabase();
                if (!context.mounted) return;
                if (error != null) {
                  showToast(context, error, error: true);
                } else {
                  showToast(context, '已刷新最新自动化任务。');
                }
              } else {
                await repository.fetchBatchHistory(refresh: true);
                if (!context.mounted) return;
                showToast(context, '已刷新历史任务批次。');
              }
            },
            icon: const Icon(Icons.refresh_rounded, color: AppTheme.teal),
            tooltip: '刷新任务队列',
          ),
          WorkerStatus(repository: repository),
        ],
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 0, 28, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            WorkerBanner(repository: repository),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.line),
              ),
              padding: const EdgeInsets.all(4),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _activeTab = 0),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: _activeTab == 0 ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: _activeTab == 0
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.06),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ]
                              : null,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.bolt_rounded,
                              size: 18,
                              color: _activeTab == 0 ? AppTheme.teal : AppTheme.muted,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '最新任务 · ${repository.tasks.length}',
                              style: TextStyle(
                                fontWeight: _activeTab == 0 ? FontWeight.w700 : FontWeight.w500,
                                color: _activeTab == 0 ? AppTheme.ink : AppTheme.muted,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: () {
                        setState(() => _activeTab = 1);
                        if (repository.historyTasks.isEmpty && repository.remoteMode) {
                          repository.fetchBatchHistory(refresh: true);
                        }
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: _activeTab == 1 ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: _activeTab == 1
                              ? [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.06),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ]
                              : null,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.history_rounded,
                              size: 18,
                              color: _activeTab == 1 ? AppTheme.teal : AppTheme.muted,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '历史任务',
                              style: TextStyle(
                                fontWeight: _activeTab == 1 ? FontWeight.w700 : FontWeight.w500,
                                color: _activeTab == 1 ? AppTheme.ink : AppTheme.muted,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (_activeTab == 0) ...[
              if (repository.scheduledVisitPassBatches.isNotEmpty) ...[
                _ScheduledVisitPassSection(repository: repository),
                const SizedBox(height: 16),
              ],
              if (repository.tasks.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(
                      child: Column(
                        children: [
                          const Icon(Icons.inbox_outlined, size: 40, color: AppTheme.muted),
                          const SizedBox(height: 10),
                          const Text('暂无最新自动化任务', style: TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          const Text('可在“客户档案”勾选客户发起任务', style: TextStyle(color: AppTheme.muted, fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                )
              else
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: Column(
                      children: repository.tasks
                          .map(
                            (task) => TaskRow(
                              task: task,
                              repository: repository,
                              onOpenCustomersWithSelection:
                                  widget.onOpenCustomersWithSelection,
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ),
            ] else ...[
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '历史批次列表 (${repository.historyTasks.length})',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          IconButton(
                            icon: const Icon(Icons.refresh_rounded, size: 20, color: AppTheme.teal),
                            tooltip: '刷新历史任务',
                            onPressed: () => repository.fetchBatchHistory(refresh: true),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    if (repository.historyTasks.isEmpty && repository.isLoadingHistory)
                      const Padding(
                        padding: EdgeInsets.all(36),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (repository.historyTasks.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(36),
                        child: Center(
                          child: Text('暂无历史批次记录', style: TextStyle(color: AppTheme.muted)),
                        ),
                      )
                    else
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: repository.historyTasks.length,
                        separatorBuilder: (_, __) => const Divider(height: 1, indent: 20, endIndent: 20),
                        itemBuilder: (context, idx) {
                          final task = repository.historyTasks[idx];
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                            leading: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: taskTypeColor(task.type).withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(taskTypeIcon(task.type), color: taskTypeColor(task.type), size: 20),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    task.note.isNotEmpty ? task.note : taskTypeLabel(task.type),
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                TaskStatusPill(status: task.status),
                              ],
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '${task.successCount}/${task.totalCount} 成功 · ${task.failedCount} 失败 · ${formatDate(task.createdAt)} · ${task.createdBy}',
                                style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                              ),
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
                            onTap: () => showTaskDetail(
                              context,
                              task,
                              repository,
                              onOpenCustomersWithSelection: widget.onOpenCustomersWithSelection,
                            ),
                          );
                        },
                      ),
                    if (repository.hasMoreHistory) ...[
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        child: Center(
                          child: repository.isLoadingHistory
                              ? const SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : OutlinedButton.icon(
                                  onPressed: () => repository.fetchBatchHistory(),
                                  icon: const Icon(Icons.expand_more_rounded, size: 18),
                                  label: const Text('加载更多历史批次 (每页 20 条)'),
                                ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            SectionCard(
              title: '状态说明',
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  StatusLegend(label: '排队中', color: const Color(0xFFE0EDF8)),
                  StatusLegend(label: '执行中', color: const Color(0xFFFFEBD8)),
                  StatusLegend(label: '成功', color: AppTheme.mint),
                  StatusLegend(label: '部分成功', color: const Color(0xFFFFF3CE)),
                  StatusLegend(
                    label: '失败 / 待处理',
                    color: const Color(0xFFFFE2E0),
                  ),
                  StatusLegend(label: '待人工确认', color: const Color(0xFFECE6FA)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SettingsHistoryStorage {
  static const String _mdacEmailHistoryKey = 'mdac_email_history_v1';
  static const String _gmailAccountHistoryKey = 'gmail_account_history_v1';

  static Future<List<String>> getMdacEmailHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(_mdacEmailHistoryKey) ?? <String>[];
    } catch (_) {
      return <String>[];
    }
  }

  static Future<void> addMdacEmail(String email) async {
    final clean = email.trim().toLowerCase();
    if (clean.isEmpty || !clean.contains('@')) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_mdacEmailHistoryKey) ?? <String>[];
      list.removeWhere((item) => item.toLowerCase() == clean);
      list.insert(0, clean);
      if (list.length > 30) list.removeRange(30, list.length);
      await prefs.setStringList(_mdacEmailHistoryKey, list);
    } catch (_) {}
  }

  static Future<void> removeMdacEmail(String email) async {
    final clean = email.trim().toLowerCase();
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_mdacEmailHistoryKey) ?? <String>[];
      list.removeWhere((item) => item.toLowerCase() == clean);
      await prefs.setStringList(_mdacEmailHistoryKey, list);
    } catch (_) {}
  }

  static Future<List<Map<String, String>>> getGmailAccountHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_gmailAccountHistoryKey);
      if (raw == null || raw.trim().isEmpty) return <Map<String, String>>[];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((item) => {
                  'email': (item['email'] ?? '').toString().trim().toLowerCase(),
                  'app_password': (item['app_password'] ?? '').toString().trim(),
                })
            .where((item) => item['email']!.isNotEmpty)
            .toList();
      }
      return <Map<String, String>>[];
    } catch (_) {
      return <Map<String, String>>[];
    }
  }

  static Future<void> saveGmailAccount({
    required String email,
    required String appPassword,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanPass = appPassword.trim();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = await getGmailAccountHistory();
      String passwordToSave = cleanPass;
      final existingIndex = current.indexWhere((it) => it['email'] == cleanEmail);
      if (passwordToSave.isEmpty && existingIndex != -1) {
        passwordToSave = current[existingIndex]['app_password'] ?? '';
      }
      current.removeWhere((it) => it['email'] == cleanEmail);
      current.insert(0, {
        'email': cleanEmail,
        'app_password': passwordToSave,
      });
      if (current.length > 30) current.removeRange(30, current.length);
      await prefs.setString(_gmailAccountHistoryKey, jsonEncode(current));
    } catch (_) {}
  }

  static Future<void> removeGmailAccount(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = await getGmailAccountHistory();
      current.removeWhere((it) => it['email'] == cleanEmail);
      await prefs.setString(_gmailAccountHistoryKey, jsonEncode(current));
    } catch (_) {}
  }
}

class MdacSettingsEditor extends StatefulWidget {
  const MdacSettingsEditor({required this.repository, super.key});

  final DemoRepository repository;

  @override
  State<MdacSettingsEditor> createState() => _MdacSettingsEditorState();
}

class _MdacSettingsEditorState extends State<MdacSettingsEditor> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _regionController = TextEditingController();
  final _embarkController = TextEditingController();
  final _vesselController = TextEditingController();
  final _address1Controller = TextEditingController();
  final _address2Controller = TextEditingController();
  final _stateController = TextEditingController();
  final _cityController = TextEditingController();
  final _postcodeController = TextEditingController();

  String _travelMode = '2';
  String _accommodationStay = '02';
  String _pobMode = 'NATIONALITY';
  bool _saving = false;
  bool _dirty = false;
  List<String> _emailHistory = [];

  @override
  void initState() {
    super.initState();
    _applySettings(widget.repository.mdacSettings ?? MdacSettings.defaults());
    widget.repository.addListener(_onRepositoryChanged);
    _loadEmailHistory();
  }

  @override
  void dispose() {
    widget.repository.removeListener(_onRepositoryChanged);
    for (final controller in [
      _emailController,
      _phoneController,
      _regionController,
      _embarkController,
      _vesselController,
      _address1Controller,
      _address2Controller,
      _stateController,
      _cityController,
      _postcodeController,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadEmailHistory() async {
    final list = await SettingsHistoryStorage.getMdacEmailHistory();
    if (mounted) {
      setState(() {
        _emailHistory = list;
      });
    }
  }

  void _onRepositoryChanged() {
    if (!mounted) return;
    if (!_dirty && !_saving && widget.repository.mdacSettings != null) {
      _applySettings(widget.repository.mdacSettings!);
    }
    setState(() {});
  }

  void _applySettings(MdacSettings settings) {
    _emailController.text = settings.mdacEmail;
    _phoneController.text = settings.mdacPhone;
    _regionController.text = settings.regionCode;
    _embarkController.text = settings.embarkCountry;
    _vesselController.text = settings.vessel;
    _address1Controller.text = settings.address1;
    _address2Controller.text = settings.address2;
    _stateController.text = johorStateCode;
    _cityController.text = johorCityCodes.containsKey(settings.cityCode)
        ? settings.cityCode
        : defaultJohorCityCode;
    _postcodeController.text = settings.postcode;
    _travelMode = settings.travelMode;
    _accommodationStay = settings.accommodationStay;
    _pobMode = settings.pobMode;
    _dirty = false;
  }

  void _markDirty(String _) {
    if (!_dirty) setState(() => _dirty = true);
  }

  String? _required(String? value, String label) {
    if (value == null || value.trim().isEmpty) return '$label不能为空';
    return null;
  }

  String? _email(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'MDAC 联系邮箱不能为空';
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(text)) {
      return '请输入有效的邮箱地址';
    }
    return null;
  }

  String? _code(String? value, String label, int length) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return '$label不能为空';
    if (!RegExp('^[0-9]{${length}}\$').hasMatch(text)) {
      return '$label必须是 $length 位数字代码';
    }
    return null;
  }

  MdacSettings _settingsFromForm() => MdacSettings(
    mdacEmail: _emailController.text.trim(),
    mdacPhone: _phoneController.text.trim(),
    regionCode: _regionController.text.trim(),
    travelMode: _travelMode,
    embarkCountry: _embarkController.text.trim().toUpperCase(),
    vessel: _vesselController.text.trim(),
    accommodationStay: _accommodationStay,
    address1: _address1Controller.text.trim(),
    address2: _address2Controller.text.trim(),
    stateCode: johorStateCode,
    cityCode: _cityController.text,
    postcode: _postcodeController.text.trim(),
    pobMode: _pobMode,
  );

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      showToast(context, '请先修正 MDAC 默认配置中的必填项。', error: true);
      return;
    }
    setState(() => _saving = true);
    final error = await widget.repository.saveMdacSettings(_settingsFromForm());
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (error == null) _dirty = false;
    });
    if (error == null) {
      await SettingsHistoryStorage.addMdacEmail(_emailController.text);
      await _loadEmailHistory();
    }
    showToast(
      context,
      error ?? 'MDAC 默认配置已保存；联系邮箱已记入历史。',
      error: error != null,
    );
  }

  Widget _textField({
    required String label,
    required TextEditingController controller,
    String? hint,
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    int maxLines = 1,
    bool readOnly = false,
  }) {
    return TextFormField(
      controller: controller,
      readOnly: readOnly,
      keyboardType: keyboardType,
      maxLines: maxLines,
      onChanged: _markDirty,
      validator: validator,
      decoration: InputDecoration(labelText: label, hintText: hint),
    );
  }

  Widget _wideField(double width, Widget child) =>
      SizedBox(width: width, child: child);

  @override
  Widget build(BuildContext context) {
    final settings = widget.repository.mdacSettings ?? MdacSettings.defaults();
    return SectionCard(
      title: 'MDAC 默认业务配置',
      actionLabel: settings.isComplete ? '已配置' : '待完善',
      onAction: null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final oneColumn = constraints.maxWidth < 720;
          final fieldWidth = oneColumn
              ? constraints.maxWidth
              : (constraints.maxWidth - 16) / 2;
          return Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '这些是新 MDAC 批次使用的固定业务默认值，可在 App 修改。联系邮箱会自动记忆使用过的历史 Gmail，可在切换时直接选取。',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    _wideField(
                      fieldWidth,
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextFormField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            validator: _email,
                            onChanged: _markDirty,
                            decoration: InputDecoration(
                              labelText: 'MDAC 联系邮箱',
                              hintText: '例如 mdac.guest@gmail.com',
                              suffixIcon: _emailHistory.isNotEmpty
                                  ? PopupMenuButton<String>(
                                      icon: const Icon(
                                        Icons.history_rounded,
                                        color: AppTheme.teal,
                                      ),
                                      tooltip: '选择历史使用过的 Gmail',
                                      onSelected: (email) {
                                        setState(() {
                                          _emailController.text = email;
                                          _dirty = true;
                                        });
                                        showToast(context, '已选择历史邮箱: $email');
                                      },
                                      itemBuilder: (context) => [
                                        const PopupMenuItem<String>(
                                          enabled: false,
                                          child: Text(
                                            '历史使用过的 Gmail：',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: AppTheme.muted,
                                            ),
                                          ),
                                        ),
                                        ..._emailHistory.map(
                                          (email) => PopupMenuItem<String>(
                                            value: email,
                                            child: Row(
                                              children: [
                                                const Icon(
                                                  Icons.mail_outline_rounded,
                                                  size: 16,
                                                  color: AppTheme.teal,
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(
                                                    email,
                                                    style: const TextStyle(fontSize: 13),
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                IconButton(
                                                  icon: const Icon(
                                                    Icons.close_rounded,
                                                    size: 14,
                                                    color: AppTheme.muted,
                                                  ),
                                                  padding: EdgeInsets.zero,
                                                  constraints: const BoxConstraints(),
                                                  tooltip: '从历史中移除',
                                                  onPressed: () async {
                                                    Navigator.pop(context);
                                                    await SettingsHistoryStorage.removeMdacEmail(email);
                                                    await _loadEmailHistory();
                                                  },
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    )
                                  : null,
                            ),
                          ),
                          if (_emailHistory.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  const Text(
                                    '历史记录: ',
                                    style: TextStyle(fontSize: 11, color: AppTheme.muted),
                                  ),
                                  ..._emailHistory.take(4).map(
                                    (email) => Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        avatar: const Icon(Icons.history, size: 12),
                                        label: Text(
                                          email,
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            _emailController.text = email;
                                            _dirty = true;
                                          });
                                        },
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    _wideField(
                      fieldWidth,
                      _textField(
                        label: 'MDAC 手机号码',
                        controller: _phoneController,
                        keyboardType: TextInputType.phone,
                        validator: (value) => _required(value, 'MDAC 手机号码'),
                      ),
                    ),
                    _wideField(
                      fieldWidth,
                      _textField(
                        label: 'MDAC 地区代码',
                        hint: '例如 60、86、65、852',
                        controller: _regionController,
                        keyboardType: TextInputType.number,
                        readOnly: false,
                        validator: (value) {
                          final text = value?.trim() ?? '';
                          if (text.isEmpty) return 'MDAC 地区代码不能为空';
                          if (!RegExp(r'^[0-9]{1,4}$').hasMatch(text)) {
                            return '请输入 1 至 4 位数字地区代码（如 60、86）';
                          }
                          return null;
                        },
                      ),
                    ),
                    _wideField(
                      fieldWidth,
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _travelMode,
                        decoration: const InputDecoration(labelText: '交通方式'),
                        items: const [
                          DropdownMenuItem(value: '1', child: Text('AIR · 空运')),
                          DropdownMenuItem(
                            value: '2',
                            child: Text('LAND · 陆路'),
                          ),
                          DropdownMenuItem(value: '3', child: Text('SEA · 海运')),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() {
                              _travelMode = value;
                              _dirty = true;
                            });
                          }
                        },
                        validator: (value) => value == null ? '请选择交通方式' : null,
                      ),
                    ),
                    _wideField(
                      fieldWidth,
                      _textField(
                        label: '最后出发国家（三字码）',
                        controller: _embarkController,
                        hint: '例如 CHN',
                        validator: (value) {
                          final text = value?.trim().toUpperCase() ?? '';
                          if (!RegExp(r'^[A-Z]{3}$').hasMatch(text)) {
                            return '请输入 3 位大写国家代码';
                          }
                          return null;
                        },
                      ),
                    ),
                    _wideField(
                      fieldWidth,
                      _textField(
                        label: '航班 / 车辆 / 船只编号',
                        controller: _vesselController,
                        validator: (value) => _required(value, '交通编号'),
                      ),
                    ),
                    _wideField(
                      fieldWidth,
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _accommodationStay,
                        decoration: const InputDecoration(labelText: '住宿类型'),
                        items: const [
                          DropdownMenuItem(
                            value: '01',
                            child: Text('HOTEL / MOTEL / REST HOUSE'),
                          ),
                          DropdownMenuItem(value: '02', child: Text('朋友或亲属住所')),
                          DropdownMenuItem(value: '99', child: Text('其他')),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() {
                              _accommodationStay = value;
                              _dirty = true;
                            });
                          }
                        },
                        validator: (value) => value == null ? '请选择住宿类型' : null,
                      ),
                    ),
                    _wideField(
                      fieldWidth,
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _pobMode,
                        decoration: const InputDecoration(
                          labelText: 'Place of Birth 映射',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'NATIONALITY',
                            child: Text('使用国籍代码（旧版规则）'),
                          ),
                          DropdownMenuItem(
                            value: 'CUSTOMER',
                            child: Text('使用客户出生地点'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() {
                              _pobMode = value;
                              _dirty = true;
                            });
                          }
                        },
                        validator: (value) =>
                            value == null ? '请选择 POB 映射' : null,
                      ),
                    ),
                    _wideField(
                      fieldWidth,
                      _textField(
                        label: '马来西亚住宿地址第一行',
                        controller: _address1Controller,
                        validator: (value) => _required(value, '住宿地址第一行'),
                      ),
                    ),
                    _wideField(
                      fieldWidth,
                      _textField(
                        label: '马来西亚住宿地址第二行（可空）',
                        controller: _address2Controller,
                      ),
                    ),
                    _wideField(
                      fieldWidth,
                      _textField(
                        label: '马来西亚州代码（固定为 JOHOR）',
                        controller: _stateController,
                        readOnly: true,
                        validator: (value) =>
                            value == johorStateCode ? null : '州代码必须是 01（JOHOR）',
                      ),
                    ),
                    _wideField(
                      fieldWidth,
                      DropdownButtonFormField<String>(
                        key: ValueKey(_cityController.text),
                        isExpanded: true,
                        initialValue: _cityController.text,
                        decoration: const InputDecoration(
                          labelText: '马来西亚城市代码（仅 JOHOR）',
                        ),
                        items: johorCityCodes.entries
                            .map(
                              (entry) => DropdownMenuItem(
                                value: entry.key,
                                child: Text('${entry.value} · ${entry.key}'),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: (value) {
                          if (value != null) {
                            setState(() {
                              _cityController.text = value;
                              _dirty = true;
                            });
                          }
                        },
                        validator: (value) =>
                            value == null || !johorCityCodes.containsKey(value)
                            ? '请选择 JOHOR 城市'
                            : null,
                      ),
                    ),
                    _wideField(
                      fieldWidth,
                      _textField(
                        label: '住宿邮编',
                        controller: _postcodeController,
                        keyboardType: TextInputType.number,
                        validator: (value) => _code(value, '邮编', 5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_outlined),
                      label: Text(_saving ? '保存中…' : '保存 MDAC 默认配置'),
                    ),
                    if (_dirty)
                      const Text(
                        '有未保存修改',
                        style: TextStyle(color: AppTheme.orange, fontSize: 12),
                      ),
                    if (widget.repository.remoteMode)
                      const Text(
                        '保存到 Supabase，并写入审计日志',
                        style: TextStyle(color: AppTheme.muted, fontSize: 12),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class GmailSettingsEditor extends StatefulWidget {
  const GmailSettingsEditor({required this.repository, super.key});

  final DemoRepository repository;

  @override
  State<GmailSettingsEditor> createState() => _GmailSettingsEditorState();
}

class _GmailSettingsEditorState extends State<GmailSettingsEditor> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  List<Map<String, String>> _accountHistory = [];
  bool _saving = false;
  bool _dirty = false;
  bool _showPassword = false;

  @override
  void initState() {
    super.initState();
    _applySettings(widget.repository.gmailSettings ?? GmailSettings.defaults());
    widget.repository.addListener(_onRepositoryChanged);
    _loadAccountHistory();
  }

  @override
  void dispose() {
    widget.repository.removeListener(_onRepositoryChanged);
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _loadAccountHistory() async {
    final list = await SettingsHistoryStorage.getGmailAccountHistory();
    if (mounted) {
      setState(() {
        _accountHistory = list;
      });
    }
  }

  void _onRepositoryChanged() {
    if (!mounted) return;
    if (!_dirty && !_saving && widget.repository.gmailSettings != null) {
      _applySettings(widget.repository.gmailSettings!);
    }
    setState(() {});
  }

  void _applySettings(GmailSettings settings) {
    _emailController.text = settings.gmailAddress;
    _passwordController.clear();
    _dirty = false;
  }

  void _markDirty(String _) {
    if (!_dirty) setState(() => _dirty = true);
  }

  void _selectAccount(Map<String, String> account) {
    final email = account['email'] ?? '';
    final pass = account['app_password'] ?? '';
    setState(() {
      _emailController.text = email;
      _passwordController.text = pass;
      _dirty = true;
    });
    showToast(
      context,
      pass.isNotEmpty
          ? '已选择历史 Gmail，并自动填入 App Password'
          : '已选择历史 Gmail（无保存的密码，请补充输入）',
    );
  }

  String? _email(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Gmail 地址不能为空';
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(text)) {
      return '请输入有效的 Gmail 地址';
    }
    return null;
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      showToast(context, '请先输入有效的 Gmail 地址。', error: true);
      return;
    }
    final current = widget.repository.gmailSettings ?? GmailSettings.defaults();
    final address = _emailController.text.trim().toLowerCase();
    final password = _passwordController.text.trim();
    final addressChanged = address != current.gmailAddress;
    if (password.isEmpty &&
        (!current.credentialConfigured || addressChanged)) {
      showToast(
        context,
        addressChanged
            ? '更换 Gmail 地址时必须同时输入或选择带入 App Password。'
            : '首次配置必须输入 Gmail App Password。',
        error: true,
      );
      return;
    }
    setState(() => _saving = true);
    final error = await widget.repository.saveGmailSettings(
      GmailSettings(
        gmailAddress: address,
        credentialConfigured: current.credentialConfigured || password.isNotEmpty,
      ),
      appPassword: password,
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (error == null) {
        _dirty = false;
      }
    });
    if (error == null) {
      await SettingsHistoryStorage.saveGmailAccount(
        email: address,
        appPassword: password,
      );
      await _loadAccountHistory();
    }
    showToast(
      context,
      error ?? 'Gmail 地址和凭证已成功保存并同步！已记入历史记忆。',
      error: error != null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings =
        widget.repository.gmailSettings ?? GmailSettings.defaults();
    return SectionCard(
      title: 'Gmail PIN 默认邮箱',
      actionLabel: settings.isComplete ? '已配置' : '待完善',
      onAction: null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fieldWidth = constraints.maxWidth < 720
              ? constraints.maxWidth
              : (constraints.maxWidth - 16) / 2;
          final currentEmail = _emailController.text.trim().toLowerCase();
          final hasSavedPass = _accountHistory.any(
            (a) => a['email'] == currentEmail && (a['app_password'] ?? '').isNotEmpty,
          );

          return Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Gmail 地址和 App Password 会在保存时提交到加密 Vault 供 Worker 获取验证码；本地同时记忆历史 Gmail 及其 App Password，切换时一键选入，无需重复查找填写。',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
                if (_accountHistory.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceVariant.withOpacity(0.35),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Theme.of(context).dividerColor.withOpacity(0.5),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.history_edu_rounded,
                              size: 18,
                              color: AppTheme.teal,
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              '快捷切换历史 Gmail（自动带入 App Password）：',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          value: _accountHistory.any((a) => a['email'] == currentEmail)
                              ? currentEmail
                              : null,
                          hint: const Text('从历史保存的 Gmail 中选择...'),
                          isExpanded: true,
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            prefixIcon: Icon(Icons.account_circle_outlined, size: 20),
                          ),
                          items: _accountHistory.map((account) {
                            final email = account['email'] ?? '';
                            final hasPass = (account['app_password'] ?? '').isNotEmpty;
                            return DropdownMenuItem<String>(
                              value: email,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      email,
                                      style: const TextStyle(fontSize: 13),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: hasPass
                                          ? AppTheme.teal.withOpacity(0.12)
                                          : AppTheme.muted.withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          hasPass ? Icons.key_rounded : Icons.key_off_rounded,
                                          size: 12,
                                          color: hasPass ? AppTheme.teal : AppTheme.muted,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          hasPass ? '已存密码' : '无密码',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: hasPass ? AppTheme.teal : AppTheme.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                          onChanged: (selectedEmail) {
                            if (selectedEmail != null) {
                              final found = _accountHistory.firstWhere(
                                (a) => a['email'] == selectedEmail,
                                orElse: () => <String, String>{},
                              );
                              if (found.isNotEmpty) {
                                _selectAccount(found);
                              }
                            }
                          },
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: _accountHistory.map((account) {
                              final email = account['email'] ?? '';
                              final isSelected = email == currentEmail;
                              return Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: InputChip(
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  selected: isSelected,
                                  avatar: Icon(
                                    Icons.vpn_key_rounded,
                                    size: 13,
                                    color: isSelected ? Colors.white : AppTheme.teal,
                                  ),
                                  label: Text(
                                    email,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                    ),
                                  ),
                                  onPressed: () => _selectAccount(account),
                                  onDeleted: () async {
                                    await SettingsHistoryStorage.removeGmailAccount(email);
                                    await _loadAccountHistory();
                                    if (_emailController.text.trim().toLowerCase() == email) {
                                      _passwordController.clear();
                                    }
                                  },
                                  deleteIconColor: AppTheme.muted,
                                  deleteButtonTooltipMessage: '删除此历史账号',
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: fieldWidth,
                      child: TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        onChanged: _markDirty,
                        validator: _email,
                        decoration: const InputDecoration(
                          labelText: '用于接收 MDAC PIN 的 Gmail 地址',
                          hintText: '例如 mdac.company@gmail.com',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: fieldWidth,
                      child: TextFormField(
                        controller: _passwordController,
                        obscureText: !_showPassword,
                        enableSuggestions: false,
                        autocorrect: false,
                        onChanged: _markDirty,
                        decoration: InputDecoration(
                          labelText: 'Gmail App Password（密码）',
                          hintText: hasSavedPass
                              ? '已自动填入历史保存的 App Password'
                              : '首次或更换未记忆邮箱时需输入',
                          suffixIcon: IconButton(
                            icon: Icon(
                              _showPassword
                                  ? Icons.visibility_off_rounded
                                  : Icons.visibility_rounded,
                              size: 20,
                              color: AppTheme.muted,
                            ),
                            tooltip: _showPassword ? '隐藏密码' : '显示密码',
                            onPressed: () {
                              setState(() => _showPassword = !_showPassword);
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_outlined),
                      label: Text(_saving ? '保存中…' : '保存 Gmail 凭证与历史'),
                    ),
                    if (_dirty)
                      const Text(
                        '有未保存修改',
                        style: TextStyle(color: AppTheme.orange, fontSize: 12),
                      ),
                    if (widget.repository.remoteMode)
                      const Text(
                        '保存到 Supabase，并写入审计日志与本地记忆',
                        style: TextStyle(color: AppTheme.muted, fontSize: 12),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    required this.repository,
    required this.actor,
    required this.role,
    required this.onSignOut,
    super.key,
  });

  final DemoRepository repository;
  final String actor;
  final UserRole role;
  final VoidCallback onSignOut;

  Future<void> createAccount(BuildContext context) async {
    final nameController = TextEditingController();
    UserRole selectedRole = UserRole.operator;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('创建演示账号'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: '姓名',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<UserRole>(
                  initialValue: selectedRole,
                  decoration: const InputDecoration(labelText: '角色'),
                  items: UserRole.values
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(roleLabel(value)),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) setState(() => selectedRole = value);
                  },
                ),
                const SizedBox(height: 12),
                const Text(
                  '真实版本将在受保护的服务端创建 Auth 用户，并要求首次登录修改临时密码。',
                  style: TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('创建'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true &&
        nameController.text.trim().isNotEmpty &&
        context.mounted) {
      repository.addAccount(nameController.text.trim(), selectedRole, actor);
      showToast(context, '演示账号创建记录已写入审计日志。');
    }
    nameController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auditWidgets = repository.auditEvents
        .take(8)
        .map(
          (event) => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(
              Icons.receipt_long_outlined,
              color: AppTheme.muted,
              size: 20,
            ),
            title: Text(event, style: const TextStyle(fontSize: 13)),
            subtitle: const Text(
              '演示事件 · 由本地数据层记录',
              style: TextStyle(fontSize: 11, color: AppTheme.muted),
            ),
          ),
        )
        .toList();

    return AppPage(
      eyebrow: 'SYSTEM · SECURITY & INTEGRATIONS',
      title: '系统设置',
      subtitle: 'Supabase 与本地 Worker 已接入；多账号数据严格隔离。',

      trailing: OutlinedButton.icon(
        onPressed: onSignOut,
        icon: const Icon(Icons.logout_rounded),
        label: const Text('退出登录'),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 0, 28, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionCard(
              title: '当前账号',
              child: Row(
                children: [
                  Avatar(name: actor),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          actor,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: AppTheme.ink,
                          ),
                        ),
                        Text(
                          roleLabel(role),
                          style: const TextStyle(color: AppTheme.muted),
                        ),
                      ],
                    ),
                  ),
                  Chip(
                    label: Text(role == UserRole.owner ? '可管理账号' : '业务操作权限'),
                    backgroundColor: role == UserRole.owner
                        ? AppTheme.mint
                        : const Color(0xFFE0EDF8),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            MdacSettingsEditor(repository: repository),
            const SizedBox(height: 18),
            GmailSettingsEditor(repository: repository),
            const SizedBox(height: 18),
            SectionCard(
              title: '账号管理',
              actionLabel: role == UserRole.owner ? '创建演示账号' : null,
              onAction: role == UserRole.owner
                  ? () => createAccount(context)
                  : null,
              child: const SettingRow(
                icon: Icons.group_add_outlined,
                title: 'OWNER / OPERATOR 白名单',
                body: '首期仅允许登记账号登录；停用、审计和历史记录保留策略已在规格中定义。',
              ),
            ),
            const SizedBox(height: 18),
            SectionCard(
              title: '集成状态',
              child: Column(
                children: const [
                  IntegrationRow(
                    icon: Icons.storage_outlined,
                    title: '数据平台',
                    status: 'Supabase 已接入',
                    detail: 'Auth、PostgreSQL 与私有 Storage 已启用；服务端密钥不进入 APK。',
                  ),
                  IntegrationRow(
                    icon: Icons.document_scanner_outlined,
                    title: '护照 OCR',
                    status: 'Azure Worker Online',
                    detail: 'Azure Document Intelligence 已部署；端到端脱敏文件验收待完成。',
                  ),
                  IntegrationRow(
                    icon: Icons.computer_outlined,
                    title: '办公室 Worker',
                    status: 'fill-preview deployed',
                    detail: '真实 MDAC 页面只填写、回读和截图；禁止 Submit，遇挑战转人工审核。',
                  ),
                  IntegrationRow(
                    icon: Icons.mail_outline_rounded,
                    title: 'Gmail PIN',
                    status: 'IMAP boundary',
                    detail:
                        '邮箱地址由 App 管理并随任务快照保存；App Password 加密存入 Supabase Vault。',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SectionCard(
              title: '安全提示',
              child: Column(
                children: const [
                  SettingRow(
                    icon: Icons.visibility_off_outlined,
                    title: '敏感字段最小化展示',
                    body: '正式版本应遮蔽护照号与 PIN，并使用短时限授权 URL 访问私有文件。',
                  ),
                  SettingRow(
                    icon: Icons.history_rounded,
                    title: '审计记录',
                    body: '导出、软删除、账号管理与任务创建都应写入 audit_logs.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SectionCard(
              title: '最近审计动作',
              child: Column(children: auditWidgets),
            ),
          ],
        ),
      ),
    );
  }
}

class AppPage extends StatelessWidget {
  const AppPage({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.child,
    this.trailing,
    super.key,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppTheme.canvas,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final heading = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        eyebrow,
                        style: const TextStyle(
                          color: AppTheme.teal,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.3,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        title,
                        style: Theme.of(context).textTheme.headlineLarge,
                      ),
                      const SizedBox(height: 7),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  );
                  if (trailing == null) return heading;
                  if (constraints.maxWidth < 640) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        heading,
                        const SizedBox(height: 16),
                        trailing!,
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: heading),
                      Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: trailing!,
                      ),
                    ],
                  );
                },
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

class SectionCard extends StatelessWidget {
  const SectionCard({
    required this.child,
    this.title,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.all(20),
    super.key,
  });

  final Widget child;
  final String? title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title!,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (actionLabel != null)
                    TextButton(onPressed: onAction, child: Text(actionLabel!)),
                ],
              ),
              const SizedBox(height: 16),
            ],
            child,
          ],
        ),
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  const StatCard({
    required this.label,
    required this.value,
    required this.caption,
    required this.icon,
    required this.tint,
    required this.onTap,
    this.width,
    super.key,
  });

  final String label;
  final String value;
  final String caption;
  final IconData icon;
  final Color tint;
  final VoidCallback onTap;
  final double? width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width ?? 210,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: tint,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: AppTheme.ink, size: 20),
                    ),
                    const Spacer(),
                    const Icon(Icons.more_horiz_rounded, color: AppTheme.muted),
                  ],
                ),
                const SizedBox(height: 18),
                Text(value, style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  caption,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class QuickAction extends StatelessWidget {
  const QuickAction({
    required this.icon,
    required this.title,
    required this.caption,
    required this.color,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String caption;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: color),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppTheme.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    caption,
                    style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_ios_rounded,
              color: AppTheme.muted,
              size: 15,
            ),
          ],
        ),
      ),
    );
  }
}

class Principle extends StatelessWidget {
  const Principle({
    required this.icon,
    required this.title,
    required this.body,
    super.key,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.canvas,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppTheme.teal),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            body,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 12,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class CustomerRow extends StatelessWidget {
  const CustomerRow({
    required this.customer,
    required this.checked,
    required this.onCheck,
    required this.onOpen,
    super.key,
  });

  final Customer customer;
  final bool checked;
  final ValueChanged<bool?> onCheck;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 620;
        return InkWell(
          onTap: onOpen,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 14 : 18,
              vertical: 14,
            ),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppTheme.line)),
            ),
            child: compact ? _buildCompact(context) : _buildWide(context),
          ),
        );
      },
    );
  }

  Widget _buildCompact(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 30,
          child: Checkbox(value: checked, onChanged: onCheck),
        ),
        const SizedBox(width: 8),
        Avatar(name: customer.fullName),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                customer.fullName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppTheme.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${customer.passportNumber} · ${customer.nationality} · ${customer.gender}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppTheme.muted, fontSize: 11),
              ),
              const SizedBox(height: 7),
              Text(
                '录入于 ${formatShortDate(customer.createdAt)} · ${customer.createdBy}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppTheme.muted, fontSize: 10),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            StatusPill(status: customer.businessStatus),
            const SizedBox(height: 8),
            const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
          ],
        ),
      ],
    );
  }

  Widget _buildWide(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 30,
          child: Checkbox(value: checked, onChanged: onCheck),
        ),
        Expanded(
          flex: 3,
          child: Row(
            children: [
              Avatar(name: customer.fullName),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customer.fullName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppTheme.ink,
                      ),
                    ),
                    Text(
                      '${customer.nationality} · ${customer.gender} · ${customer.createdBy}',
                      style: const TextStyle(
                        color: AppTheme.muted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          flex: 2,
          child: Text(
            customer.passportNumber,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: AppTheme.ink,
            ),
          ),
        ),
        Expanded(flex: 2, child: StatusPill(status: customer.businessStatus)),
        SizedBox(
          width: 100,
          child: Text(
            formatShortDate(customer.createdAt),
            style: const TextStyle(color: AppTheme.muted, fontSize: 12),
          ),
        ),
        const SizedBox(width: 10),
        const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
      ],
    );
  }
}

class SelectionBar extends StatelessWidget {
  const SelectionBar({
    required this.count,
    required this.onMdac,
    required this.onPin,
    required this.onRegistration,
    required this.onVisitPass,
    this.onArchive,
    this.isArchiveView = false,
    this.onStatus,
    this.onCreatedAt,
    this.onMergeBatch,
    this.onSplitBatch,
    required this.onExport,
    this.onBundlePdf,
    this.onDelete,
    super.key,
  });

  final int count;
  final VoidCallback onMdac;
  final VoidCallback onPin;
  final VoidCallback onRegistration;
  final VoidCallback onVisitPass;
  final VoidCallback? onArchive;
  final bool isArchiveView;
  final VoidCallback? onStatus;
  final VoidCallback? onCreatedAt;
  final VoidCallback? onMergeBatch;
  final VoidCallback? onSplitBatch;
  final VoidCallback onExport;
  final VoidCallback? onBundlePdf;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(28, 16, 28, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.deep,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppTheme.deep.withValues(alpha: .18),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          Text(
            '已选 $count 位',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 6),
          ActionChip(
            avatar: const Icon(Icons.flight_takeoff_rounded, size: 16),
            label: const Text('MDAC 注册'),
            onPressed: onMdac,
          ),
          ActionChip(
            avatar: const Icon(Icons.mail_outline_rounded, size: 16),
            label: const Text('获取 PIN'),
            onPressed: onPin,
          ),
          ActionChip(
            avatar: const Icon(Icons.manage_search_rounded, size: 16),
            label: const Text('查 Registration'),
            onPressed: onRegistration,
          ),
          ActionChip(
            avatar: const Icon(Icons.badge_outlined, size: 16),
            label: const Text('查 Visit Pass'),
            onPressed: onVisitPass,
          ),
          if (onBundlePdf != null)
            ActionChip(
              avatar: const Icon(Icons.picture_as_pdf_outlined, size: 16),
              label: const Text('打包归档 PDF'),
              onPressed: onBundlePdf,
            ),
          if (onArchive != null)
            ActionChip(
              avatar: Icon(
                isArchiveView
                    ? Icons.unarchive_outlined
                    : Icons.inventory_2_outlined,
                size: 16,
              ),
              label: Text(isArchiveView ? '移出归档' : '归档任务'),
              onPressed: onArchive,
            ),
          if (onStatus != null)
            ActionChip(
              avatar: const Icon(Icons.published_with_changes_rounded, size: 16),
              label: const Text('修改状态'),
              onPressed: onStatus,
            ),
          if (onCreatedAt != null)
            ActionChip(
              avatar: const Icon(Icons.edit_calendar_outlined, size: 16),
              label: const Text('修改创建时间'),
              onPressed: onCreatedAt,
            ),
          if (onMergeBatch != null)
            ActionChip(
              avatar: const Icon(Icons.merge_type_rounded, size: 16),
              label: const Text('合并批次'),
              onPressed: onMergeBatch,
            ),
          if (onSplitBatch != null)
            ActionChip(
              avatar: const Icon(Icons.call_split_rounded, size: 16),
              label: const Text('拆分批次'),
              onPressed: onSplitBatch,
            ),
          ActionChip(
            avatar: const Icon(Icons.file_download_outlined, size: 16),
            label: const Text('导出 Excel'),
            onPressed: onExport,
          ),
          if (onDelete != null)
            IconButton(
              onPressed: onDelete,
              tooltip: '永久删除',
              color: Colors.white70,
              icon: const Icon(Icons.delete_forever_outlined),
            ),
        ],
      ),
    );
  }
}

bool canCancelAutomationTask(AutomationTask task) =>
    task.status == TaskStatus.queued ||
    task.status == TaskStatus.needsReview ||
    task.status == TaskStatus.cancelled;

Future<void> confirmCancelAutomationTask(
  BuildContext context,
  AutomationTask task,
  DemoRepository repository,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(task.status == TaskStatus.cancelled ? '永久删除任务？' : '取消并删除任务？'),
      content: const Text('任务、未完成项目及相关结果会永久删除；客户档案会保留。此操作无法撤销。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('返回'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(task.status == TaskStatus.cancelled ? '确认删除' : '确认取消并删除'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  final error = await repository.cancelAutomationTask(task.id, '当前用户');
  if (!context.mounted) return;
  showToast(context, error ?? '任务记录已永久删除。', error: error != null);
}

bool canOpenHumanIntervention(AutomationTask task) =>
    task.status == TaskStatus.needsReview ||
    task.status == TaskStatus.partialSuccess ||
    task.status == TaskStatus.failed ||
    task.failedCount > 0 ||
    task.items.any((it) =>
        it['status'] == 'NEEDS_REVIEW' ||
        it['status'] == 'FAILED');

bool canOpenMdacHumanReview(AutomationTask task) => canOpenHumanIntervention(task);

Future<void> openTaskHumanIntervention(
  BuildContext context,
  AutomationTask task,
  DemoRepository repository, {
  void Function(List<String> customerIds)? onOpenCustomersWithSelection,
}) async {
  if (task.type == TaskType.mdacRegistration) {
    await openMdacHumanReview(context, task, repository);
  } else {
    await showTaskDetail(
      context,
      task,
      repository,
      onOpenCustomersWithSelection: onOpenCustomersWithSelection,
    );
  }
}

Future<void> openMdacHumanReview(
  BuildContext context,
  AutomationTask task,
  DemoRepository repository,
) async {
  final client = SupabaseGateway.client;
  if (client == null) {
    showToast(context, 'Supabase 未配置，无法打开 MDAC 人工处理。', error: true);
    return;
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => MdacHumanReviewScreen(batchId: task.id, supabase: client),
    ),
  );
  final syncErrors = await Future.wait<String?>([
    repository.syncAutomationTasksFromSupabase(),
    repository.syncCustomersFromSupabase(),
    repository.syncMdacBatchMembershipsFromSupabase(),
  ]);
  final errors = syncErrors.whereType<String>().toList();
  if (errors.isNotEmpty && context.mounted) {
    showToast(context, errors.join('\n'), error: true);
  }
}

class _ScheduledVisitPassSection extends StatefulWidget {
  const _ScheduledVisitPassSection({required this.repository});

  final DemoRepository repository;

  @override
  State<_ScheduledVisitPassSection> createState() =>
      _ScheduledVisitPassSectionState();
}

class _ScheduledVisitPassSectionState extends State<_ScheduledVisitPassSection> {
  final Set<String> _expandedBatchIds = <String>{};
  final Set<String> _busyBatchIds = <String>{};

  Future<void> _handleReschedule(
    String batchId,
    DateTime currentScheduledFor,
    int count,
  ) async {
    final nextTime = await showRescheduleVisitPassDialog(
      context,
      initialDateTime: currentScheduledFor,
      count: count,
    );
    if (nextTime == null || !mounted) return;
    setState(() => _busyBatchIds.add(batchId));
    final err = await widget.repository.rescheduleVisitPassBatch(
      batchId,
      'App',
      scheduledFor: nextTime,
    );
    if (!mounted) return;
    setState(() => _busyBatchIds.remove(batchId));
    if (err != null) {
      showToast(context, err, error: true);
    } else {
      showToast(context, '预约时间已修改为 ${formatScheduleDateTime(nextTime)}。');
    }
  }

  Future<void> _handleRunNow(String batchId, int count) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认立即执行'),
        content: Text('确定取消定时等待，立刻将这 $count 本护照交给电脑 Worker 执行 Check Visit Pass 吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('返回'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('立即执行'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _busyBatchIds.add(batchId));
    final err = await widget.repository.rescheduleVisitPassBatch(
      batchId,
      'App',
      scheduledFor: null,
    );
    if (!mounted) return;
    setState(() => _busyBatchIds.remove(batchId));
    if (err != null) {
      showToast(context, err, error: true);
    } else {
      showToast(context, '已切换为立即执行，Worker 将在几秒内自动领取。');
    }
  }

  Future<void> _handleCancel(String batchId, int count) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('取消预约任务'),
        content: Text('确定取消该预约批次（共 $count 本护照）吗？取消后这些护照将立即释放，可发起其他任务。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('保留预约'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认取消'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _busyBatchIds.add(batchId));
    final err = await widget.repository.cancelAutomationTask(batchId, 'App');
    if (!mounted) return;
    setState(() => _busyBatchIds.remove(batchId));
    if (err != null) {
      showToast(context, err, error: true);
    } else {
      showToast(context, '已取消预约，相关护照已释放。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final batches = widget.repository.scheduledVisitPassBatches;
    if (batches.isEmpty) return const SizedBox.shrink();

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFA7F3D0)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.schedule_rounded,
                    size: 18,
                    color: AppTheme.teal,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '待执行定时预约 · ${batches.length} 批',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          color: AppTheme.ink,
                        ),
                      ),
                      const Text(
                        '到点后由电脑 Visit Pass Worker 自动触发执行',
                        style: TextStyle(fontSize: 11, color: AppTheme.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...batches.asMap().entries.map((entry) {
              final idx = entry.key;
              final batch = entry.value;
              final batchId = batch['id']?.toString() ?? '';
              final scheduledAt =
                  DateTime.tryParse(batch['scheduled_for']?.toString() ?? '') ??
                  DateTime.now();
              final items = batch['items'] is List
                  ? (batch['items'] as List)
                        .whereType<Map>()
                        .map((e) => Map<String, dynamic>.from(e))
                        .toList(growable: false)
                  : const <Map<String, dynamic>>[];
              final totalCount =
                  int.tryParse(batch['total_count']?.toString() ?? '') ??
                  items.length;
              final isExpanded = _expandedBatchIds.contains(batchId);
              final isBusy = _busyBatchIds.contains(batchId);
              final visibleItems =
                  isExpanded ? items : items.take(4).toList(growable: false);

              return Container(
                margin: EdgeInsets.only(top: idx == 0 ? 0 : 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFA7F3D0)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.alarm_rounded,
                                size: 13,
                                color: Color(0xFF065F46),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                formatScheduleDateTime(scheduledAt),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF065F46),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          formatScheduleCountdown(scheduledAt),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.teal,
                          ),
                        ),
                        Text(
                          '· 共 $totalCount 本护照',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.muted,
                          ),
                        ),
                      ],
                    ),
                    if (visibleItems.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final item in visibleItems)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: AppTheme.line),
                              ),
                              child: Text(
                                '${item['full_name'] ?? '未知'} (${item['passport_number'] ?? '-'})',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.ink,
                                ),
                              ),
                            ),
                          if (items.length > 4)
                            InkWell(
                              onTap: () => setState(() {
                                if (isExpanded) {
                                  _expandedBatchIds.remove(batchId);
                                } else {
                                  _expandedBatchIds.add(batchId);
                                }
                              }),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 3,
                                ),
                                child: Text(
                                  isExpanded
                                      ? '收起'
                                      : '+ 展开全部 ${items.length} 人',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.teal,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: isBusy
                              ? null
                              : () => _handleReschedule(
                                    batchId,
                                    scheduledAt,
                                    totalCount,
                                  ),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                          ),
                          icon: const Icon(Icons.edit_calendar_outlined, size: 14),
                          label: const Text('修改时间', style: TextStyle(fontSize: 12)),
                        ),
                        OutlinedButton.icon(
                          onPressed: isBusy
                              ? null
                              : () => _handleRunNow(batchId, totalCount),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: AppTheme.teal,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                          ),
                          icon: const Icon(Icons.play_arrow_rounded, size: 15),
                          label: const Text('立即执行', style: TextStyle(fontSize: 12)),
                        ),
                        OutlinedButton.icon(
                          onPressed: isBusy
                              ? null
                              : () => _handleCancel(batchId, totalCount),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: AppTheme.danger,
                            side: BorderSide(
                              color: AppTheme.danger.withValues(alpha: 0.4),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                          ),
                          icon: const Icon(Icons.cancel_outlined, size: 14),
                          label: const Text('取消预约', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

class TaskRow extends StatelessWidget {
  const TaskRow({
    required this.task,
    required this.repository,
    this.onOpenCustomersWithSelection,
    super.key,
  });

  final AutomationTask task;
  final DemoRepository repository;
  final void Function(List<String> customerIds)? onOpenCustomersWithSelection;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 620;
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppTheme.line)),
          ),
          child: compact ? _buildCompact(context) : _buildWide(context),
        );
      },
    );
  }

  Widget _taskIcon() {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: taskTypeColor(task.type).withValues(alpha: .12),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(taskTypeIcon(task.type), color: taskTypeColor(task.type)),
    );
  }

  Widget _progress() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          value: task.progress,
          minHeight: 5,
          borderRadius: BorderRadius.circular(6),
          backgroundColor: AppTheme.line,
          color: taskStatusColor(task.status),
        ),
        const SizedBox(height: 5),
        Text(
          '${task.completedCount}/${task.totalCount} 完成 · ${task.successCount} 成功 · ${task.failedCount} 失败',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppTheme.muted, fontSize: 10),
        ),
      ],
    );
  }

  Widget _buildCompact(BuildContext context) {
    final needsIntervention = canOpenMdacHumanReview(task);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _taskIcon(),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    taskTypeLabel(task.type),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppTheme.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${task.totalCount} 位客户 · ${formatDateTime(task.createdAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                  ),
                  const SizedBox(height: 9),
                  _progress(),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                TaskStatusPill(status: task.status),
                if (task.status == TaskStatus.queued && task.scheduledFor != null) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: Text(
                      '预约 ${formatScheduleShort(task.scheduledFor!)}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF065F46),
                      ),
                    ),
                  ),
                ],
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (canCancelAutomationTask(task))
                      IconButton(
                        tooltip: task.status == TaskStatus.cancelled
                            ? '永久删除任务'
                            : '取消并删除任务',
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        onPressed: () =>
                            confirmCancelAutomationTask(context, task, repository),
                        icon: Icon(
                          task.status == TaskStatus.cancelled
                              ? Icons.delete_forever_outlined
                              : Icons.cancel_outlined,
                          size: 18,
                          color: AppTheme.danger,
                        ),
                      ),
                    IconButton(
                      tooltip: '查看详情',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      onPressed: () => showTaskDetail(
                        context,
                        task,
                        repository,
                        onOpenCustomersWithSelection:
                            onOpenCustomersWithSelection,
                      ),
                      icon: const Icon(
                        Icons.open_in_new_rounded,
                        size: 18,
                        color: AppTheme.muted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        if (needsIntervention ||
            task.canSplitTask ||
            (task.succeededCustomerIds.isNotEmpty &&
                onOpenCustomersWithSelection != null)) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (needsIntervention)
                FilledButton.tonalIcon(
                  onPressed: () => openTaskHumanIntervention(
                    context,
                    task,
                    repository,
                    onOpenCustomersWithSelection:
                        onOpenCustomersWithSelection,
                  ),
                  icon: const Icon(Icons.touch_app_outlined, size: 14),
                  label: Text(
                    task.status == TaskStatus.needsReview
                        ? '人工介入处理'
                        : '查看未成功项',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFECE6FA),
                    foregroundColor: const Color(0xFF6750A4),
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 10,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              if (task.failedCount > 0 || task.status == TaskStatus.needsReview)
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final err = await repository.requeueFailedAutomationItems(
                      task.id,
                      '当前用户',
                    );
                    if (context.mounted) {
                      if (err != null) {
                        showToast(context, err, error: true);
                      } else {
                        showToast(context, '已将失败项重新排队，Worker 将继续处理。');
                      }
                    }
                  },
                  icon: const Icon(Icons.refresh_rounded, size: 14),
                  label: Text(
                    task.failedCount > 0
                        ? '重试失败项 (${task.failedCount})'
                        : '重试未完成项',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFE8F5E9),
                    foregroundColor: const Color(0xFF2E7D32),
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 10,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              if (task.canSplitTask)
                FilledButton.tonalIcon(
                  onPressed: () => showTaskSplitDialog(
                    context,
                    task,
                    repository,
                    onOpenCustomersWithSelection:
                        onOpenCustomersWithSelection,
                  ),
                  icon: const Icon(Icons.call_split_rounded, size: 14),
                  label: Text(
                    '拆分未完成项 (${task.uncompletedCustomerIds.length})',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFFF7ED),
                    foregroundColor: const Color(0xFFC2410C),
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 10,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              if (task.succeededCustomerIds.isNotEmpty &&
                  onOpenCustomersWithSelection != null)
                OutlinedButton.icon(
                  onPressed: () => onOpenCustomersWithSelection!(
                    task.succeededCustomerIds,
                  ),
                  icon: const Icon(Icons.checklist_rounded, size: 14),
                  label: Text(
                    '选中成功客户 (${task.succeededCustomerIds.length})',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.teal,
                    side: const BorderSide(color: Color(0xFF99F6E4)),
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 10,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildWide(BuildContext context) {
    return Row(
      children: [
        _taskIcon(),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                taskTypeLabel(task.type),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppTheme.ink,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${task.id} · ${task.totalCount} 位客户 · ${formatDateTime(task.createdAt)}',
                style: const TextStyle(color: AppTheme.muted, fontSize: 11),
              ),
            ],
          ),
        ),
        SizedBox(width: 155, child: _progress()),
        const SizedBox(width: 18),
        SizedBox(width: 92, child: TaskStatusPill(status: task.status)),
        const SizedBox(width: 10),
        if (canOpenHumanIntervention(task)) ...[
          FilledButton.tonalIcon(
            onPressed: () => openTaskHumanIntervention(
              context,
              task,
              repository,
              onOpenCustomersWithSelection: onOpenCustomersWithSelection,
            ),
            icon: const Icon(Icons.touch_app_outlined, size: 16),
            label: const Text(
              '人工介入处理',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFECE6FA),
              foregroundColor: const Color(0xFF6750A4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              visualDensity: VisualDensity.compact,
            ),
          ),
          const SizedBox(width: 6),
        ],
        if (task.canSplitTask) ...[
          FilledButton.tonalIcon(
            onPressed: () => showTaskSplitDialog(
              context,
              task,
              repository,
              onOpenCustomersWithSelection: onOpenCustomersWithSelection,
            ),
            icon: const Icon(Icons.call_split_rounded, size: 15),
            label: Text(
              '拆分 (${task.uncompletedCustomerIds.length})',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFFF7ED),
              foregroundColor: const Color(0xFFC2410C),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              visualDensity: VisualDensity.compact,
            ),
          ),
          const SizedBox(width: 6),
        ],
        if (task.succeededCustomerIds.isNotEmpty &&
            onOpenCustomersWithSelection != null) ...[
          OutlinedButton.icon(
            onPressed: () => onOpenCustomersWithSelection!(
              task.succeededCustomerIds,
            ),
            icon: const Icon(Icons.checklist_rounded, size: 15),
            label: Text(
              '选成功项 (${task.succeededCustomerIds.length})',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.teal,
              side: const BorderSide(color: Color(0xFF99F6E4)),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              visualDensity: VisualDensity.compact,
            ),
          ),
          const SizedBox(width: 6),
        ],
        if (canCancelAutomationTask(task))
          IconButton(
            tooltip: task.status == TaskStatus.cancelled ? '永久删除任务' : '取消并删除任务',
            onPressed: () =>
                confirmCancelAutomationTask(context, task, repository),
            icon: Icon(
              task.status == TaskStatus.cancelled
                  ? Icons.delete_forever_outlined
                  : Icons.cancel_outlined,
              size: 18,
              color: AppTheme.danger,
            ),
          ),
        IconButton(
          tooltip: '查看详情',
          onPressed: () => showTaskDetail(
            context,
            task,
            repository,
            onOpenCustomersWithSelection: onOpenCustomersWithSelection,
          ),
          icon: const Icon(
            Icons.open_in_new_rounded,
            size: 18,
            color: AppTheme.muted,
          ),
        ),
      ],
    );
  }
}

class TaskMiniRow extends StatelessWidget {
  const TaskMiniRow({required this.task, super.key});
  final AutomationTask task;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: taskTypeColor(task.type).withValues(alpha: .12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              taskTypeIcon(task.type),
              size: 18,
              color: taskTypeColor(task.type),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  taskTypeLabel(task.type),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${task.completedCount}/${task.totalCount} 完成',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                ),
              ],
            ),
          ),
          TaskStatusPill(status: task.status),
        ],
      ),
    );
  }
}

class WorkerBanner extends StatelessWidget {
  const WorkerBanner({required this.repository, super.key});
  final DemoRepository repository;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppTheme.deep, Color(0xFF0A6267)],
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.computer_rounded, color: Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '办公室 Worker',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  repository.currentWorkerActivity,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .72),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const WorkerDot(light: true),
          const SizedBox(width: 8),
          const Text(
            'ONLINE',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 11,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class WorkerStatus extends StatelessWidget {
  const WorkerStatus({required this.repository, super.key});
  final DemoRepository repository;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const WorkerDot(),
          const SizedBox(width: 8),
          Text(
            repository.workerOnline ? 'Worker 在线' : 'Worker 离线',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: AppTheme.ink,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class IntegrationRow extends StatelessWidget {
  const IntegrationRow({
    required this.icon,
    required this.title,
    required this.status,
    required this.detail,
    super.key,
  });
  final IconData icon;
  final String title;
  final String status;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: const BoxDecoration(
              color: AppTheme.canvas,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: AppTheme.teal, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          Flexible(
            child: Text(
              status,
              textAlign: TextAlign.end,
              softWrap: true,
              style: const TextStyle(
                color: AppTheme.teal,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SettingRow extends StatelessWidget {
  const SettingRow({
    required this.icon,
    required this.title,
    required this.body,
    super.key,
  });
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: const BoxDecoration(
            color: AppTheme.mint,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: AppTheme.teal, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppTheme.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                body,
                style: const TextStyle(
                  color: AppTheme.muted,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar({required this.name, this.dark = false, super.key});
  final String name;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final initials = name.trim().isEmpty
        ? '?'
        : name
              .trim()
              .split(RegExp(r'\s+'))
              .map((part) => part[0])
              .take(2)
              .join()
              .toUpperCase();
    return CircleAvatar(
      radius: 18,
      backgroundColor: dark
          ? Colors.white.withValues(alpha: .16)
          : AppTheme.mint,
      child: Text(
        initials,
        style: TextStyle(
          color: dark ? Colors.white : AppTheme.teal,
          fontWeight: FontWeight.w800,
          fontSize: 11,
        ),
      ),
    );
  }
}

class BrandMark extends StatelessWidget {
  const BrandMark({this.inverted = false, super.key});
  final bool inverted;

  @override
  Widget build(BuildContext context) {
    final foreground = inverted ? Colors.white : AppTheme.deep;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: AppTheme.orange,
            borderRadius: BorderRadius.circular(11),
          ),
          child: const Icon(
            Icons.flight_rounded,
            color: AppTheme.deep,
            size: 19,
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'MDAC',
              style: TextStyle(
                color: foreground,
                fontWeight: FontWeight.w900,
                fontSize: 17,
                letterSpacing: 1.5,
              ),
            ),
            Text(
              'DESK',
              style: TextStyle(
                color: inverted ? Colors.white70 : AppTheme.muted,
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: 2.4,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class RailItem extends StatelessWidget {
  const RailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Material(
        color: selected
            ? Colors.white.withValues(alpha: .12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(13),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Icon(
                  icon,
                  color: selected ? AppTheme.orange : Colors.white70,
                  size: 19,
                ),
                const SizedBox(width: 12),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? Colors.white : Colors.white70,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class WorkerDot extends StatelessWidget {
  const WorkerDot({
    this.light = false,
    this.active = true,
    this.color,
    super.key,
  });
  final bool light;
  final bool active;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final dotColor = color ??
        (active
            ? (light ? const Color(0xFF8CE3B5) : const Color(0xFF35B778))
            : Colors.white38);
    return Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(
        color: dotColor,
        shape: BoxShape.circle,
        boxShadow: active
            ? [
                BoxShadow(
                  color: dotColor.withValues(alpha: .4),
                  blurRadius: 5,
                ),
              ]
            : null,
      ),
    );
  }
}

class ConfidenceBanner extends StatelessWidget {
  const ConfidenceBanner({required this.confidence, super.key});
  final double confidence;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: confidence < .9 ? const Color(0xFFFFF3CE) : AppTheme.mint,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Icon(
          confidence < .9
              ? Icons.warning_amber_rounded
              : Icons.check_circle_outline_rounded,
          color: confidence < .9 ? AppTheme.warning : AppTheme.teal,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            confidence < .9 ? '置信度偏低，请重点核对字段。' : '识别置信度良好，仍需人工确认后建档。',
            style: const TextStyle(fontSize: 12, color: AppTheme.ink),
          ),
        ),
        Text(
          '${(confidence * 100).round()}%',
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: AppTheme.ink,
          ),
        ),
      ],
    ),
  );
}

class ConfidencePill extends StatelessWidget {
  const ConfidencePill({required this.value, super.key});
  final double value;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(
      color: value < .9 ? const Color(0xFFFFF3CE) : AppTheme.mint,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      '${(value * 100).round()}%',
      style: TextStyle(
        color: value < .9 ? AppTheme.warning : AppTheme.teal,
        fontWeight: FontWeight.w800,
        fontSize: 11,
      ),
    ),
  );
}

class StatusPill extends StatelessWidget {
  const StatusPill({required this.status, super.key});
  final String status;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(
      color: statusColor(status),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      businessStatusLabel(status),
      style: TextStyle(
        color: statusTextColor(status),
        fontWeight: FontWeight.w800,
        fontSize: 10,
      ),
      overflow: TextOverflow.ellipsis,
    ),
  );
}

class TaskStatusPill extends StatelessWidget {
  const TaskStatusPill({required this.status, super.key});
  final TaskStatus status;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    decoration: BoxDecoration(
      color: taskStatusColor(status).withValues(alpha: .13),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      taskStatusLabel(status),
      style: TextStyle(
        color: taskStatusColor(status),
        fontWeight: FontWeight.w800,
        fontSize: 10,
      ),
    ),
  );
}

class StatusLegend extends StatelessWidget {
  const StatusLegend({required this.label, required this.color, super.key});
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: const TextStyle(
        fontWeight: FontWeight.w700,
        color: AppTheme.ink,
        fontSize: 11,
      ),
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.icon,
    required this.title,
    required this.body,
    super.key,
  });
  final IconData icon;
  final String title;
  final String body;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Icon(icon, color: AppTheme.muted, size: 34),
      const SizedBox(height: 10),
      Text(
        title,
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          color: AppTheme.ink,
        ),
      ),
      const SizedBox(height: 5),
      Text(body, style: const TextStyle(color: AppTheme.muted, fontSize: 12)),
    ],
  );
}

class DateField extends StatelessWidget {
  const DateField({
    required this.label,
    required this.value,
    required this.onTap,
    super.key,
  });
  final String label;
  final DateTime? value;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.calendar_today_outlined),
      ),
      child: Text(
        value == null ? '选择日期' : formatDate(value!),
        style: TextStyle(
          color: value == null ? AppTheme.muted : AppTheme.ink,
          fontWeight: value == null ? FontWeight.normal : FontWeight.w700,
        ),
      ),
    ),
  );
}

class LoginFeature extends StatelessWidget {
  const LoginFeature({
    required this.icon,
    required this.title,
    required this.caption,
    super.key,
  });
  final IconData icon;
  final String title;
  final String caption;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(
      children: [
        Icon(icon, color: AppTheme.orange, size: 21),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              caption,
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
          ],
        ),
      ],
    ),
  );
}

class MdacDateInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final limited = digits.length > 8 ? digits.substring(0, 8) : digits;
    final formatted = StringBuffer();
    for (var index = 0; index < limited.length; index++) {
      if (index == 2 || index == 4) formatted.write('/');
      formatted.write(limited[index]);
    }
    final text = formatted.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
      composing: TextRange.empty,
    );
  }
}

bool isMdacDate(String value) {
  final match = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(value);
  if (match == null) return false;
  final day = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final year = int.parse(match.group(3)!);
  final date = DateTime(year, month, day);
  return date.year == year && date.month == month && date.day == day;
}

bool isValidCustomerCreatedAt(DateTime value) {
  final utc = value.toUtc();
  final minimum = DateTime.utc(2000, 1, 1);
  final maximum = DateTime.now().toUtc().add(const Duration(days: 1));
  return !utc.isBefore(minimum) && !utc.isAfter(maximum);
}

Future<DateTime?> pickDate(BuildContext context, DateTime? initial) =>
    showDatePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 730)),
      initialDate: initial ?? DateTime.now(),
      helpText: '选择日期',
      cancelText: '取消',
      confirmText: '确定',
    );

Future<Map<String, String>?> showCustomerForm(
  BuildContext context, {
  Customer? customer,
}) async {
  final editing = customer != null;
  final controllers = <String, TextEditingController>{
    'fullName': TextEditingController(text: customer?.fullName ?? ''),
    'passportNumber': TextEditingController(
      text: customer?.passportNumber ?? '',
    ),
    'dateOfBirth': TextEditingController(text: customer?.dateOfBirth ?? ''),
    'placeOfBirth': TextEditingController(text: customer?.placeOfBirth ?? ''),
    'nationality': TextEditingController(text: customer?.nationality ?? ''),
    'passportExpiryDate': TextEditingController(
      text: customer?.passportExpiryDate ?? '',
    ),
    'pin': TextEditingController(text: customer?.pin ?? ''),
  };
  final formKey = GlobalKey<FormState>();
  String? selectedGender =
      customer?.gender.isNotEmpty == true &&
          customerGenderOptions.contains(customer!.gender)
      ? customer.gender
      : null;
  String selectedBusinessStatus =
      customer?.businessStatus != null &&
          customerBusinessStatusOptions.contains(customer!.businessStatus)
      ? customer.businessStatus
      : 'PENDING';

  TextFormField textField(
    String key, {
    required String label,
    String? hintText,
    TextInputType? keyboardType,
    bool allowEmpty = false,
  }) => TextFormField(
    controller: controllers[key],
    keyboardType: keyboardType,
    validator: (value) => !allowEmpty && (value == null || value.trim().isEmpty)
        ? '请输入$label'
        : null,
    decoration: InputDecoration(
      labelText: label,
      hintText: hintText,
      isDense: true,
    ),
  );

  TextFormField dateField(String key, String label) => TextFormField(
    controller: controllers[key],
    keyboardType: TextInputType.number,
    maxLength: 10,
    inputFormatters: [MdacDateInputFormatter()],
    validator: (value) =>
        isMdacDate(value?.trim() ?? '') ? null : '请输入有效日期，格式为 DD/MM/YYYY',
    decoration: InputDecoration(
      labelText: label,
      hintText: '输入 8 位数字，系统自动加入 / 符号',
      counterText: '',
      isDense: true,
    ),
  );

  final result = await showModalBottomSheet<Map<String, String>>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final bottomInset = MediaQuery.viewInsetsOf(sheetContext).bottom;
      return SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(22, 0, 22, 26 + bottomInset),
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    editing ? '编辑客户档案' : '手动录入护照',
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    editing ? '修改后会保留审计记录；业务状态可以手动调整。' : '所有字段会先校验，业务状态可以手动选择。',
                    style: const TextStyle(color: AppTheme.muted),
                  ),
                  const SizedBox(height: 18),
                  textField('fullName', label: '姓名'),
                  const SizedBox(height: 11),
                  textField('passportNumber', label: '护照号码'),
                  const SizedBox(height: 11),
                  dateField('dateOfBirth', '出生日期（DD/MM/YYYY）'),
                  const SizedBox(height: 11),
                  textField('placeOfBirth', label: '出生地点'),
                  const SizedBox(height: 11),
                  textField('nationality', label: '国籍代码'),
                  const SizedBox(height: 11),
                  DropdownButtonFormField<String>(
                    initialValue: selectedGender,
                    decoration: const InputDecoration(
                      labelText: '性别',
                      isDense: true,
                    ),
                    items: customerGenderOptions
                        .map(
                          (gender) => DropdownMenuItem(
                            value: gender,
                            child: Text(gender),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => selectedGender = value,
                    validator: (value) => value == null ? '请选择性别' : null,
                  ),
                  const SizedBox(height: 11),
                  dateField('passportExpiryDate', '护照有效期（DD/MM/YYYY）'),
                  const SizedBox(height: 11),
                  DropdownButtonFormField<String>(
                    initialValue: selectedBusinessStatus,
                    decoration: const InputDecoration(
                      labelText: '业务状态',
                      isDense: true,
                    ),
                    items: customerBusinessStatusOptions
                        .map(
                          (status) => DropdownMenuItem(
                            value: status,
                            child: Text(businessStatusLabel(status)),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) selectedBusinessStatus = value;
                    },
                  ),
                  const SizedBox(height: 11),
                  textField(
                    'pin',
                    label: 'Gmail PIN（可留空）',
                    hintText: '保留 PIN 中间空格，首尾空格会自动清除',
                    keyboardType: TextInputType.visiblePassword,
                    allowEmpty: true,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        child: const Text('取消'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () {
                          if (!formKey.currentState!.validate()) return;
                          Navigator.pop(sheetContext, {
                            for (final entry in controllers.entries)
                              entry.key: entry.value.text,
                            'gender': selectedGender ?? '',
                            'businessStatus': selectedBusinessStatus,
                          });
                        },
                        child: Text(editing ? '保存修改' : '创建客户'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
  // Flutter may still perform one final rebuild while the bottom-sheet
  // dismissal animation is completing. Dispose controllers only after that
  // route has fully left the tree, otherwise TextFormField can retain a
  // listener briefly and trigger framework deactivation assertions.
  await Future<void>.delayed(const Duration(milliseconds: 400));
  for (final controller in controllers.values) {
    controller.dispose();
  }
  return result;
}

Future<void> showCustomerDetail(
  BuildContext context,
  Customer customer, {
  DemoRepository? repository,
  VoidCallback? onEdit,
}) async {
  var currentCustomer = customer;
  var isRefreshing = false;
  var evidenceKey = UniqueKey();

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheetState) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 26),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Avatar(name: currentCustomer.fullName),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            currentCustomer.fullName,
                            style: Theme.of(sheetContext).textTheme.titleLarge,
                          ),
                          Text(
                            currentCustomer.passportNumber,
                            style: const TextStyle(color: AppTheme.muted),
                          ),
                        ],
                      ),
                    ),
                    StatusPill(status: currentCustomer.businessStatus),
                    const SizedBox(width: 6),
                    IconButton.outlined(
                      style: IconButton.styleFrom(
                        padding: const EdgeInsets.all(6),
                        minimumSize: const Size(36, 36),
                      ),
                      icon: isRefreshing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppTheme.teal,
                              ),
                            )
                          : const Icon(Icons.refresh_rounded, size: 18, color: AppTheme.teal),
                      tooltip: '刷新客户档案',
                      onPressed: isRefreshing
                          ? null
                          : () async {
                              setSheetState(() => isRefreshing = true);
                              try {
                                if (repository != null) {
                                  await repository.syncCustomersFromSupabase();
                                  final updated = repository.customers
                                      .where((c) => c.id == currentCustomer.id)
                                      .firstOrNull;
                                  if (updated != null) {
                                    currentCustomer = updated;
                                  }
                                }
                                evidenceKey = UniqueKey();
                                if (sheetContext.mounted) {
                                  ScaffoldMessenger.of(sheetContext).showSnackBar(
                                    const SnackBar(
                                      content: Text('已刷新客户档案及最新凭证'),
                                      duration: Duration(seconds: 1),
                                    ),
                                  );
                                }
                              } catch (e) {
                                if (sheetContext.mounted) {
                                  ScaffoldMessenger.of(sheetContext).showSnackBar(
                                    SnackBar(content: Text('刷新失败：$e')),
                                  );
                                }
                              } finally {
                                if (sheetContext.mounted) {
                                  setSheetState(() => isRefreshing = false);
                                }
                              }
                            },
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    DetailChip(label: '出生日期', value: currentCustomer.dateOfBirth),
                    DetailChip(label: '出生地点', value: currentCustomer.placeOfBirth),
                    DetailChip(label: '国籍', value: currentCustomer.nationality),
                    DetailChip(label: '性别', value: currentCustomer.gender),
                    DetailChip(
                      label: '护照有效期',
                      value: currentCustomer.passportExpiryDate,
                    ),
                    DetailChip(label: 'Gmail PIN', value: currentCustomer.pin ?? '未获取'),
                  ],
                ),
                if (currentCustomer.passportImagePath?.trim().isNotEmpty == true) ...[
                  const SizedBox(height: 18),
                  PassportDocumentCard(path: currentCustomer.passportImagePath!),
                ],
                if (SupabaseGateway.isConfigured &&
                    SupabaseGateway.currentUserId != null) ...[
                  const SizedBox(height: 18),
                  CustomerQueryEvidenceCard(
                    key: evidenceKey,
                    customerId: currentCustomer.id,
                    customerName: currentCustomer.fullName,
                  ),
                ],
                if (currentCustomer.lastSummary != null) ...[
                  const SizedBox(height: 18),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: AppTheme.canvas,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      currentCustomer.lastSummary!,
                      style: const TextStyle(color: AppTheme.muted, height: 1.4),
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Text(
                  '录入日期 ${formatDateTime(currentCustomer.createdAt)} · ${currentCustomer.createdBy}',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        final paths = await SupabaseGateway.fetchCustomerBundleEvidence(
                          currentCustomer.id,
                        );
                        final vpPath = paths.visitPassScreenshotPath?.trim() ?? '';
                        if (vpPath.isEmpty) {
                          if (sheetContext.mounted) {
                            ScaffoldMessenger.of(sheetContext).showSnackBar(
                              const SnackBar(content: Text('该客户暂无 Visit Pass 截图记录')),
                            );
                          }
                          return;
                        }
                        if (!sheetContext.mounted) return;
                        await downloadAndSaveEvidenceFile(
                          context: sheetContext,
                          storagePath: vpPath,
                          isPdf: vpPath.toLowerCase().endsWith('.pdf'),
                          customerName: currentCustomer.fullName,
                          evidenceType: 'VISIT_PASS_CHECK',
                        );
                      } catch (e) {
                        if (sheetContext.mounted) {
                          ScaffoldMessenger.of(sheetContext).showSnackBar(
                            SnackBar(content: Text('下载 Visit Pass 截图失败：$e')),
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.download_rounded),
                    label: const Text('单独下载 Visit Pass 截图'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        ScaffoldMessenger.of(sheetContext).showSnackBar(
                          const SnackBar(content: Text('正在合成并下载该客户档案 PDF...')),
                        );
                        final evidence = await CustomerBundleExporter.loadCustomerEvidence(
                          customerId: currentCustomer.id,
                          customerName: currentCustomer.fullName,
                          fallbackPassportImagePath: currentCustomer.passportImagePath,
                        );
                        final pdfBytes = await CustomerBundleExporter.generateCustomerPdf(evidence);
                        final fileName = CustomerBundleExporter.formatCustomerPdfName(currentCustomer.fullName);
                        final path = await FilePicker.platform.saveFile(
                          dialogTitle: '保存 $fileName',
                          fileName: fileName,
                          type: FileType.custom,
                          allowedExtensions: ['pdf'],
                          bytes: pdfBytes,
                        );
                        if (path != null && sheetContext.mounted) {
                          ScaffoldMessenger.of(sheetContext).showSnackBar(
                            SnackBar(content: Text('已导出档案：$fileName')),
                          );
                        }
                      } catch (e) {
                        if (sheetContext.mounted) {
                          ScaffoldMessenger.of(sheetContext).showSnackBar(
                            SnackBar(content: Text('导出档案失败：$e')),
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('导出完整档案 PDF (Visit Pass + 护照 + Registration)'),
                  ),
                ),
                if (onEdit != null) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        onEdit();
                      },
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('编辑档案'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class PassportDocumentCard extends StatefulWidget {
  const PassportDocumentCard({required this.path, super.key});

  final String path;

  @override
  State<PassportDocumentCard> createState() => _PassportDocumentCardState();
}

class _PassportDocumentCardState extends State<PassportDocumentCard> {
  Future<String>? _signedUrl;

  @override
  void initState() {
    super.initState();
    _prepareSignedUrl();
  }

  @override
  void didUpdateWidget(covariant PassportDocumentCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) _prepareSignedUrl();
  }

  void _prepareSignedUrl() {
    _signedUrl = SupabaseGateway.isConfigured && SupabaseGateway.client != null
        ? _createSignedUrl()
        : null;
  }

  Future<String> _createSignedUrl() =>
      SupabaseGateway.createSignedPassportImageUrl(widget.path);

  void _retry() {
    setState(_prepareSignedUrl);
  }

  @override
  Widget build(BuildContext context) {
    final isImage = isPassportImagePath(widget.path);
    if (!isImage) {
      return _card(
        icon: Icons.picture_as_pdf_outlined,
        title: '护照 PDF 已录入',
        body: '原始文件保存在私有 Storage；只要客户档案未删除即永久可查看。',
        child: const Text(
          'PDF 文件受权限保护，只要客户档案在存即可安全查看。',
          style: TextStyle(color: AppTheme.muted, fontSize: 12),
        ),
      );
    }

    return _card(
      icon: Icons.badge_outlined,
      title: '护照原图 · 低分辨率预览',
      body: '完整页面比例保留；客户档案在存期间永久可见。',
      child: _signedUrl == null
          ? _unavailableState()
          : FutureBuilder<String>(
              future: _signedUrl,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const SizedBox(
                    height: 280,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError || !snapshot.hasData) {
                  return SizedBox(
                    height: 180,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            '护照图片暂时无法加载',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            '请确认登录状态后重试。',
                            style: TextStyle(
                              color: AppTheme.muted,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _retry,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('重新加载'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                return ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ColoredBox(
                    color: Colors.white,
                    child: SizedBox(
                      width: double.infinity,
                      height: 300,
                      child: Image.network(
                        snapshot.data!,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.low,
                        cacheWidth: 900,
                        cacheHeight: 1200,
                        errorBuilder: (context, error, stackTrace) => Center(
                          child: TextButton.icon(
                            onPressed: _retry,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('图片加载失败，重试'),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _unavailableState() {
    return const SizedBox(
      height: 180,
      child: Center(
        child: Text(
          '护照图片暂时无法加载',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  Widget _card({
    required IconData icon,
    required String title,
    required String body,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.canvas,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: AppTheme.teal),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            body,
            style: const TextStyle(color: AppTheme.muted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

bool isPassportImagePath(String path) {
  final normalized = path.toLowerCase().split('?').first;
  return normalized.endsWith('.jpg') ||
      normalized.endsWith('.jpeg') ||
      normalized.endsWith('.png') ||
      normalized.endsWith('.webp');
}

class DetailChip extends StatelessWidget {
  const DetailChip({required this.label, required this.value, super.key});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
    decoration: BoxDecoration(
      color: AppTheme.canvas,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: AppTheme.muted, fontSize: 10),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: const TextStyle(
            color: AppTheme.ink,
            fontWeight: FontWeight.w800,
            fontSize: 12,
          ),
        ),
      ],
    ),
  );
}

String formatItemErrorReason(Map<String, dynamic> item) {
  final msg = item['error_message']?.toString() ?? '';
  final code = item['error_code']?.toString() ?? '';
  final regCheck = item['registration_check'] as Map<String, dynamic>?;
  final rawSummary = (regCheck?['raw_summary'] ?? item['raw_summary']) as Map<String, dynamic>?;
  final note = rawSummary?['note']?.toString() ?? '';
  final outcome = rawSummary?['outcome']?.toString() ?? '';

  if (msg.contains('Official Check Registration page did not become ready in time') ||
      msg.contains('Official Check Visit Pass page did not become ready in time') ||
      code == 'PAGE_TIMEOUT') {
    return '官方页面加载超时 (PAGE_TIMEOUT)';
  }
  if (note.isNotEmpty) return note;
  if (code == 'NO_MATCHING_RECORD' || msg == '未找到符合记录') return '未找到符合记录';
  if (code == 'NO_RECORD' || outcome == 'NO_RECORD') return '未找到符合记录';
  if (code == 'PIN_INVALID' || outcome == 'PIN_INVALID') return 'PIN 码无效，请核对';
  if (code == 'DATE_MISMATCH' || outcome == 'DATE_MISMATCH') return '查到记录但出入境日期不一致';
  if (code == 'SLIDER_SOLVER_FAILED') return '官方滑块拼图验证未通过';
  if (code == 'RESULT_UNKNOWN' || outcome == 'NEEDS_REVIEW') return '查询超时未识别明确状态，建议人工核验';
  if (msg.isNotEmpty) return msg;
  if (code.isNotEmpty) return code;
  return '';
}

Future<void> showTaskSplitDialog(
  BuildContext context,
  AutomationTask task,
  DemoRepository repository, {
  void Function(List<String> customerIds)? onOpenCustomersWithSelection,
}) async {
  final uncompletedIds = task.uncompletedCustomerIds.toSet();
  final succeededIds = task.succeededCustomerIds.toSet();

  final customerList = <({
    Customer? customer,
    String id,
    String name,
    String passport,
    String status,
    String errorReason,
  })>[];

  if (task.items.isNotEmpty) {
    for (final item in task.items) {
      final cid = item['customer_id']?.toString() ?? '';
      final cust = repository.findCustomer(cid);
      final snapshot = (item['customer_snapshot'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{};
      final name = cust?.fullName ?? snapshot['full_name']?.toString() ?? '未知姓名';
      final passport =
          cust?.passportNumber ?? snapshot['passport_number']?.toString() ?? '未知护照';
      final status = item['status']?.toString() ?? 'QUEUED';
      final err = formatItemErrorReason(item);
      customerList.add((
        customer: cust,
        id: cid,
        name: name,
        passport: passport,
        status: status,
        errorReason: err,
      ));
    }
  } else {
    for (final cid in task.customerIds) {
      final cust = repository.findCustomer(cid);
      customerList.add((
        customer: cust,
        id: cid,
        name: cust?.fullName ?? '未知姓名',
        passport: cust?.passportNumber ?? '未知护照',
        status: 'UNKNOWN',
        errorReason: '',
      ));
    }
  }

  final selectedIds = <String>{
    if (uncompletedIds.isNotEmpty)
      ...uncompletedIds
    else if (customerList.isNotEmpty)
      customerList.first.id,
  };

  final nameController = TextEditingController(
    text: '【待处理】${taskTypeLabel(task.type)}',
  );

  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dlgCtx) => StatefulBuilder(
      builder: (dlgCtx, setDlgState) => AlertDialog(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.call_split_rounded,
                color: Color(0xFFC2410C),
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '拆分批次客户 · ${taskTypeLabel(task.type)}',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '原批次共 ${task.totalCount} 位客户：${task.successCount} 成功 · ${task.uncompletedCustomerIds.length} 未完成',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.muted,
                      fontWeight: FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (uncompletedIds.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFBFDBFE)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 16,
                              color: Color(0xFF2563EB),
                            ),
                            SizedBox(width: 6),
                            Text(
                              '推荐：将未完成客户一键拆分为新批次',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: Color(0xFF1D4ED8),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '拆分后，原批次将保留 ${task.successCount} 位已成功客户并自动标记为「100% 已完成」，成功客户可立即进行下一步操作；未完成的 ${uncompletedIds.length} 位客户将进入新批次独立重试。',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF1E40AF),
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton.icon(
                            onPressed: () {
                              setDlgState(() {
                                selectedIds.clear();
                                selectedIds.addAll(uncompletedIds);
                                if (!nameController.text.contains('待处理')) {
                                  nameController.text =
                                      '【待处理】${taskTypeLabel(task.type)}';
                                }
                              });
                            },
                            icon: const Icon(Icons.flash_on_rounded, size: 14),
                            label: Text('一键选中全部 ${uncompletedIds.length} 位未完成客户'),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              visualDensity: VisualDensity.compact,
                              textStyle: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '选择要拆分到新批次的客户 (${selectedIds.length}/${customerList.length})：',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    Wrap(
                      spacing: 4,
                      children: [
                        if (uncompletedIds.isNotEmpty)
                          TextButton(
                            onPressed: () => setDlgState(() {
                              selectedIds.clear();
                              selectedIds.addAll(uncompletedIds);
                            }),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                            ),
                            child: const Text('仅未完成', style: TextStyle(fontSize: 12)),
                          ),
                        if (succeededIds.isNotEmpty)
                          TextButton(
                            onPressed: () => setDlgState(() {
                              selectedIds.clear();
                              selectedIds.addAll(succeededIds);
                            }),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                            ),
                            child: const Text('仅成功项', style: TextStyle(fontSize: 12)),
                          ),
                        TextButton(
                          onPressed: () => setDlgState(() => selectedIds.clear()),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                          ),
                          child: const Text('清空', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  constraints: const BoxConstraints(maxHeight: 240),
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                    borderRadius: BorderRadius.circular(8),
                    color: Colors.white,
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: customerList.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: AppTheme.line),
                    itemBuilder: (context, index) {
                      final item = customerList[index];
                      final isChecked = selectedIds.contains(item.id);
                      final isSucceeded = item.status == 'SUCCEEDED';
                      final isNeedsReview = item.status == 'NEEDS_REVIEW';
                      final isFailed = item.status == 'FAILED';

                      return CheckboxListTile(
                        value: isChecked,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.name,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isSucceeded
                                    ? const Color(0xFFE8F5E9)
                                    : isNeedsReview
                                        ? const Color(0xFFECE6FA)
                                        : isFailed
                                            ? const Color(0xFFFFEBEE)
                                            : const Color(0xFFE3F2FD),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                isSucceeded
                                    ? '成功'
                                    : isNeedsReview
                                        ? '待核验'
                                        : isFailed
                                            ? '失败'
                                            : item.status,
                                style: TextStyle(
                                  color: isSucceeded
                                      ? const Color(0xFF2E7D32)
                                      : isNeedsReview
                                          ? const Color(0xFF6750A4)
                                          : isFailed
                                              ? const Color(0xFFC62828)
                                              : const Color(0xFF1565C0),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '护照: ${item.passport}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppTheme.muted,
                              ),
                            ),
                            if (item.errorReason.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                item.errorReason,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: isNeedsReview
                                      ? const Color(0xFF6750A4)
                                      : AppTheme.danger,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ],
                        ),
                        onChanged: (val) {
                          setDlgState(() {
                            if (val == true) {
                              selectedIds.add(item.id);
                            } else {
                              selectedIds.remove(item.id);
                            }
                          });
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  '新批次名称：',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.muted,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(
                    hintText: '输入新批次名称',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.clear, size: 16),
                      onPressed: () => nameController.clear(),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: Color(0xFF16A34A),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          selectedIds.length == customerList.length
                              ? '确认后，原批次的全部 ${selectedIds.length} 位客户将转移至新批次。'
                              : '确认后，选中的 ${selectedIds.length} 位客户将移入新批次【${nameController.text.trim().isEmpty ? "1" : nameController.text.trim()}】，原批次保留剩余 ${customerList.length - selectedIds.length} 位客户并自动重算完成状态。',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF15803D),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx, false),
            child: const Text('取消'),
          ),
          FilledButton.icon(
            onPressed: selectedIds.isEmpty
                ? null
                : () => Navigator.pop(dlgCtx, true),
            icon: const Icon(Icons.call_split_rounded, size: 16),
            label: Text('确认拆分 (${selectedIds.length} 位)'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFC2410C),
            ),
          ),
        ],
      ),
    ),
  );

  final finalBatchName =
      nameController.text.trim().isEmpty ? '1' : nameController.text.trim();
  nameController.dispose();

  if (confirmed != true || !context.mounted) return;

  final splitCustomerIds = selectedIds.toList();
  final result = await repository.splitCustomersFromBatch(
    sourceBatchId: task.id,
    customerIds: splitCustomerIds,
    newBatchName: finalBatchName,
    actor: '当前用户',
  );

  if (!context.mounted) return;

  if (result.error != null) {
    showToast(context, result.error!, error: true);
    return;
  }

  showToast(context, '已成功拆分 ${splitCustomerIds.length} 位客户至新批次“$finalBatchName”！');

  final remainingSuccessIds = task.succeededCustomerIds
      .where((id) => !splitCustomerIds.contains(id))
      .toList();
  if (remainingSuccessIds.isNotEmpty && onOpenCustomersWithSelection != null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '原批次已自动更新为已完成（共 ${remainingSuccessIds.length} 位成功客户）',
        ),
        action: SnackBarAction(
          label: '前往客户档案并勾选',
          onPressed: () {
            onOpenCustomersWithSelection(remainingSuccessIds);
          },
        ),
        duration: const Duration(seconds: 8),
      ),
    );
  }
}

Future<void> showTaskDetail(
  BuildContext context,
  AutomationTask task,
  DemoRepository repository, {
  void Function(List<String> customerIds)? onOpenCustomersWithSelection,
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _TaskDetailDialog(
      task: task,
      repository: repository,
      onOpenCustomersWithSelection: onOpenCustomersWithSelection,
    ),
  );
}

class _TaskDetailDialog extends StatefulWidget {
  const _TaskDetailDialog({
    required this.task,
    required this.repository,
    this.onOpenCustomersWithSelection,
  });

  final AutomationTask task;
  final DemoRepository repository;
  final void Function(List<String> customerIds)? onOpenCustomersWithSelection;

  @override
  State<_TaskDetailDialog> createState() => _TaskDetailDialogState();
}

class _TaskDetailDialogState extends State<_TaskDetailDialog> {
  late AutomationTask task;
  bool _loadingItems = false;

  @override
  void initState() {
    super.initState();
    task = widget.task;
    if (task.items.isEmpty && widget.repository.remoteMode) {
      _loadingItems = true;
      widget.repository.loadTaskDetailOnDemand(widget.task).then((enriched) {
        if (mounted) {
          setState(() {
            task = enriched;
            _loadingItems = false;
          });
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dialogContext = context;
    final repository = widget.repository;
    final onOpenCustomersWithSelection = widget.onOpenCustomersWithSelection;

    return AlertDialog(
      title: Row(
        children: [
          Icon(taskTypeIcon(task.type), color: taskTypeColor(task.type)),
          const SizedBox(width: 10),
          Expanded(child: Text(taskTypeLabel(task.type))),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                task.id,
                style: const TextStyle(color: AppTheme.muted, fontSize: 11),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('批次状态', style: TextStyle(color: AppTheme.muted)),
                  TaskStatusPill(status: task.status),
                ],
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: task.progress,
                minHeight: 7,
                borderRadius: BorderRadius.circular(8),
                color: taskStatusColor(task.status),
              ),
              const SizedBox(height: 10),
              Text(
                '${task.completedCount}/${task.totalCount} 完成 · ${task.successCount} 成功'
                '${task.needsReviewCount > 0 ? ' · ${task.needsReviewCount} 待人工核验' : ''}'
                ' · ${task.failedCount} 失败',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              if (task.note.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.canvas,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    task.note,
                    style: const TextStyle(color: AppTheme.muted, fontSize: 12, height: 1.4),
                  ),
                ),
              ],
              if (task.entryDate != null && task.exitDate != null) ...[
                const SizedBox(height: 12),
                Text(
                  '日期快照：${formatDate(task.entryDate!)} → ${formatDate(task.exitDate!)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                    fontSize: 12,
                  ),
                ),
              ],
              if (_loadingItems)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Column(
                      children: [
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(height: 10),
                        Text(
                          '正在按需加载该批次客户明细与结果...',
                          style: TextStyle(color: AppTheme.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                )
              else if (task.items.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  '客户明细清单 (${task.items.length} 位)',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
                const SizedBox(height: 10),
                ...task.items.map((item) {
                  final customerId = item['customer_id']?.toString() ?? '';
                  final customer = repository.findCustomer(customerId);
                  final snapshot = (item['customer_snapshot'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
                  final name = customer?.fullName ?? snapshot['full_name']?.toString() ?? '未知姓名';
                  final passport = customer?.passportNumber ?? snapshot['passport_number']?.toString() ?? '未知护照';
                  final statusStr = item['status']?.toString() ?? 'QUEUED';
                  final errorReason = formatItemErrorReason(item);
                  final isSucceeded = statusStr == 'SUCCEEDED';
                  final isNeedsReview = statusStr == 'NEEDS_REVIEW';
                  final isFailed = statusStr == 'FAILED';
                  final screenshotPath = item['visit_pass_check']?['screenshot_path']?.toString() ??
                      item['registration_check']?['screenshot_path']?.toString() ??
                      item['screenshot_path']?.toString() ?? '';
                  final hasEvidence = screenshotPath.isNotEmpty;
                  final canHumanReview = (task.type == TaskType.registrationCheck || task.type == TaskType.visitPassCheck) &&
                      (isNeedsReview || isFailed || !isSucceeded);

                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isNeedsReview
                          ? const Color(0xFFFBF8FF)
                          : isFailed
                              ? const Color(0xFFFFF5F5)
                              : isSucceeded
                                  ? const Color(0xFFF4FBF7)
                                  : AppTheme.canvas,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isNeedsReview
                            ? const Color(0xFFD0BCFF)
                            : isFailed
                                ? const Color(0xFFFFCDD2)
                                : isSucceeded
                                    ? const Color(0xFFC8E6C9)
                                    : AppTheme.line,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Avatar(name: name),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                  ),
                                  Text(
                                    passport,
                                    style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: isSucceeded
                                    ? const Color(0xFFE8F5E9)
                                    : isNeedsReview
                                        ? const Color(0xFFECE6FA)
                                        : isFailed
                                            ? const Color(0xFFFFEBEE)
                                            : const Color(0xFFE3F2FD),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                isSucceeded
                                    ? '成功'
                                    : isNeedsReview
                                        ? '待人工核验'
                                        : isFailed
                                            ? '失败'
                                            : '处理中',
                                style: TextStyle(
                                  color: isSucceeded
                                      ? const Color(0xFF2E7D32)
                                      : isNeedsReview
                                          ? const Color(0xFF6750A4)
                                          : isFailed
                                              ? const Color(0xFFC62828)
                                              : const Color(0xFF1565C0),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (errorReason.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                isNeedsReview ? Icons.help_outline_rounded : Icons.error_outline_rounded,
                                size: 14,
                                color: isNeedsReview ? const Color(0xFF7C4DFF) : AppTheme.danger,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  errorReason,
                                  style: TextStyle(
                                    color: isNeedsReview ? const Color(0xFF6750A4) : AppTheme.danger,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (hasEvidence || canHumanReview) ...[
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (hasEvidence) ...[
                                Builder(
                                  builder: (context) {
                                    final rawSummary = item['raw_summary'];
                                    final isPdf = screenshotPath.toLowerCase().endsWith('.pdf') ||
                                        (rawSummary is Map && rawSummary['evidence_type'] == 'PDF');
                                    return FilledButton.tonalIcon(
                                      onPressed: () async {
                                        try {
                                          final url = await SupabaseGateway.createSignedPassportImageUrl(screenshotPath);
                                          if (!context.mounted) return;
                                          await Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) => PrivateEvidencePreviewPage(
                                                url: url,
                                                storagePath: screenshotPath,
                                                customerName: name,
                                                isPdf: isPdf,
                                                title: isPdf ? '$name 官方 MDAC PDF' : '$name 查询截图',
                                              ),
                                            ),
                                          );
                                        } catch (e) {
                                          if (context.mounted) showToast(context, '凭证加载失败：$e', error: true);
                                        }
                                      },
                                      icon: Icon(isPdf ? Icons.picture_as_pdf_rounded : Icons.image_outlined, size: 14),
                                      label: Text(isPdf ? '查看官方 PDF' : '查看截图', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: isPdf ? const Color(0xFFE8F5E9) : const Color(0xFFF1F3F4),
                                        foregroundColor: isPdf ? const Color(0xFF1B5E20) : const Color(0xFF3C4043),
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                    );
                                  },
                                ),
                              ],
                              if (canHumanReview) ...[
                                if (hasEvidence) const SizedBox(width: 6),
                                FilledButton.tonalIcon(
                                  onPressed: () async {
                                    final pin = customer?.pin ?? '';
                                    if (pin.isEmpty) {
                                      showToast(context, '$name 尚未获取 PIN，无法人工核验。', error: true);
                                      return;
                                    }
                                    await Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => HumanQueryReviewPage(
                                          kind: task.type == TaskType.visitPassCheck
                                              ? HumanQueryKind.visitPass
                                              : HumanQueryKind.registration,
                                          customerId: customer?.id ?? customerId,
                                          customerName: name,
                                          passportNumber: passport,
                                          nationality: customer?.nationality ?? snapshot['nationality']?.toString() ?? 'CHN',
                                          pin: pin,
                                          email: repository.mdacSettings?.mdacEmail ?? '',
                                          regionCode: repository.mdacSettings?.regionCode ?? '',
                                          mobile: repository.mdacSettings?.mdacPhone ?? '',
                                        ),
                                      ),
                                    );
                                    await repository.syncAutomationTasksFromSupabase();
                                    await repository.syncCustomersFromSupabase();
                                    await repository.syncMdacBatchMembershipsFromSupabase();
                                  },
                                  icon: const Icon(Icons.touch_app_rounded, size: 14),
                                  label: const Text('人工核验 / 滑块', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFFECE6FA),
                                    foregroundColor: const Color(0xFF6750A4),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (task.type == TaskType.mdacRegistration && task.status != TaskStatus.queued)
          FilledButton.icon(
            onPressed: () async {
              await openMdacHumanReview(context, task, repository);
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            icon: const Icon(Icons.touch_app_outlined),
            label: Text(
              canOpenHumanIntervention(task) ? '人工介入处理 / 查看待审核项' : '查看批次填报详情',
            ),
          ),
        if ((task.type == TaskType.registrationCheck || task.type == TaskType.visitPassCheck) &&
            (task.status == TaskStatus.needsReview || task.status == TaskStatus.failed || task.failedCount > 0)) ...[
          FilledButton.tonalIcon(
            onPressed: () async {
              final error = await repository.requeueFailedAutomationItems(task.id, '当前用户');
              if (!dialogContext.mounted) return;
              Navigator.pop(dialogContext);
              if (error != null) {
                showToast(context, error, error: true);
              } else {
                showToast(context, '已将失败客户重新排队，Worker 将继续处理。');
              }
            },
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: Text(task.failedCount > 0 ? '仅重试失败项 (${task.failedCount})' : '仅重试未完成项'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE8F5E9),
              foregroundColor: const Color(0xFF2E7D32),
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: () async {
              final error = await repository.requeueAutomationTask(task.id, '当前用户');
              if (!dialogContext.mounted) return;
              Navigator.pop(dialogContext);
              if (error != null) {
                showToast(context, error, error: true);
              } else {
                showToast(context, '批次已重新排队，本地 Worker 将自动重试。');
              }
            },
            icon: const Icon(Icons.replay_rounded, size: 16),
            label: const Text('全部重新排队'),
          ),
        ],
        if (task.canSplitTask)
          FilledButton.tonalIcon(
            onPressed: () async {
              Navigator.pop(dialogContext);
              await showTaskSplitDialog(
                context,
                task,
                repository,
                onOpenCustomersWithSelection: onOpenCustomersWithSelection,
              );
            },
            icon: const Icon(Icons.call_split_rounded, size: 16),
            label: Text('拆分未完成项 (${task.uncompletedCustomerIds.length})'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFFF7ED),
              foregroundColor: const Color(0xFFC2410C),
            ),
          ),
        if (task.succeededCustomerIds.isNotEmpty &&
            onOpenCustomersWithSelection != null)
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext);
              onOpenCustomersWithSelection(task.succeededCustomerIds);
            },
            icon: const Icon(Icons.checklist_rounded, size: 16),
            label: Text('选中成功客户前往档案 (${task.succeededCustomerIds.length})'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.teal,
              side: const BorderSide(color: Color(0xFF99F6E4)),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

void showToast(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      backgroundColor: error ? AppTheme.danger : AppTheme.deep,
      content: Text(message),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

String fieldLabel(String key) {
  const labels = {
    'fullName': '姓名',
    'passportNumber': '护照号码',
    'dateOfBirth': '出生日期',
    'placeOfBirth': '出生地点',
    'nationality': '国籍',
    'gender': '性别',
    'passportExpiryDate': '护照过期日期',
    'businessStatus': '业务状态',
  };
  return labels[key] ?? key;
}

String roleLabel(UserRole role) =>
    role == UserRole.owner ? 'OWNER' : 'OPERATOR';

String businessStatusLabel(String value) {
  const labels = {
    'PENDING': '待处理',
    'MDAC_REGISTERING': '注册中',
    'MDAC_REGISTERED': '已注册',
    'PIN_PENDING': 'PIN 待获取',
    'PIN_RECEIVED': '已收 PIN',
    'REGISTRATION_CHECKED': 'Registration 已查',
    'VISIT_PASS_CHECKED': 'Visit Pass 已查',
    'VISIT_PASS_NOT_FOUND': '未出',
    'ACTION_REQUIRED': '需关注',
    'ARCHIVED': '已归档',
  };
  return labels[value] ?? value;
}

Color statusColor(String value) {
  if (value == 'MDAC_REGISTERED' ||
      value == 'PIN_RECEIVED' ||
      value == 'REGISTRATION_CHECKED' ||
      value == 'VISIT_PASS_CHECKED') {
    return AppTheme.mint;
  }
  if (value == 'VISIT_PASS_NOT_FOUND' || value == 'ARCHIVED') {
    return const Color(0xFFF1F5F9);
  }
  if (value == 'ACTION_REQUIRED') {
    return const Color(0xFFFFE2E0);
  }
  if (value == 'MDAC_REGISTERING') {
    return const Color(0xFFFFEBD8);
  }
  return const Color(0xFFE0EDF8);
}

Color statusTextColor(String value) {
  if (value == 'ACTION_REQUIRED') return AppTheme.danger;
  if (value == 'VISIT_PASS_NOT_FOUND' || value == 'ARCHIVED') {
    return const Color(0xFF64748B);
  }
  return AppTheme.ink;
}

String taskTypeLabel(TaskType type) {
  switch (type) {
    case TaskType.mdacRegistration:
      return 'MDAC 批量注册';
    case TaskType.gmailPin:
      return 'Gmail PIN 获取';
    case TaskType.registrationCheck:
      return 'Check Registration';
    case TaskType.visitPassCheck:
      return 'Check Visit Pass';
  }
}

IconData taskTypeIcon(TaskType type) {
  switch (type) {
    case TaskType.mdacRegistration:
      return Icons.flight_takeoff_rounded;
    case TaskType.gmailPin:
      return Icons.mark_email_read_outlined;
    case TaskType.registrationCheck:
      return Icons.manage_search_rounded;
    case TaskType.visitPassCheck:
      return Icons.badge_outlined;
  }
}

Color taskTypeColor(TaskType type) {
  switch (type) {
    case TaskType.mdacRegistration:
      return AppTheme.orange;
    case TaskType.gmailPin:
      return const Color(0xFF6B78D6);
    case TaskType.registrationCheck:
      return AppTheme.teal;
    case TaskType.visitPassCheck:
      return const Color(0xFF6D8EAC);
  }
}

String taskStatusLabel(TaskStatus status) {
  switch (status) {
    case TaskStatus.queued:
      return '排队中';
    case TaskStatus.running:
      return '执行中';
    case TaskStatus.succeeded:
      return '已完成';
    case TaskStatus.partialSuccess:
      return '部分成功';
    case TaskStatus.failed:
      return '失败';
    case TaskStatus.cancelled:
      return '已取消';
    case TaskStatus.needsReview:
      return '待确认';
  }
}

Color taskStatusColor(TaskStatus status) {
  switch (status) {
    case TaskStatus.queued:
      return const Color(0xFF5D85AD);
    case TaskStatus.running:
      return AppTheme.orange;
    case TaskStatus.succeeded:
      return AppTheme.teal;
    case TaskStatus.partialSuccess:
      return AppTheme.warning;
    case TaskStatus.failed:
    case TaskStatus.cancelled:
      return AppTheme.danger;
    case TaskStatus.needsReview:
      return const Color(0xFF7B67AF);
  }
}

String formatDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

String formatShortDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}';

String formatDateTime(DateTime date) =>
    '${formatDate(date)} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
