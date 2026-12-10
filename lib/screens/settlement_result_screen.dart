import 'package:flutter/material.dart';

import '../models/settlement_models.dart';
import '../services/fair_settlement_calculator.dart';
import '../services/meeting_settlement_service.dart';
import '../services/payment_status_store.dart';
import '../services/settlement_calculator.dart';
import '../theme/app_theme.dart';
import '../widgets/settlement_step_indicator.dart';
import '../widgets/transfer_dialog.dart';

/// 참여자별 정산 결과를 보여주는 화면.
///
/// 실제 계산은 [SettlementCalculator] 인터페이스를 통해 이루어지며, 기본값은
/// 참석 시간·음주 여부·개인 주문을 반영하는 [FairSettlementCalculator]다.
/// 이 화면은 그 계산 결과에 결제자·송금 완료 체크를 더해서 보여준다.
///
/// 모임방에서 들어온 정산([meetingId]가 있음)은 결과를 Firestore에 저장하고,
/// 송금 완료 여부도 [FirestorePaymentStatusStore]로 저장해 참여자 폰과
/// 실시간으로 맞춘다. 영수증만으로 한 정산은 [InMemoryPaymentStatusStore]를 쓴다.
class SettlementResultScreen extends StatefulWidget {
  SettlementResultScreen({
    super.key,
    required this.items,
    required this.participants,
    this.receiptTotalAmount,
    SettlementCalculator? calculator,
    this.paymentStatusStore,
    this.meetingId,
  }) : calculator = calculator ?? FairSettlementCalculator();

  final List<SettlementItem> items;
  final List<Participant> participants;
  final int? receiptTotalAmount;
  final SettlementCalculator calculator;

  /// 직접 넘기지 않으면 모임 정산은 Firestore, 그 외는 메모리 저장소를 쓴다.
  final PaymentStatusStore? paymentStatusStore;

  /// 모임방에서 들어온 정산이면 그 모임 id.
  final String? meetingId;

  @override
  State<SettlementResultScreen> createState() => _SettlementResultScreenState();
}

class _SettlementResultScreenState extends State<SettlementResultScreen> {
  /// 참석 시간 가중치를 못 쓴 이유. 실제로 비어 있는 시각을 알려준다.
  String _noTimeWeightReason() {
    final calculator = widget.calculator;
    if (calculator is! FairSettlementCalculator) return '시각 정보가 없어';
    // 계산기는 시작 시각이 없으면 가장 이른 도착 시각을 시작으로 쓴다.
    final hasStart = calculator.startedAt != null ||
        widget.participants.any((p) => p.arrivedAt != null || p.joinTime != null);
    final hasEnd = calculator.endedAt != null;
    if (!hasStart && !hasEnd) return '술자리 시작·종료 시각이 없어';
    if (!hasEnd) return '술자리 종료 시각(결제 시각)이 없어';
    if (!hasStart) return '술자리 시작 시각이 없어';
    return '시작 시각이 종료 시각보다 늦어';
  }

  late final String _settlementId;
  late final PaymentStatusStore _store;

  /// 이 화면이 직접 만든 Firestore 저장소. 화면을 닫을 때 구독을 끊는다.
  FirestorePaymentStatusStore? _ownedStore;
  SettlementResult? _calculated;
  String? _inputError;
  String? _saveError;

  /// 모임 정산 결과를 Firestore에 저장하는 작업. 정산 완료 전에 끝나야 한다.
  Future<void>? _saving;
  bool _completing = false;

  SettlementResult get _result => _calculated!;

  @override
  void initState() {
    super.initState();
    // 품목·참여자 구성이 같으면 항상 같은 id가 나오므로, 화면을 벗어났다가
    // 같은 정산으로 다시 들어와도 아래 _toggleCompleted로 저장한 송금 완료
    // 상태를 그대로 이어서 읽어올 수 있다.
    _settlementId = settlementIdFor(widget.items, widget.participants);
    final meetingId = widget.meetingId;
    final given = widget.paymentStatusStore;
    if (given != null) {
      _store = given;
    } else if (meetingId != null) {
      _store = _ownedStore = FirestorePaymentStatusStore(meetingId);
    } else {
      _store = InMemoryPaymentStatusStore.shared;
    }
    final store = _store;
    if (store is Listenable) {
      (store as Listenable).addListener(_onStoreChanged);
    }

    try {
      _calculated = widget.calculator.calculate(
        items: widget.items,
        participants: widget.participants,
        receiptTotalAmount: widget.receiptTotalAmount,
      );
    } on SettlementInputException catch (error) {
      _inputError = error.message;
      return;
    }

    if (meetingId != null && widget.paymentStatusStore == null) {
      _saving = saveMeetingSettlement(
        meetingId: meetingId,
        result: _result,
        participants: widget.participants,
      ).catchError((Object _) {
        if (mounted) {
          setState(() => _saveError = '정산 결과를 모임에 저장하지 못했습니다. '
              '네트워크를 확인한 뒤 다시 정산해 주세요.');
        }
      });
    }
  }

  /// 총무: 정산 완료. 확인 후 모임을 '정산 완료'로 바꾸고 모임방으로 돌아간다.
  Future<void> _completeSettlement() async {
    final meetingId = widget.meetingId;
    if (meetingId == null) return;
    final unpaid = _transferTargets.length - _completedCount;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('정산을 완료할까요?'),
        content: Text(
          '${unpaid > 0 ? '아직 송금 완료를 체크하지 않은 사람이 $unpaid명 있어요. '
              '늦게 보낸 사람은 완료 후에도 송금 현황에서 체크할 수 있어요.\n' : ''}'
          '완료하면 참여자 화면에도 정산 완료로 표시되고, 정산 금액은 더 이상 '
          '고칠 수 없어요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('정산 완료'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _completing = true);
    try {
      await _saving;
      await completeMeetingSettlement(meetingId);
    } catch (e) {
      if (mounted) {
        setState(() => _completing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('정산을 완료하지 못했습니다. 인터넷 연결을 확인해 주세요.')),
        );
      }
      return;
    }
    if (!mounted) return;
    // 영수증 업로드부터 쌓인 정산 화면들을 닫고 모임방으로 돌아간다.
    final navigator = Navigator.of(context);
    navigator.popUntil(
      (route) => route.settings.name == settlementFlowRouteName || route.isFirst,
    );
    if (navigator.canPop()) navigator.pop();
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    final store = _store;
    if (store is Listenable) {
      (store as Listenable).removeListener(_onStoreChanged);
    }
    _ownedStore?.dispose();
    super.dispose();
  }

  String _nameOf(String? id) {
    for (final b in _result.breakdowns) {
      if (b.participantId == id) return b.participantName;
    }
    return '';
  }

  Participant? get _payer {
    for (final participant in widget.participants) {
      if (participant.isPayer) return participant;
    }
    return null;
  }

  /// 결제자 본인과 부담액이 0원인 참여자는 송금 대상에서 뺀다.
  bool _isTransferTarget(ParticipantBreakdown breakdown) {
    final payer = _payer;
    if (payer == null) return false;
    if (breakdown.participantId == payer.id) return false;
    if (breakdown.total <= 0) return false;
    return true;
  }

  List<ParticipantBreakdown> get _transferTargets =>
      _result.breakdowns.where(_isTransferTarget).toList();

  int get _completedCount => _transferTargets
      .where((b) => _store.isCompleted(_settlementId, b.participantId))
      .length;

  void _toggleCompleted(String participantId, bool completed) {
    setState(() {
      _store.setCompleted(_settlementId, participantId, completed);
    });
  }

  void _showTransferDialog(ParticipantBreakdown breakdown) {
    final payer = _payer;
    if (payer == null) return;

    TransferDialog.show(
      context,
      payerName: payer.name,
      bankAccount: payer.bankAccount,
      amount: breakdown.total,
    );
  }

  @override
  Widget build(BuildContext context) {
    final inputError = _inputError;
    if (inputError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('정산 결과')),
        body: Padding(
          padding: const EdgeInsets.all(AppDimens.screenPadding),
          child: _WarningBanner(message: inputError),
        ),
      );
    }

    final result = _result;
    final hasReceiptMismatch = result.discountTotal != 0;
    final payer = _payer;
    final transferTargets = _transferTargets;

    return Scaffold(
      appBar: AppBar(title: const Text('정산 결과')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimens.screenPadding,
            vertical: 16,
          ),
          children: [
            const SettlementStepIndicator(currentStep: SettlementStep.result),
            const SizedBox(height: 12),
            const Row(
              children: [
                Icon(Icons.check_circle, color: AppColors.primary, size: 18),
                SizedBox(width: 6),
                Text(
                  '정산 계산 완료',
                  style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _SummaryCard(
              totalAmount: result.payableTotal,
              participantCount: result.breakdowns.length,
            ),
            const SizedBox(height: 12),
            _InfoBanner(
              message: result.isTimeWeighted
                  ? '음식·소주·맥주는 먹은 사람끼리 참석 시간에 비례해, '
                      '음료는 마신 개수만큼, '
                      '고가 주류·개인 주문은 주문한 사람이 부담합니다.'
                  : '${_noTimeWeightReason()} 참석 시간 가중치 없이 '
                      '먹은 사람끼리 똑같이 나눴습니다.',
            ),
            if (_saveError != null) ...[
              const SizedBox(height: 8),
              _WarningBanner(message: _saveError!),
            ],
            const SizedBox(height: 16),
            _CategoryBreakdownCard(result: result),
            if (hasReceiptMismatch) ...[
              const SizedBox(height: 8),
              _InfoBanner(
                message: '영수증 총액과 항목 합계의 차이 '
                    '${_formatWon(result.discountTotal)}원을 각자 부담 비율대로 '
                    '나눠 반영했습니다. 할인이 아니라 인식 오류라면 영수증 확인 '
                    '화면에서 항목을 고쳐 주세요.',
              ),
            ],
            if (result.remainder > 0) ...[
              const SizedBox(height: 8),
              _InfoBanner(
                message: '각자 ${_formatWon(result.roundingUnit)}원 단위로 내리고 '
                    '남은 ${_formatWon(result.remainder)}원은 룰렛 당첨자 '
                    '${_nameOf(result.remainderPayerId)}님이 냅니다.',
              ),
            ],
            const SizedBox(height: 20),
            if (payer == null)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: _InfoBanner(
                  message: '결제자가 지정되지 않아 송금 기능을 쓸 수 없습니다. '
                      '참여자 입력 화면에서 결제자를 선택해 주세요.',
                ),
              )
            else if (transferTargets.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: _TransferProgress(
                  completedCount: _completedCount,
                  totalCount: transferTargets.length,
                ),
              ),
            const Text(
              '참여자별 부담액',
              style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 8),
            if (result.breakdowns.isEmpty)
              const Text('참여자가 없습니다.', style: TextStyle(color: AppColors.textSecondary))
            else
              for (final breakdown in result.breakdowns)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _ParticipantBreakdownCard(
                    breakdown: breakdown,
                    isPayer: payer != null && breakdown.participantId == payer.id,
                    isTransferTarget: _isTransferTarget(breakdown),
                    isCompleted: _store.isCompleted(
                      _settlementId,
                      breakdown.participantId,
                    ),
                    onShowTransferInfo: () => _showTransferDialog(breakdown),
                    onToggleCompleted: (completed) =>
                        _toggleCompleted(breakdown.participantId, completed),
                  ),
                ),
            const SizedBox(height: 8),
            _AmountRow(
              label: '참여자 부담액 합계',
              amount: result.participantsGrandTotal,
              emphasize: true,
            ),
            const SizedBox(height: 4),
            Text(
              result.isBalanced
                  ? '전체 결제 금액과 참여자 부담액 합계가 일치합니다.'
                  : '참여자 부담액 합계가 결제 금액과 다릅니다. 계산 로직을 확인해 주세요.',
              style: TextStyle(
                color: result.isBalanced ? AppColors.primary : AppColors.error,
              ),
            ),
            // 모임 정산이면 맨 아래에 정산 완료. 총무가 송금 상황을 보고 직접 누른다.
            if (widget.meetingId != null) ...[
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _completing ? null : _completeSettlement,
                icon: const Icon(Icons.task_alt),
                label: Text(_completing ? '완료 처리 중...' : '정산 완료'),
              ),
              const SizedBox(height: 6),
              const Text(
                '모두 송금했거나 따로 돈을 받았으면 눌러 주세요. 참여자 화면에도 정산 완료로 표시돼요.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 상단에 보이는 초록색 총액 요약 카드.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.totalAmount, required this.participantCount});

  final int totalAmount;
  final int participantCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(AppDimens.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('총 정산 금액', style: TextStyle(color: Colors.white.withValues(alpha: 0.85))),
          const SizedBox(height: 4),
          Text(
            '${_formatWon(totalAmount)}원',
            style: AppTextStyles.amountLarge.copyWith(color: Colors.white),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          Text('참여자 $participantCount명', style: TextStyle(color: Colors.white.withValues(alpha: 0.85))),
        ],
      ),
    );
  }
}

/// 음식비·일반 주류비·고가 주류비·개인 주문비 합계를 접고 펼칠 수 있는 카드.
/// 항목 합계는 접혀 있어도 보이고, 분류별 상세는 펼쳤을 때만 보인다.
class _CategoryBreakdownCard extends StatefulWidget {
  const _CategoryBreakdownCard({required this.result});

  final SettlementResult result;

  @override
  State<_CategoryBreakdownCard> createState() => _CategoryBreakdownCardState();
}

class _CategoryBreakdownCardState extends State<_CategoryBreakdownCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final result = widget.result;

    return Card(
      child: InkWell(
        onTap: () => setState(() => _expanded = !_expanded),
        borderRadius: BorderRadius.circular(AppDimens.cardRadius),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '분류별 합계',
                      style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                  ),
                  Text(
                    '${_formatWon(result.itemsGrandTotal)}원',
                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  ),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
              if (_expanded) ...[
                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 8),
                _AmountRow(label: '음식비', amount: result.foodTotal),
                _AmountRow(label: '일반 주류비', amount: result.regularAlcoholTotal),
                _AmountRow(label: '고가 주류비', amount: result.premiumAlcoholTotal),
                if (result.beverageTotal > 0)
                  _AmountRow(label: '음료비', amount: result.beverageTotal),
                _AmountRow(label: '개인 주문비', amount: result.personalOrderTotal),
                if (result.discountTotal != 0)
                  _AmountRow(
                    label: result.discountTotal < 0 ? '할인' : '추가 금액',
                    amount: result.discountTotal,
                  ),
                if (result.discountTotal != 0)
                  _AmountRow(
                    label: '결제 금액',
                    amount: result.payableTotal,
                    emphasize: true,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 송금 진행률(완료 인원/전체 송금 대상 인원) 표시.
class _TransferProgress extends StatelessWidget {
  const _TransferProgress({required this.completedCount, required this.totalCount});

  final int completedCount;
  final int totalCount;

  @override
  Widget build(BuildContext context) {
    final ratio = totalCount == 0 ? 0.0 : completedCount / totalCount;
    final allDone = totalCount > 0 && completedCount == totalCount;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '송금 진행률',
                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
                Text(
                  '$completedCount/$totalCount명 완료',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(value: ratio, minHeight: 8),
            ),
            const SizedBox(height: 10),
            if (allDone)
              const Row(
                children: [
                  Icon(Icons.celebration_outlined, size: 18, color: AppColors.primary),
                  SizedBox(width: 6),
                  Text(
                    '모든 참여자가 송금 완료를 체크했습니다.',
                    style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600),
                  ),
                ],
              )
            else
              const Text(
                '실제 입금 확인이 아니라, 참여자가 송금 후 직접 체크하는 방식입니다.',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
          ],
        ),
      ),
    );
  }
}

/// 참여자 한 명의 부담액 카드(흰색). 사람 아이콘·결제자 또는 송금 상태
/// 배지, 1인 부담액 강조, 펼치면 보이는 분류별 상세, 그리고 송금 대상이면
/// '송금 정보 보기'·완료 체크 버튼을 보여준다.
class _ParticipantBreakdownCard extends StatefulWidget {
  const _ParticipantBreakdownCard({
    required this.breakdown,
    required this.isPayer,
    required this.isTransferTarget,
    required this.isCompleted,
    required this.onShowTransferInfo,
    required this.onToggleCompleted,
  });

  final ParticipantBreakdown breakdown;
  final bool isPayer;
  final bool isTransferTarget;
  final bool isCompleted;
  final VoidCallback onShowTransferInfo;
  final ValueChanged<bool> onToggleCompleted;

  @override
  State<_ParticipantBreakdownCard> createState() => _ParticipantBreakdownCardState();
}

class _ParticipantBreakdownCardState extends State<_ParticipantBreakdownCard> {
  bool _detailsExpanded = false;

  bool get _hasDetails {
    final b = widget.breakdown;
    return b.foodShare > 0 ||
        b.regularAlcoholShare > 0 ||
        b.premiumAlcoholShare > 0 ||
        b.beverageShare > 0 ||
        b.personalOrderShare > 0 ||
        b.discountShare != 0 ||
        b.roundingAdjustment != 0;
  }

  @override
  Widget build(BuildContext context) {
    final breakdown = widget.breakdown;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CircleAvatar(
                  radius: 16,
                  backgroundColor: AppColors.primarySoft,
                  child: Icon(Icons.person, color: AppColors.primary, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              breakdown.participantName,
                              style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (widget.isPayer) ...[
                            const SizedBox(width: 6),
                            const _StatusBadge(label: '결제자', color: AppColors.primary),
                          ] else if (widget.isTransferTarget && widget.isCompleted) ...[
                            const SizedBox(width: 6),
                            const _StatusBadge(label: '송금 완료', color: AppColors.primary),
                          ],
                        ],
                      ),
                      if (breakdown.attendedMinutes != null)
                        Text(
                          '참석 ${_formatMinutes(breakdown.attendedMinutes!)}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${_formatWon(breakdown.total)}원',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              ],
            ),
            if (_hasDetails) ...[
              const SizedBox(height: 6),
              InkWell(
                onTap: () => setState(() => _detailsExpanded = !_detailsExpanded),
                child: Row(
                  children: [
                    Text(
                      _detailsExpanded ? '상세 비용 접기' : '상세 비용 보기',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                    Icon(
                      _detailsExpanded ? Icons.expand_less : Icons.expand_more,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
              ),
              if (_detailsExpanded) ...[
                const SizedBox(height: 4),
                _BreakdownLine(label: '음식', amount: breakdown.foodShare),
                _BreakdownLine(label: '일반주류', amount: breakdown.regularAlcoholShare),
                _BreakdownLine(label: '고가주류', amount: breakdown.premiumAlcoholShare),
                _BreakdownLine(label: '음료', amount: breakdown.beverageShare),
                _BreakdownLine(label: '개인 주문', amount: breakdown.personalOrderShare),
                _BreakdownLine(label: '할인·추가 금액', amount: breakdown.discountShare),
                _BreakdownLine(
                  label: breakdown.roundingAdjustment > 0 ? '단위 정리 + 룰렛 당첨' : '단위 정리',
                  amount: breakdown.roundingAdjustment,
                ),
              ],
            ],
            if (widget.isTransferTarget) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _MintButton(
                      label: '송금 정보 보기',
                      icon: Icons.account_balance_outlined,
                      onTap: widget.onShowTransferInfo,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: widget.isCompleted
                        ? OutlinedButton(
                            onPressed: () => widget.onToggleCompleted(false),
                            child: const Text('완료 취소'),
                          )
                        : FilledButton(
                            onPressed: () => widget.onToggleCompleted(true),
                            child: const Text('송금 완료 체크'),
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

class _MintButton extends StatelessWidget {
  const _MintButton({required this.label, required this.icon, required this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primarySoft,
      borderRadius: BorderRadius.circular(AppDimens.controlRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimens.controlRadius),
        child: Container(
          height: AppDimens.controlHeight,
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: AppColors.primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppDimens.controlRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: const TextStyle(color: AppColors.textPrimary)),
          ),
        ],
      ),
    );
  }
}

class _WarningBanner extends StatelessWidget {
  const _WarningBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppDimens.controlRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber, color: AppColors.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: const TextStyle(color: AppColors.error)),
          ),
        ],
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.label,
    required this.amount,
    this.emphasize = false,
  });

  final String label;
  final int amount;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: AppColors.textPrimary,
      fontWeight: emphasize ? FontWeight.w700 : FontWeight.w400,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text('${_formatWon(amount)}원', style: style),
        ],
      ),
    );
  }
}

class _BreakdownLine extends StatelessWidget {
  const _BreakdownLine({required this.label, required this.amount});

  final String label;
  final int amount;

  @override
  Widget build(BuildContext context) {
    if (amount == 0) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          Text('${_formatWon(amount)}원', style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        ],
      ),
    );
  }
}

String _formatMinutes(int minutes) =>
    minutes >= 60 ? '${minutes ~/ 60}시간 ${minutes % 60}분' : '$minutes분';

String _formatWon(int amount) =>
    amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
