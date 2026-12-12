import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/settlement_models.dart';
import '../services/gemini_receipt_service.dart';
import '../services/receipt_storage_service.dart';
import '../services/settlement_draft_store.dart';
import '../theme/app_theme.dart';
import 'participant_input_screen.dart';
import 'receipt_edit_screen.dart';
import 'receipt_list_screen.dart';
import 'receipt_manual_entry_screen.dart';

/// 영수증 화면 하단의 Gemini 전송 안내. 단어 중간에서 줄이 끊기지 않도록
/// 줄바꿈 위치를 직접 정한다.
const geminiNoticeText =
    '영수증 텍스트 인식을 위해 이미지 데이터가\nGoogle Gemini API로 전송됩니다.';

/// 영수증 이미지를 선택해 Gemini로 분석을 요청하는 시작 화면.
class ReceiptUploadScreen extends StatefulWidget {
  const ReceiptUploadScreen({
    super.key,
    required this.service,
    required this.storage,
    this.meeting,
    this.draftStore,
  });

  final GeminiReceiptService service;
  final ReceiptStorageService storage;

  /// 정산 중 작성 값을 임시 저장할 곳. 모임 정산은 Firestore, 영수증만으로
  /// 하는 정산은 폰 파일. null이면 임시 저장하지 않는다(테스트 등).
  final SettlementDraftStore? draftStore;

  /// 모임방에서 들어왔으면 그 모임 기록. 영수증 확인 후 참여자 입력
  /// 화면에 그대로 채워 넣는다.
  final MeetingContext? meeting;

  @override
  State<ReceiptUploadScreen> createState() => _ReceiptUploadScreenState();
}

class _ReceiptUploadScreenState extends State<ReceiptUploadScreen> {
  final _picker = ImagePicker();
  bool _isAnalyzing = false;
  String? _errorMessage;

  /// 이어서 할 수 있는 작성 중 값.
  ReceiptDraft? _receiptDraft;
  ParticipantInputDraft? _participantDraft;

  bool get _hasDraft =>
      (_participantDraft?.participants.isNotEmpty ?? false) ||
      (_receiptDraft?.rows.isNotEmpty ?? false);

  @override
  void initState() {
    super.initState();
    _loadDrafts();
  }

  Future<void> _loadDrafts() async {
    final store = widget.draftStore;
    if (store == null) return;
    try {
      final drafts = await store.load();
      if (!mounted) return;
      setState(() {
        _receiptDraft = drafts.receipt;
        _participantDraft = drafts.participantInput;
      });
    } catch (_) {
      // 임시 저장값을 못 불러와도 새로 시작할 수 있다.
    }
  }

  Future<void> _startOver() async {
    await widget.draftStore?.clear();
    if (!mounted) return;
    setState(() {
      _receiptDraft = null;
      _participantDraft = null;
    });
  }

  /// 작성 중이던 단계로 바로 돌아간다. 참여자 입력까지 갔으면 그 화면을,
  /// 아니면 영수증 확인(직접 입력) 화면을 저장된 값으로 연다. 어느 쪽이든
  /// 참여자 입력에서 뒤로 가면 영수증 단계가 작성하던 값으로 다시 열린다.
  Future<void> _resume() async {
    final receiptDraft = _receiptDraft;
    final participantDraft = _participantDraft;
    _latestReceiptDraft = receiptDraft;
    final manual = receiptDraft?.isManual ?? false;
    if (participantDraft != null && participantDraft.participants.isNotEmpty) {
      await _runSettlementSteps(
        participantDraft.workingSet,
        manual: manual,
        restored: participantDraft,
        alreadyArchived: true,
      );
      return;
    }
    if (receiptDraft == null) return;
    final workingSet = await _openReceiptStep(manual: manual, draft: receiptDraft);
    if (workingSet == null || !mounted) {
      await _loadDrafts();
      return;
    }
    await _runSettlementSteps(workingSet, manual: manual);
  }

  /// 영수증 단계(STEP 1) 화면이 마지막으로 알려 준 작성 값.
  ReceiptDraft? _latestReceiptDraft;

  void _onReceiptDraftChanged(ReceiptDraft draft) {
    _latestReceiptDraft = draft;
    widget.draftStore?.saveReceipt(draft);
  }

  /// 영수증 단계(STEP 1)를 연다. [draft]가 있으면 그 값으로 채운다.
  /// 확정하면 그 영수증, 뒤로 가면 null.
  Future<ReceiptWorkingSet?> _openReceiptStep({
    required bool manual,
    ReceiptAnalysis? analysis,
    ReceiptDraft? draft,
  }) {
    return Navigator.of(context).push<ReceiptWorkingSet>(
      MaterialPageRoute(
        builder: (context) => manual
            ? ReceiptManualEntryScreen(
                draft: draft,
                onDraftChanged: _onReceiptDraftChanged,
              )
            : ReceiptEditScreen(
                analysis: analysis ?? const ReceiptAnalysis(items: []),
                draft: draft,
                onDraftChanged: _onReceiptDraftChanged,
              ),
      ),
    );
  }

  /// 확정한 영수증으로 참여자 입력(STEP 2)을 연다. STEP 2에서 뒤로 오면
  /// 영수증 단계(STEP 1)를 작성하던 값 그대로 다시 열고, 다시 확정하면
  /// 참여자 입력도 하던 값 그대로 다시 연다. 정산을 완료해 이 화면까지
  /// 닫히면 끝난다.
  Future<void> _runSettlementSteps(
    ReceiptWorkingSet workingSet, {
    required bool manual,
    ReceiptAnalysis? analysis,
    ParticipantInputDraft? restored,
    Uint8List? imageBytes,
    String? mimeType,
    bool alreadyArchived = false,
  }) async {
    final recorder = _RecordingDraftStore(widget.draftStore);
    var current = workingSet;
    var participantDraft = restored;
    String? archivedId;
    var archived = alreadyArchived;

    while (mounted) {
      if (!archived) {
        // 영수증을 고쳐서 다시 확정했으면 보관함의 이전 저장본을 바꾼다.
        final previousId = archivedId;
        if (previousId != null) {
          try {
            await widget.storage.delete(previousId);
          } catch (_) {
            // 이전 저장본을 못 지워도 정산은 계속한다.
          }
        }
        archivedId = await _archive(
          current,
          imageBytes: imageBytes,
          mimeType: mimeType,
        );
        archived = true;
      }
      if (!mounted) return;

      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => ParticipantInputScreen.forMeeting(
            workingSet: current,
            meeting: widget.meeting,
            draftStore: recorder,
            restoredDraft: participantDraft,
          ),
        ),
      );
      // 정산 완료로 이 화면까지 닫혔으면 끝.
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;

      // 참여자 입력에서 뒤로 왔다. 영수증 단계를 작성하던 값으로 다시 연다.
      // 작성 값이 없거나 비어 있으면(다른 영수증 입력을 열었다 닫은 경우 등)
      // 참여자 입력에 쓰던 항목으로 영수증 단계를 다시 채운다.
      final latest = _latestReceiptDraft;
      final receiptDraft = hasReceiptRows(latest)
          ? latest!
          : receiptDraftFromWorkingSet(current, manual: manual);
      _latestReceiptDraft = receiptDraft;
      participantDraft = recorder.latestParticipantInput ?? participantDraft;
      final edited = await _openReceiptStep(
        manual: manual,
        analysis: analysis,
        draft: receiptDraft,
      );
      if (edited == null || !mounted) {
        await _loadDrafts();
        return;
      }
      current = edited;
      archived = false;
    }
  }

  /// 확정한 영수증을 보관함에 저장한다(사진이 있으면 함께). 저장한 id를
  /// 돌려주고, 실패하면 null.
  Future<String?> _archive(
    ReceiptWorkingSet workingSet, {
    Uint8List? imageBytes,
    String? mimeType,
  }) async {
    try {
      return await widget.storage.save(
        imageBytes: imageBytes,
        mimeType: mimeType,
        analysis: toArchivedReceiptAnalysis(workingSet),
      );
    } catch (error) {
      if (!mounted) return null;
      setState(() {
        _errorMessage = error is ReceiptStorageException
            ? error.message
            : '영수증을 저장하지 못했습니다.';
      });
      return null;
    }
  }

  Future<void> _pickAndAnalyze(ImageSource source) async {
    final picked = await _picker.pickImage(source: source);
    if (picked == null) return;

    if (!mounted) return;
    final consented = await _confirmSendToGemini();
    if (!mounted || consented != true) return;

    setState(() {
      _isAnalyzing = true;
      _errorMessage = null;
    });

    try {
      final bytes = await picked.readAsBytes();
      final mimeType = _mimeTypeFor(picked.name);
      final analysis = await widget.service.analyzeReceipt(
        bytes,
        mimeType: mimeType,
      );
      if (!mounted) return;
      _latestReceiptDraft = null;
      final workingSet = await _openReceiptStep(
        manual: false,
        analysis: analysis,
      );

      if (workingSet == null || !mounted) {
        await _loadDrafts();
        return;
      }

      await _runSettlementSteps(
        workingSet,
        manual: false,
        analysis: analysis,
        imageBytes: bytes,
        mimeType: mimeType,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = describeAnalysisFailure(error));
    } finally {
      if (mounted) setState(() => _isAnalyzing = false);
    }
  }

  /// 영수증 사진을 Gemini API로 보내기 전에 사용자 동의를 받는다.
  /// 취소하면 null/false를 돌려주고, API는 호출되지 않는다.
  Future<bool?> _confirmSendToGemini() {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('영수증 이미지 전송 안내'),
        content: const Text(
          '영수증 분석을 위해 선택한 이미지가 Google Gemini 서비스로 전송됩니다. '
          '개인정보가 포함된 영수증은 확인 후 진행해 주세요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('동의하고 분석'),
          ),
        ],
      ),
    );
  }

  Future<void> _manualEntry() async {
    _latestReceiptDraft = null;
    final workingSet = await _openReceiptStep(manual: true);

    if (workingSet == null || !mounted) {
      await _loadDrafts();
      return;
    }

    // 사진이 없는 직접 입력 영수증도 보관함에 저장한다(사진/MIME 타입 없이).
    await _runSettlementSteps(workingSet, manual: true);
  }

  void _openReceiptList() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            ReceiptListScreen(
              storage: widget.storage,
              meeting: widget.meeting,
              draftStore: widget.draftStore,
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: _isAnalyzing ? const _AnalyzingView() : _buildHome(context),
      ),
    );
  }

  Widget _buildHome(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimens.screenPadding,
        vertical: 20,
      ),
      children: [
        Row(
          children: [
            // 모임방이나 홈에서 들어왔으면 화면 안에서도 돌아갈 수 있게 한다.
            if (Navigator.of(context).canPop()) ...[
              IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: '뒤로',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(width: 4),
            ],
            const Icon(Icons.balance_outlined, color: AppColors.primary, size: 26),
            const SizedBox(width: 8),
            const Text(
              'Fair-Split',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const Spacer(),
            IconButton(
              icon: const Icon(Icons.receipt_long_outlined),
              tooltip: '저장된 영수증',
              onPressed: _openReceiptList,
            ),
          ],
        ),
        if (_hasDraft) ...[
          const SizedBox(height: 12),
          _ResumeCard(
            atParticipantStep:
                _participantDraft?.participants.isNotEmpty ?? false,
            onResume: _resume,
            onStartOver: _startOver,
          ),
        ],
        const SizedBox(height: 20),
        const Text('오늘의 모임,\n공정하게 정산해요.', style: AppTextStyles.screenTitle),
        const SizedBox(height: 8),
        const Text(
          '영수증 한 장으로 간편하게 시작하세요.',
          style: TextStyle(fontSize: 15, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 20),
        const _AiInfoCard(),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: () => _pickAndAnalyze(ImageSource.camera),
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('영수증 촬영하기'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _pickAndAnalyze(ImageSource.gallery),
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('갤러리에서 가져오기'),
        ),
        const SizedBox(height: 20),
        _MenuCard(
          icon: Icons.edit_note,
          title: '직접 입력하기',
          description: '사진 없이 메뉴와 금액을 직접 입력합니다',
          onTap: _manualEntry,
        ),
        const SizedBox(height: 12),
        _MenuCard(
          icon: Icons.inventory_2_outlined,
          title: '영수증 보관함',
          description: '저장해 둔 영수증을 다시 확인합니다',
          onTap: _openReceiptList,
        ),
        if (_errorMessage != null) ...[
          const SizedBox(height: 16),
          _ErrorCard(message: _errorMessage!),
        ],
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: Text(
            geminiNoticeText,
            style: AppTextStyles.caption,
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

class _AnalyzingView extends StatelessWidget {
  const _AnalyzingView();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: AppColors.primary),
          SizedBox(height: 16),
          Text('영수증을 분석하는 중입니다...', style: TextStyle(color: AppColors.textSecondary)),
        ],
      ),
    );
  }
}

/// AI 영수증 분석을 소개하는 연한 민트색 안내 카드. 영수증 스캔을
/// 연상시키도록 간단한 아이콘 그래픽을 함께 보여준다.
class _AiInfoCard extends StatelessWidget {
  const _AiInfoCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppDimens.cardRadius),
      ),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              color: AppColors.cardBackground,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.document_scanner_outlined,
              size: 32,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'AI 영수증 분석',
            style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 4),
          const Text(
            '사진 한 장만 올리면 메뉴·금액·주류 분류를 자동으로 인식해요.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// 아이콘·설명·화살표가 있는 메뉴 카드(직접 입력하기, 영수증 보관함 등).
class _MenuCard extends StatelessWidget {
  const _MenuCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimens.cardRadius),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: AppColors.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: AppColors.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppDimens.controlRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, color: AppColors.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: const TextStyle(color: AppColors.error)),
          ),
        ],
      ),
    );
  }
}

String _mimeTypeFor(String fileName) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.heic')) return 'image/heic';
  return 'image/jpeg';
}

/// 영수증 분석 실패 시 화면에 보여줄 한국어 안내문을 만든다.
///
/// [GeminiReceiptService]가 이미 네트워크 오류·API 한도 초과·응답 파싱
/// 실패 등 종류별로 구체적인 한국어 메시지([ReceiptAnalysisException.message])를
/// 만들어 두므로, 그 메시지를 그대로 쓰고 재시도 방법만 덧붙인다. 그 외의
/// 예기치 못한 오류는 일반적인 안내로 대체한다.
String describeAnalysisFailure(Object error) {
  final reason = error is ReceiptAnalysisException
      ? error.message
      : '영수증을 분석하지 못했습니다.';
  return '$reason\n카메라 또는 갤러리 버튼으로 다시 시도해 주세요.';
}

/// 작성 중이던 정산이 있을 때 맨 위에 보여주는 카드.
class _ResumeCard extends StatelessWidget {
  const _ResumeCard({
    required this.atParticipantStep,
    required this.onResume,
    required this.onStartOver,
  });

  final bool atParticipantStep;
  final VoidCallback onResume;
  final VoidCallback onStartOver;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppDimens.controlRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '작성 중이던 정산이 있어요',
            style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 4),
          Text(
            atParticipantStep
                ? '참여자 설정 단계부터 이어서 할 수 있어요.'
                : '입력하던 영수증 항목부터 이어서 할 수 있어요.',
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: onResume,
                  child: const Text('이어서 하기'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: onStartOver,
                  child: const Text('새로 시작'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 참여자 입력 화면의 임시 저장값을 [inner]에 그대로 넘기면서, 마지막 값을
/// 메모리에도 들고 있는다. 영수증 단계로 돌아갔다가 다시 참여자 입력으로 올
/// 때, 저장이 아직 끝나지 않았거나 저장소가 없어도 하던 값을 이어 쓰기 위함.
class _RecordingDraftStore implements SettlementDraftStore {
  _RecordingDraftStore(this.inner);

  final SettlementDraftStore? inner;
  ParticipantInputDraft? latestParticipantInput;

  @override
  Future<({ReceiptDraft? receipt, ParticipantInputDraft? participantInput})>
  load() async =>
      await inner?.load() ?? (receipt: null, participantInput: null);

  @override
  void saveReceipt(ReceiptDraft? draft) => inner?.saveReceipt(draft);

  @override
  void saveParticipantInput(ParticipantInputDraft? draft) {
    latestParticipantInput = draft;
    inner?.saveParticipantInput(draft);
  }

  @override
  Future<void> clear() async {
    latestParticipantInput = null;
    await inner?.clear();
  }
}

/// 영수증 단계 작성 값에 실제로 입력된 줄이 있는지.
bool hasReceiptRows(ReceiptDraft? draft) =>
    draft != null &&
    draft.rows.any(
      (row) => row.name.trim().isNotEmpty || row.unitPrice.trim().isNotEmpty,
    );

/// 확정했던 영수증 항목으로 영수증 단계 작성 값을 다시 만든다. 단가는 줄
/// 합계를 수량으로 나눠 되돌린다.
ReceiptDraft receiptDraftFromWorkingSet(
  ReceiptWorkingSet workingSet, {
  required bool manual,
}) {
  return ReceiptDraft(
    source: manual ? 'manual' : 'scan',
    rows: [
      for (final item in workingSet.items)
        ReceiptDraftRow(
          name: item.name,
          unitPrice:
              '${item.quantity > 0 ? (item.price / item.quantity).round() : item.price}',
          quantity: '${item.quantity}',
          category: item.category,
        ),
    ],
    totalText: workingSet.totalAmount?.toString() ?? '',
    paidAt: workingSet.paidAt,
  );
}
