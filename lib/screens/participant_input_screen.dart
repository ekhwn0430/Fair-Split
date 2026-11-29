import 'package:flutter/material.dart';

import '../models/settlement_models.dart';
import '../theme/app_theme.dart';
import '../widgets/payer_account_section.dart';
import '../widgets/settlement_step_indicator.dart';
import 'settlement_result_screen.dart';

/// 참여자를 입력하고, 개인 주문 항목을 참여자에게 배정하는 화면.
///
/// 1차 모임 하나만 다루며(1차·2차 확장은 추후 과제), 최소 1명 이상의
/// 참여자가 있어야 다음 단계(정산 결과)로 이동할 수 있다.
class ParticipantInputScreen extends StatefulWidget {
  const ParticipantInputScreen({super.key, required this.workingSet});

  final ReceiptWorkingSet workingSet;

  @override
  State<ParticipantInputScreen> createState() => _ParticipantInputScreenState();
}

class _ParticipantInputScreenState extends State<ParticipantInputScreen> {
  final List<_EditableParticipant> _participants = [];
  late List<SettlementItem> _items;

  /// 결제자로 선택된 참여자의 id. 선택하지 않아도(null) 정산은 그대로
  /// 진행할 수 있다(그 경우 정산 결과 화면에서 송금 기능만 쓸 수 없다).
  String? _payerId;

  @override
  void initState() {
    super.initState();
    _items = List.of(widget.workingSet.items);
    _addParticipant();
  }

  @override
  void dispose() {
    for (final participant in _participants) {
      participant.dispose();
    }
    super.dispose();
  }

  void _onChanged() => setState(() {});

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

  List<SettlementItem> get _personalOrderItems => _items
      .where((item) => item.category == ItemCategory.personalOrder)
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

  bool get _isValid =>
      _participants.isNotEmpty &&
      _participants.every((p) => p.isValid) &&
      _allPersonalOrdersAssigned;

  Future<void> _pickJoinTime(_EditableParticipant participant) async {
    final picked = await showTimePicker(
      context: context,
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

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => SettlementResultScreen(
          items: _items,
          participants: participants,
          receiptTotalAmount: widget.workingSet.totalAmount,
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
            for (final participant in _participants)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _ParticipantCard(
                  participant: participant,
                  onDelete: _participants.length > 1
                      ? () => _removeParticipant(participant)
                      : null,
                  onPickJoinTime: () => _pickJoinTime(participant),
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
                '개인 주문 배정',
                style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 4),
              const Text(
                '아래 항목은 분담하지 않고, 수량만큼 담당 참여자에게 나눠 부담합니다.',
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
                    '모든 개인 주문의 수량을 참여자에게 전부 배정해야 정산을 진행할 수 있습니다.',
                    style: const TextStyle(color: AppColors.error),
                  ),
                ),
            ],
            const SizedBox(height: 16),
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
      ateFood = ValueNotifier<bool>(true),
      drankAlcohol = ValueNotifier<bool>(false),
      drankBeverage = ValueNotifier<bool>(false),
      bankName = TextEditingController(),
      accountHolder = TextEditingController(),
      accountNumber = TextEditingController();

  final String id;
  final TextEditingController name;
  final ValueNotifier<TimeOfDay?> joinTime;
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
    ateFood.addListener(listener);
    drankAlcohol.addListener(listener);
    drankBeverage.addListener(listener);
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
    ateFood: ateFood.value,
    drankAlcohol: drankAlcohol.value,
    drankBeverage: drankBeverage.value,
    isPayer: isPayer,
    bankAccount: isPayer ? _bankAccountOrNull : null,
  );

  void dispose() {
    name.dispose();
    joinTime.dispose();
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
  });

  final _EditableParticipant participant;
  final VoidCallback? onDelete;
  final VoidCallback onPickJoinTime;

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
            ValueListenableBuilder<TimeOfDay?>(
              valueListenable: participant.joinTime,
              builder: (context, time, _) {
                return Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: onPickJoinTime,
                    icon: const Icon(Icons.schedule, size: 18),
                    label: Text(
                      time == null
                          ? '참여 시간 선택 (선택)'
                          : '참여 시간  ${time.format(context)}',
                    ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                  ),
                );
              },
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
                      label: '음주 여부',
                      selected: value,
                      onTap: () => participant.drankAlcohol.value = !value,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: participant.drankBeverage,
                    builder: (context, value, _) => _ToggleOption(
                      icon: Icons.local_cafe,
                      label: '음료수 섭취',
                      selected: value,
                      onTap: () => participant.drankBeverage.value = !value,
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
  /// ([DemoSettlementCalculator])와 같은 방식(수량 단위로 나눈 금액을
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

String _formatWon(int amount) =>
    amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
