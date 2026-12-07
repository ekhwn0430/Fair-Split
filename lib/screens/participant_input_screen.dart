import 'dart:math';

import 'package:flutter/material.dart';

import '../models/settlement_models.dart';
import '../services/fair_settlement_calculator.dart';
import '../services/settlement_draft_store.dart';
import '../theme/app_theme.dart';
import '../widgets/payer_account_section.dart';
import '../widgets/settlement_step_indicator.dart';
import 'settlement_result_screen.dart';

/// 참여자를 입력하고, 개인 주문 항목을 참여자에게 배정하는 화면.
///
/// 1차 모임 하나만 다루며(1차·2차 확장은 추후 과제), 최소 1명 이상의
/// 참여자가 있어야 다음 단계(정산 결과)로 이동할 수 있다.
///
/// 모임방에서 들어오면 참여자·도착/퇴장 시각·체크 항목·결제자(총무)와
/// 계좌가 미리 채워진다. 영수증만으로 들어오면 빈 참여자 한 명으로 시작한다.
class ParticipantInputScreen extends StatefulWidget {
  /// [meeting]이 있으면 그 모임 기록으로 화면을 미리 채운다.
  factory ParticipantInputScreen.forMeeting({
    Key? key,
    required ReceiptWorkingSet workingSet,
    MeetingContext? meeting,
    SettlementDraftStore? draftStore,
    ParticipantInputDraft? restoredDraft,
  }) => ParticipantInputScreen(
    key: key,
    workingSet: workingSet,
    draftStore: draftStore,
    restoredDraft: restoredDraft,
    initialParticipants: meeting?.participants ?? const [],
    startedAt: meeting?.startedAt,
    personalOrderHints: meeting?.personalOrderHints ?? const {},
    meetingId: meeting?.meetingId,
    defaultPayerId: meeting?.payerId,
    defaultPayerAccount: meeting?.payerAccount,
  );

  const ParticipantInputScreen({
    super.key,
    required this.workingSet,
    this.initialParticipants = const [],
    this.startedAt,
    this.personalOrderHints = const {},
    this.meetingId,
    this.defaultPayerId,
    this.defaultPayerAccount,
    this.draftStore,
    this.restoredDraft,
  });

  /// 정산 중 작성 값을 임시 저장할 곳. null이면 저장하지 않는다.
  final SettlementDraftStore? draftStore;

  /// 이어서 하기로 들어왔을 때 복원할 값. 있으면 모임 기록보다 우선한다.
  final ParticipantInputDraft? restoredDraft;

  final ReceiptWorkingSet workingSet;

  /// 모임방에서 넘어온 참여자(이름·도착/퇴장 시각·체크 항목).
  final List<Participant> initialParticipants;

  /// 모임방의 '술자리 시작' 기록. 없으면 이 화면에서 시작 시각을 고른다.
  final DateTime? startedAt;

  /// 참여자 id → 모임방에서 본인이 적은 개인 주문 메뉴명. 영수증 항목명과
  /// 맞으면 그 사람에게 1개씩 미리 배정한다(총무가 수정 가능).
  final Map<String, List<String>> personalOrderHints;

  /// 모임방에서 들어온 경우 그 모임 id. 정산 결과와 송금 상태를
  /// Firestore에 저장해 참여자 폰에도 보이게 할 때 쓴다.
  final String? meetingId;

  /// 기본 결제자(보통 총무)와 회원가입 때 등록한 계좌.
  final String? defaultPayerId;
  final BankAccount? defaultPayerAccount;

  @override
  State<ParticipantInputScreen> createState() => _ParticipantInputScreenState();
}

class _ParticipantInputScreenState extends State<ParticipantInputScreen> {
  final List<_EditableParticipant> _participants = [];
  late List<SettlementItem> _items;

  /// 결제자로 선택된 참여자의 id. 선택하지 않아도(null) 정산은 그대로
  /// 진행할 수 있다(그 경우 정산 결과 화면에서 송금 기능만 쓸 수 없다).
  String? _payerId;

  /// 영수증만으로 들어왔을 때 총무가 고르는 술자리 시작 시각.
  TimeOfDay? _startTime;

  @override
  void initState() {
    super.initState();
    _items = List.of(widget.workingSet.items);
    final restored = widget.restoredDraft;
    if (restored != null && restored.participants.isNotEmpty) {
      _items = List.of(restored.workingSet.items);
      for (final participant in restored.participants) {
        final editable = _EditableParticipant.from(participant);
        final account = participant.bankAccount;
        if (account != null) {
          editable
            ..bankName.text = account.bankName
            ..accountHolder.text = account.accountHolder
            ..accountNumber.text = account.accountNumber;
        }
        _participants.add(editable..addListener(_onChanged));
      }
      _payerId = restored.payerId;
      _startTime = restored.startTime;
      return;
    }
    if (widget.initialParticipants.isEmpty) {
      _addParticipant();
      return;
    }
    for (final participant in widget.initialParticipants) {
      _participants.add(
        _EditableParticipant.from(participant)..addListener(_onChanged),
      );
    }
    _items = prefillAssignments(
      _items,
      [for (final p in widget.initialParticipants) p.id],
      widget.personalOrderHints,
    );
    final payerId = widget.defaultPayerId;
    if (payerId != null && _participants.any((p) => p.id == payerId)) {
      _payerId = payerId;
      final account = widget.defaultPayerAccount;
      if (account != null) {
        _participants.firstWhere((p) => p.id == payerId)
          ..bankName.text = account.bankName
          ..accountHolder.text = account.accountHolder
          ..accountNumber.text = account.accountNumber;
      }
    }
  }

  @override
  void dispose() {
    for (final participant in _participants) {
      participant.dispose();
    }
    super.dispose();
  }

  void _onChanged() => setState(() {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 처음 들어온 순간의 값(모임 기록으로 채운 값)도 바로 임시 저장한다.
    if (!_savedInitialDraft) {
      _savedInitialDraft = true;
      _saveDraft();
    }
  }

  bool _savedInitialDraft = false;

  /// 화면 값이 바뀔 때마다(참여자 추가·삭제, 배정, 결제자 선택 포함) 정산 중
  /// 임시 저장값을 갱신한다. 앱을 껐다 켜도 '정산 이어서 하기'로 복원된다.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _saveDraft();
  }

  void _saveDraft() {
    widget.draftStore?.saveParticipantInput(
      ParticipantInputDraft(
        workingSet: ReceiptWorkingSet(
          items: _items,
          totalAmount: widget.workingSet.totalAmount,
          paidAt: widget.workingSet.paidAt,
        ),
        participants: [
          for (final p in _participants)
            p.toParticipant(isPayer: p.id == _payerId),
        ],
        payerId: _payerId,
        startTime: _startTime,
      ),
    );
  }

  void _addParticipant() {
    setState(() {
      _participants.add(
        _EditableParticipant(id: generateLocalId())..addListener(_onChanged),
      );
    });
  }

  void _removeParticipant(_EditableParticipant participant) {
    setState(() {
      _participants.remove(participant);
      participant.dispose();
      // 삭제된 참여자에게 배정돼 있던 개인 주문 수량은 배정을 해제한다.
      _items = [
        for (final item in _items)
          item.copyWith(
            assignments: [
              for (final assignment in item.assignments)
                if (assignment.participantId != participant.id) assignment,
            ],
          ),
      ];
      // 결제자로 선택돼 있던 참여자가 삭제되면 결제자 선택도 함께 해제한다.
      if (_payerId == participant.id) {
        _payerId = null;
      }
    });
  }

  /// [item]에서 [participantId]에게 배정된 수량을 가져온다. 배정이 없으면 0.
  int _assignedQuantityOf(SettlementItem item, String participantId) {
    for (final assignment in item.assignments) {
      if (assignment.participantId == participantId) return assignment.quantity;
    }
    return 0;
  }

  /// [item]에서 [participantId]의 배정 수량을 [quantity]로 바꾼다
  /// (0이면 배정을 지운다). 참여자 목록 순서대로 배정을 다시 쌓아,
  /// 배정 내역이 항상 같은 순서를 유지하게 한다(1원 나머지 분배가
  /// 매번 같은 참여자부터 적용되도록).
  void _setAssignedQuantity(SettlementItem item, String participantId, int quantity) {
    setState(() {
      final current = {
        for (final assignment in item.assignments)
          assignment.participantId: assignment.quantity,
      };
      if (quantity <= 0) {
        current.remove(participantId);
      } else {
        current[participantId] = quantity;
      }

      final newAssignments = [
        for (final participant in _participants)
          if (current.containsKey(participant.id))
            PersonalOrderAssignment(
              participantId: participant.id,
              quantity: current[participant.id]!,
            ),
      ];

      _items = [
        for (final existing in _items)
          existing.id == item.id
              ? existing.copyWith(assignments: newAssignments)
              : existing,
      ];
    });
  }

  void _incrementAssignment(SettlementItem item, String participantId) {
    final remaining = item.quantity - item.assignedQuantity;
    if (remaining <= 0) return;
    _setAssignedQuantity(
      item,
      participantId,
      _assignedQuantityOf(item, participantId) + 1,
    );
  }

  void _decrementAssignment(SettlementItem item, String participantId) {
    final current = _assignedQuantityOf(item, participantId);
    if (current <= 0) return;
    _setAssignedQuantity(item, participantId, current - 1);
  }

  /// 주문한 사람에게 배정해야 하는 항목(개인 주문 + 고가 주류).
  List<SettlementItem> get _personalOrderItems => _items
      .where(
        (item) =>
            item.category == ItemCategory.personalOrder ||
            item.category == ItemCategory.premiumAlcohol,
      )
      .toList();

  /// '개인 주문'은 수량이 전부 배정되지 않으면 비용을 누구에게도 자동으로
  /// 나눠서는 안 되므로, 정산으로 넘어가기 전에 품목마다 전체 수량이 현재
  /// 참여자들에게 정확히 다 배정됐는지 검증한다. 참여자를 삭제하거나(위
  /// _removeParticipant) 품목 수량이 달라져도 이 조건은 매번 새로
  /// 계산되므로 항상 최신 상태를 반영한다.
  bool get _allPersonalOrdersAssigned {
    final participantIds = _participants.map((p) => p.id).toSet();
    return _personalOrderItems.every((item) {
      final validAssignedQuantity = item.assignments
          .where((assignment) => participantIds.contains(assignment.participantId))
          .fold(0, (sum, assignment) => sum + assignment.quantity);
      return validAssignedQuantity == item.quantity;
    });
  }

  /// 음식·술 항목이 있는데 부담할 사람이 아무도 체크되지 않은 경우처럼
  /// 정산을 막아야 하는 문제. 개인 주문 미배정은 아래에서 따로 보여준다.
  List<String> get _checkProblems {
    if (_participants.isEmpty) return const [];
    return FairSettlementCalculator.validate(
      items: _items,
      participants: [for (final p in _participants) p.toParticipant()],
    ).where((problem) => !problem.contains('배정됐습니다')).toList();
  }

  bool get _isValid =>
      _participants.isNotEmpty &&
      _participants.every((p) => p.isValid) &&
      _allPersonalOrdersAssigned &&
      _checkProblems.isEmpty;

  DateTime? get _sessionStart {
    final fixed = widget.startedAt;
    if (fixed != null) return fixed;
    final time = _startTime;
    final end = widget.workingSet.paidAt;
    if (time == null || end == null) return null;
    return resolveTimeOfDay(time, end);
  }

  Future<void> _pickStartTime() async {
    final picked = await showTimePicker(
      context: context,
      helpText: '시간 선택',
      cancelText: '취소',
      confirmText: '확인',
      initialTime: _startTime ?? TimeOfDay.now(),
    );
    if (picked != null) setState(() => _startTime = picked);
  }

  Future<void> _pickLeaveTime(_EditableParticipant participant) async {
    final picked = await showTimePicker(
      context: context,
      helpText: '시간 선택',
      cancelText: '취소',
      confirmText: '확인',
      initialTime: participant.leaveTime.value ?? TimeOfDay.now(),
    );
    if (picked != null) {
      participant.leaveTime.value = picked;
    }
  }

  Future<void> _pickJoinTime(_EditableParticipant participant) async {
    final picked = await showTimePicker(
      context: context,
      helpText: '시간 선택',
      cancelText: '취소',
      confirmText: '확인',
      initialTime: participant.joinTime.value ?? TimeOfDay.now(),
    );
    if (picked != null) {
      participant.joinTime.value = picked;
    }
  }

  void _goToResult() {
    final participants = [
      for (final p in _participants) p.toParticipant(isPayer: p.id == _payerId),
    ];

    // 룰렛 시드는 이 화면에서 한 번만 정한다. 결과 화면을 다시 그려도
    // 당첨자가 바뀌지 않는다.
    final calculator = FairSettlementCalculator(
      startedAt: _sessionStart,
      endedAt: widget.workingSet.paidAt,
      rouletteSeed: Random().nextInt(1 << 31),
    );

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => SettlementResultScreen(
          items: _items,
          participants: participants,
          receiptTotalAmount: widget.workingSet.totalAmount,
          calculator: calculator,
          meetingId: widget.meetingId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final personalOrderItems = _personalOrderItems;

    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppDimens.screenPadding,
            0,
            AppDimens.screenPadding,
            16,
          ),
          children: [
            const SettlementStepIndicator(currentStep: SettlementStep.participants),
            const SizedBox(height: 12),
            const Text('누구와 함께했나요?', style: AppTextStyles.screenTitle),
            const SizedBox(height: 16),
            _SessionTimeCard(
              paidAt: widget.workingSet.paidAt,
              fixedStart: widget.startedAt,
              startTime: _startTime,
              onPickStart: _pickStartTime,
            ),
            const SizedBox(height: 12),
            for (final participant in _participants)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _ParticipantCard(
                  participant: participant,
                  onDelete: _participants.length > 1
                      ? () => _removeParticipant(participant)
                      : null,
                  onPickJoinTime: () => _pickJoinTime(participant),
                  onPickLeaveTime: () => _pickLeaveTime(participant),
                ),
              ),
            _AddParticipantButton(onTap: _addParticipant),
            const SizedBox(height: 20),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '결제자 선택 (선택)',
                      style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      '영수증을 먼저 결제한 사람을 선택하면, 정산 결과 화면에서 나머지'
                      ' 참여자가 그 사람에게 송금할 수 있도록 안내합니다. 선택하지 않아도'
                      ' 정산은 그대로 진행할 수 있습니다.',
                      style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final participant in _participants)
                          ChoiceChip(
                            label: Text(
                              participant.name.text.trim().isEmpty
                                  ? '(이름 없음)'
                                  : participant.name.text.trim(),
                            ),
                            selected: _payerId == participant.id,
                            onSelected: (selected) {
                              setState(() => _payerId = selected ? participant.id : null);
                            },
                          ),
                      ],
                    ),
                    if (_payerId != null) ...[
                      const SizedBox(height: 12),
                      PayerAccountSection(
                        bankNameController: _participants
                            .firstWhere((p) => p.id == _payerId)
                            .bankName,
                        accountHolderController: _participants
                            .firstWhere((p) => p.id == _payerId)
                            .accountHolder,
                        accountNumberController: _participants
                            .firstWhere((p) => p.id == _payerId)
                            .accountNumber,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (personalOrderItems.isNotEmpty) ...[
              const SizedBox(height: 20),
              const Text(
                '개인 주문·고가 주류 배정',
                style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 4),
              const Text(
                '아래 항목은 나눠 내지 않고, 주문한 사람이 수량만큼 부담합니다.',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              for (final item in personalOrderItems)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _PersonalOrderAssignmentCard(
                    item: item,
                    participants: _participants,
                    onIncrement: (participantId) =>
                        _incrementAssignment(item, participantId),
                    onDecrement: (participantId) =>
                        _decrementAssignment(item, participantId),
                  ),
                ),
              if (!_allPersonalOrdersAssigned)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '수량이 다 배정되지 않은 개인 주문이 있습니다. '
                    '모든 개인 주문·고가 주류의 수량을 참여자에게 전부 배정해야 정산을 진행할 수 있습니다.',
                    style: const TextStyle(color: AppColors.error),
                  ),
                ),
            ],
            const SizedBox(height: 16),
            for (final problem in _checkProblems)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(problem, style: const TextStyle(color: AppColors.error)),
              ),
            if (!_isValid && (_participants.isEmpty || !_participants.every((p) => p.isValid)))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '참여자를 1명 이상 추가하고 이름을 입력해야 다음 단계로 이동할 수 있습니다.',
                  style: const TextStyle(color: AppColors.error),
                ),
              ),
            FilledButton(
              onPressed: _isValid ? _goToResult : null,
              child: const Text('정산 결과 확인하기'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 입력 중인 참여자 한 명의 상태.
class _EditableParticipant {
  _EditableParticipant({required this.id})
    : name = TextEditingController(),
      joinTime = ValueNotifier<TimeOfDay?>(null),
      leaveTime = ValueNotifier<TimeOfDay?>(null),
      ateFood = ValueNotifier<bool>(true),
      drankAlcohol = ValueNotifier<bool>(false),
      drankBeverage = ValueNotifier<bool>(false),
      bankName = TextEditingController(),
      accountHolder = TextEditingController(),
      accountNumber = TextEditingController();

  /// 모임방에서 넘어온 참여자로 채운다. 서버의 정확한 도착·퇴장 시각은
  /// 그대로 넘기고, 화면에는 시:분으로 보여준다.
  _EditableParticipant.from(Participant participant)
    : id = participant.id,
      name = TextEditingController(text: participant.name),
      joinTime = ValueNotifier<TimeOfDay?>(
        participant.joinTime ??
            (participant.arrivedAt == null
                ? null
                : TimeOfDay.fromDateTime(participant.arrivedAt!)),
      ),
      leaveTime = ValueNotifier<TimeOfDay?>(
        participant.leaveTime ??
            (participant.leftAt == null
                ? null
                : TimeOfDay.fromDateTime(participant.leftAt!)),
      ),
      ateFood = ValueNotifier<bool>(participant.ateFood),
      drankAlcohol = ValueNotifier<bool>(participant.drankAlcohol),
      drankBeverage = ValueNotifier<bool>(participant.drankBeverage),
      bankName = TextEditingController(),
      accountHolder = TextEditingController(),
      accountNumber = TextEditingController(),
      _serverArrivedAt = participant.arrivedAt,
      _serverLeftAt = participant.leftAt;

  final String id;
  final TextEditingController name;
  final ValueNotifier<TimeOfDay?> joinTime;
  final ValueNotifier<TimeOfDay?> leaveTime;
  DateTime? _serverArrivedAt;
  DateTime? _serverLeftAt;
  final ValueNotifier<bool> ateFood;
  final ValueNotifier<bool> drankAlcohol;
  final ValueNotifier<bool> drankBeverage;

  /// 결제자로 선택됐을 때만 화면에 보여주는 임시 계좌 정보 입력칸
  /// (PayerAccountSection). 결제자가 아니면 값이 비어 있어도 무방하다.
  final TextEditingController bankName;
  final TextEditingController accountHolder;
  final TextEditingController accountNumber;

  bool get isValid => name.text.trim().isNotEmpty;

  void addListener(VoidCallback listener) {
    name.addListener(listener);
    joinTime.addListener(listener);
    leaveTime.addListener(listener);
    // 총무가 시각을 직접 고치면 서버 기록 대신 고친 값을 쓴다.
    joinTime.addListener(() => _serverArrivedAt = null);
    leaveTime.addListener(() => _serverLeftAt = null);
    ateFood.addListener(listener);
    drankAlcohol.addListener(listener);
    drankBeverage.addListener(listener);
    bankName.addListener(listener);
    accountHolder.addListener(listener);
    accountNumber.addListener(listener);
  }

  /// 셀 중 하나라도 입력돼 있으면 [BankAccount]를 만들어 돌려준다. 전부
  /// 비어 있으면 계좌 정보가 없는 것으로 보고 null을 돌려준다(계좌 정보가
  /// 없어도 정산은 그대로 진행할 수 있어야 한다).
  BankAccount? get _bankAccountOrNull {
    final bank = bankName.text.trim();
    final holder = accountHolder.text.trim();
    final number = accountNumber.text.trim();

    if (bank.isEmpty && holder.isEmpty && number.isEmpty) return null;

    return BankAccount(bankName: bank, accountHolder: holder, accountNumber: number);
  }

  Participant toParticipant({bool isPayer = false}) => Participant(
    id: id,
    name: name.text.trim(),
    joinTime: joinTime.value,
    leaveTime: leaveTime.value,
    arrivedAt: _serverArrivedAt,
    leftAt: _serverLeftAt,
    ateFood: ateFood.value,
    drankAlcohol: drankAlcohol.value,
    drankBeverage: drankBeverage.value,
    isPayer: isPayer,
    bankAccount: isPayer ? _bankAccountOrNull : null,
  );

  void dispose() {
    name.dispose();
    joinTime.dispose();
    leaveTime.dispose();
    ateFood.dispose();
    drankAlcohol.dispose();
    drankBeverage.dispose();
    bankName.dispose();
    accountHolder.dispose();
    accountNumber.dispose();
  }
}

class _ParticipantCard extends StatelessWidget {
  const _ParticipantCard({
    required this.participant,
    required this.onDelete,
    required this.onPickJoinTime,
    required this.onPickLeaveTime,
  });

  final _EditableParticipant participant;
  final VoidCallback? onDelete;
  final VoidCallback onPickJoinTime;
  final VoidCallback onPickLeaveTime;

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
                const CircleAvatar(
                  radius: 18,
                  backgroundColor: AppColors.primarySoft,
                  child: Icon(Icons.person, color: AppColors.primary, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: participant.name,
                    decoration: InputDecoration(
                      labelText: '이름',
                      errorText: participant.isValid ? null : '이름을 입력하세요',
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  tooltip: '참여자 삭제',
                  onPressed: onDelete,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _TimeButton(
                    notifier: participant.joinTime,
                    icon: Icons.schedule,
                    emptyLabel: '도착 (시작부터)',
                    prefix: '도착',
                    onTap: onPickJoinTime,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _TimeButton(
                    notifier: participant.leaveTime,
                    icon: Icons.logout,
                    emptyLabel: '퇴장 (끝까지)',
                    prefix: '퇴장',
                    onTap: onPickLeaveTime,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: participant.ateFood,
                    builder: (context, value, _) => _ToggleOption(
                      icon: Icons.restaurant,
                      label: '음식 섭취',
                      selected: value,
                      onTap: () => participant.ateFood.value = !value,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: participant.drankAlcohol,
                    builder: (context, value, _) => _ToggleOption(
                      icon: Icons.local_bar,
                      label: '소주·맥주',
                      selected: value,
                      onTap: () => participant.drankAlcohol.value = !value,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 음식·음주·음료 여부를 아이콘과 함께 보여주는 선택형 버튼. 선택되면
/// 연한 민트 배경과 초록색 아이콘, 선택되지 않으면 밝은 회색 배경으로
/// 표시한다. 기존 체크박스와 같은 상태값(ateFood/drankAlcohol/
/// drankBeverage)을 그대로 쓰며, 표시 방식만 바꾼 것이다.
class _ToggleOption extends StatelessWidget {
  const _ToggleOption({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppDimens.controlRadius),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.primarySoft : AppColors.inputBackground,
          borderRadius: BorderRadius.circular(AppDimens.controlRadius),
        ),
        child: Column(
          children: [
            Icon(icon, size: 20, color: selected ? AppColors.primary : AppColors.textSecondary),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: selected ? AppColors.primary : AppColors.textSecondary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddParticipantButton extends StatelessWidget {
  const _AddParticipantButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primarySoft,
      borderRadius: BorderRadius.circular(AppDimens.controlRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimens.controlRadius),
        child: const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.person_add_alt, color: AppColors.primary, size: 18),
              SizedBox(width: 6),
              Text('참여자 추가', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 개인 주문 품목 한 건을 참여자별 수량으로 나눠 배정하는 카드.
///
/// 같은 메뉴의 여러 수량을 여러 참여자가 나눠 가질 수 있어, 참여자마다
/// +/- 버튼으로 배정 수량을 조절한다. 배정된 수량의 합이 품목 전체
/// 수량과 같아져야 완료로 표시된다.
class _PersonalOrderAssignmentCard extends StatelessWidget {
  const _PersonalOrderAssignmentCard({
    required this.item,
    required this.participants,
    required this.onIncrement,
    required this.onDecrement,
  });

  final SettlementItem item;
  final List<_EditableParticipant> participants;
  final ValueChanged<String> onIncrement;
  final ValueChanged<String> onDecrement;

  int _quantityFor(String participantId) {
    for (final assignment in item.assignments) {
      if (assignment.participantId == participantId) return assignment.quantity;
    }
    return 0;
  }

  /// 참여자별로 배정받을 금액을 미리 계산한다. 정산 계산기
  /// ([FairSettlementCalculator])와 같은 방식(수량 단위로 나눈 금액을
  /// 배정 순서대로 이어 붙이는 방식)으로 계산하므로, 여기서 보여주는
  /// 금액과 실제 정산 결과가 항상 같다.
  Map<String, int> _shareByParticipant() {
    final unitPrices = splitAmountByQuantity(item.price, item.quantity);
    final shares = <String, int>{};
    var cursor = 0;
    for (final assignment in item.assignments) {
      final share = unitPrices
          .skip(cursor)
          .take(assignment.quantity)
          .fold(0, (sum, unitPrice) => sum + unitPrice);
      cursor += assignment.quantity;
      shares[assignment.participantId] = share;
    }
    return shares;
  }

  @override
  Widget build(BuildContext context) {
    final assignedQuantity = item.assignedQuantity;
    final isComplete = assignedQuantity == item.quantity;
    final hasCapacity = assignedQuantity < item.quantity;
    final shares = _shareByParticipant();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${item.name} · ${_formatWon(item.price)}원 · ${item.quantity}개',
              style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 10),
            for (final participant in participants)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        participant.name.text.trim().isEmpty
                            ? '(이름 없음)'
                            : participant.name.text.trim(),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline, size: 20),
                      tooltip: '수량 줄이기',
                      onPressed: _quantityFor(participant.id) > 0
                          ? () => onDecrement(participant.id)
                          : null,
                    ),
                    SizedBox(
                      width: 24,
                      child: Text(
                        '${_quantityFor(participant.id)}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline, size: 20),
                      tooltip: '수량 늘리기',
                      onPressed: hasCapacity
                          ? () => onIncrement(participant.id)
                          : null,
                    ),
                    SizedBox(
                      width: 72,
                      child: Text(
                        '${_formatWon(shares[participant.id] ?? 0)}원',
                        textAlign: TextAlign.end,
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Text(
              isComplete
                  ? '배정 완료 ($assignedQuantity/${item.quantity}개)'
                  : '배정 수량 $assignedQuantity/${item.quantity}개 — 모두 배정해야 합니다',
              style: TextStyle(color: isComplete ? AppColors.primary : AppColors.error),
            ),
          ],
        ),
      ),
    );
  }
}

/// 도착·퇴장 시각을 고르는 작은 버튼. 값이 없으면 [emptyLabel]을 보여준다.
class _TimeButton extends StatelessWidget {
  const _TimeButton({
    required this.notifier,
    required this.icon,
    required this.emptyLabel,
    required this.prefix,
    required this.onTap,
  });

  final ValueNotifier<TimeOfDay?> notifier;
  final IconData icon;
  final String emptyLabel;
  final String prefix;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TimeOfDay?>(
      valueListenable: notifier,
      builder: (context, time, _) => OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 18),
        label: Text(
          time == null ? emptyLabel : '$prefix ${time.format(context)}',
          overflow: TextOverflow.ellipsis,
        ),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
      ),
    );
  }
}

/// 술자리 시작·종료 시각. 종료는 영수증 결제 시각이고, 시작은 모임방
/// 기록이 있으면 그 값을, 없으면 총무가 고른 값을 쓴다.
class _SessionTimeCard extends StatelessWidget {
  const _SessionTimeCard({
    required this.paidAt,
    required this.fixedStart,
    required this.startTime,
    required this.onPickStart,
  });

  final DateTime? paidAt;
  final DateTime? fixedStart;
  final TimeOfDay? startTime;
  final VoidCallback onPickStart;

  @override
  Widget build(BuildContext context) {
    final end = paidAt;
    final start = fixedStart;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '술자리 시간',
              style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 8),
            if (start != null)
              Text(
                '시작  ${TimeOfDay.fromDateTime(start).format(context)} (모임방 기록)',
                style: const TextStyle(color: AppColors.textPrimary),
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: onPickStart,
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: Text(
                    startTime == null
                        ? '시작 시각 (비우면 가장 이른 도착)'
                        : '시작  ${startTime!.format(context)}',
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            Text(
              end == null
                  ? '결제 시각이 없어 참석 시간 가중치 없이 계산합니다.'
                  : '종료  ${TimeOfDay.fromDateTime(end).format(context)} (영수증 결제 시각)',
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// 참여자가 모임방에 적은 개인 주문 메뉴명을 영수증 항목과 맞춰, 배정되지
/// 않은 수량을 1개씩 미리 배정한다. 이름이 서로 포함 관계면(공백 무시) 같은
/// 메뉴로 본다. 수량을 넘겨 배정하지는 않는다.
List<SettlementItem> prefillAssignments(
  List<SettlementItem> items,
  List<String> participantOrder,
  Map<String, List<String>> hints,
) {
  String normalize(String value) => value.replaceAll(' ', '').toLowerCase();

  SettlementItem prefill(SettlementItem item) {
    if (item.category != ItemCategory.personalOrder &&
        item.category != ItemCategory.premiumAlcohol) {
      return item;
    }
    final itemName = normalize(item.name);
    final counts = {
      for (final a in item.assignments) a.participantId: a.quantity,
    };
    var remaining = item.quantity - item.assignedQuantity;
    for (final participantId in participantOrder) {
      for (final hint in hints[participantId] ?? const <String>[]) {
        final hintName = normalize(hint);
        if (remaining <= 0 || hintName.isEmpty) continue;
        if (!itemName.contains(hintName) && !hintName.contains(itemName)) {
          continue;
        }
        counts[participantId] = (counts[participantId] ?? 0) + 1;
        remaining -= 1;
      }
    }
    return item.copyWith(
      assignments: [
        for (final participantId in participantOrder)
          if ((counts[participantId] ?? 0) > 0)
            PersonalOrderAssignment(
              participantId: participantId,
              quantity: counts[participantId]!,
            ),
      ],
    );
  }

  return [for (final item in items) prefill(item)];
}

String _formatWon(int amount) =>
    amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
