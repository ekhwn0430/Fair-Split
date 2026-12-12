import 'dart:math';

import 'package:flutter/material.dart';

import '../models/settlement_models.dart';
import '../services/fair_settlement_calculator.dart';
import '../services/settlement_draft_store.dart';
import '../theme/app_theme.dart';
import '../widgets/payer_account_section.dart';
import '../widgets/roulette_dialog.dart';
import '../widgets/session_time_picker.dart';
import '../widgets/settlement_step_indicator.dart';
import 'settlement_result_screen.dart';

/// 참여자를 입력하고, 개인 주문 항목을 참여자에게 배정하는 화면.
///
/// 영수증 한 장(술자리 하나)만 다룬다. 1차·2차는 술자리를 따로 만들어
/// 정산하기로 했다. 최소 1명 이상의 참여자가 있어야 다음 단계(정산 결과)로
/// 이동할 수 있다.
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
    memberAccounts: meeting?.memberAccounts ?? const {},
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
    this.memberAccounts = const {},
    this.draftStore,
    this.restoredDraft,
  });

  /// 정산 중 작성 값을 임시 저장할 곳. null이면 저장하지 않는다.
  final SettlementDraftStore? draftStore;

  /// 이어서 하기로 들어왔을 때 복원할 값. 모임 정산이면 총무가 고친 칸만
  /// 이 값을 쓰고 나머지는 모임 기록(mergeRoomIntoDraft)을 쓴다.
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

  /// 참여자 id → 회원가입 때 등록한 계좌. 결제자로 고르면 이 계좌를 채운다.
  final Map<String, BankAccount> memberAccounts;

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

  /// 영수증에 결제 시각이 없을 때 총무가 고르는 술자리 종료 시각.
  TimeOfDay? _endTime;

  /// 총무가 지운 모임방 참여자 id. 재정산 때 다시 넣지 않는다.
  final Set<String> _removedParticipantIds = {};

  @override
  void initState() {
    super.initState();
    _items = List.of(widget.workingSet.items);
    final restored = widget.restoredDraft;
    if (restored != null && restored.participants.isNotEmpty) {
      // 영수증 단계로 돌아가 항목을 고쳤을 수 있으므로 항목은 지금 넘어온
      // 값을 쓰고, 같은 항목의 개인 주문 배정만 이어 붙인다.
      _items = carryOverAssignments(
        widget.workingSet.items,
        restored.workingSet.items,
      );
      _removedParticipantIds.addAll(restored.removedParticipantIds);
      // 모임 정산이면 총무가 고친 칸은 그대로 두고 나머지는 모임방의 최신
      // 기록으로 채운다(정산을 취소한 뒤 참여자들이 정보를 고쳤을 수 있다).
      final merged = widget.initialParticipants.isEmpty
          ? restored.participants
          : mergeRoomIntoDraft(
              room: widget.initialParticipants,
              draft: restored.participants,
              removedIds: restored.removedParticipantIds,
            );
      final mergedIds = {for (final p in merged) p.id};
      final draftIds = {for (final p in restored.participants) p.id};
      _items = [
        for (final item in _items)
          item.copyWith(
            assignments: [
              for (final assignment in item.assignments)
                if (mergedIds.contains(assignment.participantId)) assignment,
            ],
          ),
      ];
      final newcomers = [
        for (final p in merged)
          if (!draftIds.contains(p.id)) p.id,
      ];
      if (newcomers.isNotEmpty) {
        // 새로 온 사람의 개인 주문만 미리 배정한다(기존 배정은 그대로).
        _items = prefillAssignments(
          _items,
          [for (final p in merged) p.id],
          {
            for (final id in newcomers)
              if (widget.personalOrderHints[id] != null)
                id: widget.personalOrderHints[id]!,
          },
        );
      }
      for (final participant in merged) {
        final editable = _EditableParticipant.from(participant);
        final account = participant.bankAccount;
        if (account != null) {
          editable
            ..bankName.text = account.bankName
            ..accountHolder.text = account.accountHolder
            ..accountNumber.text = account.accountNumber;
        }
        _fillRegisteredAccount(editable);
        _participants.add(editable..addListener(_onChanged));
      }
      _payerId = mergedIds.contains(restored.payerId) ? restored.payerId : null;
      _startTime = restored.startTime;
      _endTime = restored.endTime;
      _clampAllToSession();
      return;
    }
    if (widget.initialParticipants.isEmpty) {
      _addParticipant();
      return;
    }
    for (final participant in widget.initialParticipants) {
      final editable = _EditableParticipant.from(participant);
      _fillRegisteredAccount(editable);
      _participants.add(editable..addListener(_onChanged));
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
    // 모임방 기록 중 술자리 시작 전 도착(예: 총무는 모임을 만들 때 도착으로
    // 기록된다)은 '시작부터'로 보여준다.
    _clampAllToSession();
  }

  /// 회원가입 때 등록한 계좌가 있고 입력칸이 비어 있으면 채운다. 결제자로
  /// 고르는 순간 그 사람 계좌가 바로 보이게 미리 넣어 둔다.
  void _fillRegisteredAccount(_EditableParticipant participant) {
    final account = widget.memberAccounts[participant.id];
    if (account == null) return;
    if (participant.bankName.text.trim().isNotEmpty ||
        participant.accountHolder.text.trim().isNotEmpty ||
        participant.accountNumber.text.trim().isNotEmpty) {
      return;
    }
    participant
      ..bankName.text = account.bankName
      ..accountHolder.text = account.accountHolder
      ..accountNumber.text = account.accountNumber;
  }

  /// 결제자 계좌번호를 입력했는데 형식이 틀렸으면 정산을 막는다.
  String? get _payerAccountProblem {
    final payerId = _payerId;
    if (payerId == null) return null;
    for (final participant in _participants) {
      if (participant.id == payerId) {
        return PayerAccountSection.numberErrorOf(participant.accountNumber.text);
      }
    }
    return null;
  }

  /// 술자리 시작 전 도착·종료 후 퇴장을 '시작부터'/'끝까지'로 바꾼다.
  /// 바꾼 개수를 돌려준다.
  int _clampAllToSession() {
    final start = _sessionStart;
    final end = _sessionEnd;
    var count = 0;
    for (final participant in _participants) {
      count += participant.clampToSession(start, end);
    }
    return count;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatTime(DateTime time) =>
      TimeOfDay.fromDateTime(time).format(context);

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
        endTime: _endTime,
        removedParticipantIds: {..._removedParticipantIds},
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
      if (!participant.addedByHost) _removedParticipantIds.add(participant.id);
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

  /// 도착·퇴장 시각이 서로 맞지 않는 경우. 정산을 막는다.
  List<String> get _timeProblems {
    final start = _sessionStart;
    final end = _sessionEnd;
    if (start == null || end == null) return const [];
    final length = end.difference(start).inMinutes;
    final problems = <String>[];
    for (final participant in _participants) {
      final name = participant.displayName;
      final join = participant.joinMinutes(start);
      final leave = participant.leaveMinutes(start);
      // 모임방 '먼저 가요' 버튼으로 기록된 퇴장은 실제 시각이라 입력 실수가
      // 아니다. 시작 직후(1분 안)나 '술자리 시작' 전에 나간 사람도 있으므로
      // 막지 않는다. 계산기는 이런 사람의 참석 시간을 0분으로 본다.
      final leaveRecorded = participant.hasRecordedLeave;
      if (join != null && join >= length) {
        problems.add('$name의 도착 시각이 술자리 종료 이후예요.');
      } else if (leave != null && leave <= 0 && !leaveRecorded) {
        problems.add('$name의 퇴장 시각이 술자리 시작 이전이에요.');
      } else if (join != null &&
          leave != null &&
          leave <= join &&
          !(leaveRecorded && participant.hasRecordedArrival)) {
        problems.add('$name의 퇴장 시각이 도착 시각보다 빨라요.');
      }
    }
    return problems;
  }

  bool get _isValid =>
      _participants.isNotEmpty &&
      _participants.every((p) => p.isValid) &&
      _allPersonalOrdersAssigned &&
      _checkProblems.isEmpty &&
      _timeProblems.isEmpty &&
      _payerAccountProblem == null;

  /// 술자리 종료 시각: 영수증 결제 시각, 없으면 총무가 고른 종료 시각.
  DateTime? get _sessionEnd {
    final paidAt = widget.workingSet.paidAt;
    if (paidAt != null) return paidAt;
    final endTime = _endTime;
    if (endTime == null) return null;
    final fixedStart = widget.startedAt;
    if (fixedStart != null) return resolveTimeOfDayAfter(endTime, fixedStart);
    final startTime = _startTime;
    final now = DateTime.now();
    if (startTime != null) {
      return resolveTimeOfDayAfter(endTime, resolveTimeOfDay(startTime, now));
    }
    return resolveTimeOfDay(endTime, now);
  }

  /// 술자리 시작 시각: 모임방 기록, 없으면 총무가 고른 시작 시각.
  DateTime? get _sessionStart {
    final fixed = widget.startedAt;
    if (fixed != null) return fixed;
    final time = _startTime;
    final end = _sessionEnd;
    if (time == null || end == null) return null;
    return resolveTimeOfDay(time, end);
  }

  Future<void> _pickStartTime() async {
    final pick = await showSessionTimePicker(
      context: context,
      initialTime: _startTime ?? TimeOfDay.now(),
    );
    final time = pick?.time;
    if (time == null || !mounted) return;
    final end = _sessionEnd;
    if (end != null && time == TimeOfDay.fromDateTime(end)) {
      _showMessage('시작 시각은 종료 시각과 달라야 해요.');
      return;
    }
    setState(() => _startTime = time);
    _clampAfterSessionChange();
  }

  Future<void> _pickEndTime() async {
    final pick = await showSessionTimePicker(
      context: context,
      initialTime: _endTime ?? TimeOfDay.now(),
    );
    final time = pick?.time;
    if (time == null || !mounted) return;
    final start = _sessionStart ?? widget.startedAt;
    final startTime = start == null ? _startTime : TimeOfDay.fromDateTime(start);
    if (startTime != null && time == startTime) {
      _showMessage('종료 시각은 시작 시각과 달라야 해요.');
      return;
    }
    setState(() => _endTime = time);
    _clampAfterSessionChange();
  }

  /// 술자리 시작·종료가 바뀐 뒤, 그 밖으로 벗어난 도착·퇴장 시각을 맞춘다.
  void _clampAfterSessionChange() {
    final count = _clampAllToSession();
    if (count > 0) {
      _showMessage(
        '술자리 시간 밖의 도착·퇴장 시각 $count개를 \'시작부터\'/\'끝까지\'로 맞췄어요.',
      );
    }
  }

  Future<void> _pickJoinTime(_EditableParticipant participant) async {
    final start = _sessionStart;
    final end = _sessionEnd;
    final pick = await showSessionTimePicker(
      context: context,
      initialTime: participant.joinTime.value ??
          (start == null ? TimeOfDay.now() : TimeOfDay.fromDateTime(start)),
      sessionBoundLabel: start == null
          ? '술자리 시작부터'
          : '술자리 시작 시각 (${_formatTime(start)})',
    );
    if (pick == null || !mounted) return;
    final time = pick.time;
    if (time == null) {
      participant.setJoinTime(null);
      return;
    }
    if (start != null && end != null) {
      final position = sessionPositionOf(time, start, end);
      if (position == SessionPosition.beforeStart ||
          minutesFromSessionStart(time, start) == 0) {
        participant.setJoinTime(null);
        if (position == SessionPosition.beforeStart) {
          _showMessage(
            '술자리 시작(${_formatTime(start)}) 전이라 \'시작부터\'로 맞췄어요.',
          );
        }
        return;
      }
      if (position == SessionPosition.afterEnd) {
        _showMessage('도착 시각은 술자리 종료(${_formatTime(end)}) 전이어야 해요.');
        return;
      }
    }
    if (start != null && end != null) {
      final leave = participant.leaveMinutes(start);
      if (leave != null && leave <= minutesFromSessionStart(time, start)) {
        _showMessage('도착 시각은 퇴장 시각보다 빨라야 해요.');
        return;
      }
    }
    participant.setJoinTime(time);
  }

  Future<void> _pickLeaveTime(_EditableParticipant participant) async {
    final start = _sessionStart;
    final end = _sessionEnd;
    final pick = await showSessionTimePicker(
      context: context,
      initialTime: participant.leaveTime.value ??
          (end == null ? TimeOfDay.now() : TimeOfDay.fromDateTime(end)),
      sessionBoundLabel: end == null
          ? '술자리 끝까지'
          : '술자리 종료 시각 (${_formatTime(end)})',
    );
    if (pick == null || !mounted) return;
    final time = pick.time;
    if (time == null) {
      participant.setLeaveTime(null);
      return;
    }
    if (start != null && end != null) {
      final position = sessionPositionOf(time, start, end);
      final length = end.difference(start).inMinutes;
      if (position == SessionPosition.afterEnd ||
          (position == SessionPosition.inside &&
              minutesFromSessionStart(time, start) == length)) {
        participant.setLeaveTime(null);
        if (position == SessionPosition.afterEnd) {
          _showMessage(
            '술자리 종료(${_formatTime(end)}) 이후라 \'끝까지\'로 맞췄어요.',
          );
        }
        return;
      }
      if (position == SessionPosition.beforeStart ||
          minutesFromSessionStart(time, start) == 0) {
        _showMessage('퇴장 시각은 술자리 시작(${_formatTime(start)}) 이후여야 해요.');
        return;
      }
    }
    if (start != null && end != null) {
      final join = participant.joinMinutes(start);
      if (join != null && minutesFromSessionStart(time, start) <= join) {
        _showMessage('퇴장 시각은 도착 시각보다 늦어야 해요.');
        return;
      }
    }
    participant.setLeaveTime(time);
  }

  // 룰렛 시드는 이 화면에서 한 번만 정한다. 결과 화면에서 뒤로 왔다가
  // 다시 가도 당첨자가 바뀌지 않는다.
  final int _rouletteSeed = Random().nextInt(1 << 31);

  Future<void> _goToResult() async {
    final participants = [
      for (final p in _participants) p.toParticipant(isPayer: p.id == _payerId),
    ];

    final calculator = FairSettlementCalculator(
      startedAt: _sessionStart,
      endedAt: _sessionEnd,
      rouletteSeed: _rouletteSeed,
    );

    // 남는 금액이 있으면 결과 화면 전에 룰렛을 돌린다.
    SettlementResult? preview;
    try {
      preview = calculator.calculate(
        items: _items,
        participants: participants,
        receiptTotalAmount: widget.workingSet.totalAmount,
      );
    } on SettlementInputException {
      preview = null; // 결과 화면이 오류를 보여준다.
    }
    final winnerId = preview?.remainderPayerId;
    if (preview != null &&
        winnerId != null &&
        preview.rouletteCandidateIds.length > 1) {
      final candidates = preview.rouletteCandidateIds;
      final nameById = {for (final p in participants) p.id: p.name};
      final confirmed = await showRouletteDialog(
        context,
        names: [for (final id in candidates) nameById[id] ?? ''],
        winnerIndex: candidates.indexOf(winnerId),
        amount: preview.remainder,
      );
      if (!confirmed || !mounted) return;
    }
    if (!mounted) return;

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
              endTime: _endTime,
              onPickStart: _pickStartTime,
              onPickEnd: _pickEndTime,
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
            for (final problem in [
              ..._timeProblems,
              ..._checkProblems,
              if (_payerAccountProblem != null) '결제자 계좌번호를 확인해주세요.',
            ])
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
    : addedByHost = true,
      edited = {},
      name = TextEditingController(),
      joinTime = ValueNotifier<TimeOfDay?>(null),
      leaveTime = ValueNotifier<TimeOfDay?>(null),
      ateFood = ValueNotifier<bool>(true),
      drankAlcohol = ValueNotifier<bool>(false),
      drankBeverage = ValueNotifier<bool>(false),
      beverageCount = ValueNotifier<int>(0),
      bankName = TextEditingController(),
      accountHolder = TextEditingController(),
      accountNumber = TextEditingController();

  /// 모임방에서 넘어온 참여자로 채운다. 서버의 정확한 도착·퇴장 시각은
  /// 그대로 넘기고, 화면에는 시:분으로 보여준다.
  _EditableParticipant.from(Participant participant)
    : id = participant.id,
      addedByHost = participant.addedByHost,
      edited = {...participant.editedFields},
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
      beverageCount = ValueNotifier<int>(
        participant.beverageCount > 0 ? participant.beverageCount : 0,
      ),
      bankName = TextEditingController(),
      accountHolder = TextEditingController(),
      accountNumber = TextEditingController(),
      _serverArrivedAt = participant.arrivedAt,
      _serverLeftAt = participant.leftAt;

  final String id;

  /// 총무가 이 화면에서 추가한 참여자인지(모임방 참여자가 아님).
  final bool addedByHost;

  /// 총무가 직접 고친 칸([ParticipantField]). 재정산 때 이 칸만 유지한다.
  final Set<String> edited;

  final TextEditingController name;
  final ValueNotifier<TimeOfDay?> joinTime;
  final ValueNotifier<TimeOfDay?> leaveTime;
  DateTime? _serverArrivedAt;
  DateTime? _serverLeftAt;
  final ValueNotifier<bool> ateFood;
  final ValueNotifier<bool> drankAlcohol;
  final ValueNotifier<bool> drankBeverage;

  /// 마신 음료수 개수. [drankBeverage]일 때만 쓰고, 0이면 개수를 안 적은 것.
  final ValueNotifier<int> beverageCount;

  /// 결제자로 선택됐을 때만 화면에 보여주는 임시 계좌 정보 입력칸
  /// (PayerAccountSection). 결제자가 아니면 값이 비어 있어도 무방하다.
  final TextEditingController bankName;
  final TextEditingController accountHolder;
  final TextEditingController accountNumber;

  bool get isValid => name.text.trim().isNotEmpty;

  String get displayName {
    final trimmed = name.text.trim();
    return trimmed.isEmpty ? '(이름 없음)' : trimmed;
  }

  /// 술자리 시작부터 도착까지 몇 분인지. '시작부터'면 null.
  int? joinMinutes(DateTime start) {
    final exact = _serverArrivedAt;
    if (exact != null) return exact.difference(start).inMinutes;
    final time = joinTime.value;
    return time == null ? null : minutesFromSessionStart(time, start);
  }

  /// 술자리 시작부터 퇴장까지 몇 분인지. '끝까지'면 null.
  int? leaveMinutes(DateTime start) {
    final exact = _serverLeftAt;
    if (exact != null) return exact.difference(start).inMinutes;
    final time = leaveTime.value;
    return time == null ? null : minutesFromSessionStart(time, start);
  }

  /// 모임방 버튼으로 기록된 도착·퇴장 시각을 그대로 쓰고 있는지.
  bool get hasRecordedArrival => _serverArrivedAt != null;
  bool get hasRecordedLeave => _serverLeftAt != null;

  /// null이면 '도착 (시작부터)'. 모임방 기록 대신 이 값을 쓴다.
  /// [byHost]가 false면 화면 표시를 맞춘 것이라 총무 수정으로 치지 않는다.
  void setJoinTime(TimeOfDay? time, {bool byHost = true}) {
    if (byHost) edited.add(ParticipantField.arrival);
    _serverArrivedAt = null;
    joinTime.value = time;
  }

  /// null이면 '퇴장 (끝까지)'. 모임방 기록 대신 이 값을 쓴다.
  void setLeaveTime(TimeOfDay? time, {bool byHost = true}) {
    if (byHost) edited.add(ParticipantField.leave);
    _serverLeftAt = null;
    leaveTime.value = time;
  }

  /// 술자리 시작 전(또는 정각) 도착은 '시작부터', 종료 후(또는 정각) 퇴장은
  /// '끝까지'로 바꾼다. 계산 결과는 같고 화면 표시만 정확해진다. 바꾼 개수를
  /// 돌려준다.
  int clampToSession(DateTime? start, DateTime? end) {
    if (start == null) return 0;
    var count = 0;

    final arrived = _serverArrivedAt;
    final join = joinTime.value;
    final joinAtOrBeforeStart = arrived != null
        ? !arrived.isAfter(start)
        : join != null &&
              end != null &&
              (sessionPositionOf(join, start, end) ==
                      SessionPosition.beforeStart ||
                  minutesFromSessionStart(join, start) == 0);
    if (joinAtOrBeforeStart) {
      setJoinTime(null, byHost: false);
      count++;
    }

    if (end != null) {
      final left = _serverLeftAt;
      final leave = leaveTime.value;
      final leaveAtOrAfterEnd = left != null
          ? !left.isBefore(end)
          : leave != null &&
                (sessionPositionOf(leave, start, end) ==
                        SessionPosition.afterEnd ||
                    minutesFromSessionStart(leave, start) ==
                        end.difference(start).inMinutes);
      if (leaveAtOrAfterEnd) {
        setLeaveTime(null, byHost: false);
        count++;
      }
    }
    return count;
  }

  void addListener(VoidCallback listener) {
    // 저장보다 먼저 '총무가 이름을 고쳤다'를 기록한다.
    final originalName = name.text;
    name.addListener(() {
      if (name.text != originalName) edited.add(ParticipantField.name);
    });
    name.addListener(listener);
    joinTime.addListener(listener);
    leaveTime.addListener(listener);
    // 총무가 시각을 직접 고치면 서버 기록 대신 고친 값을 쓴다.
    joinTime.addListener(() => _serverArrivedAt = null);
    leaveTime.addListener(() => _serverLeftAt = null);
    ateFood.addListener(listener);
    drankAlcohol.addListener(listener);
    drankBeverage.addListener(listener);
    beverageCount.addListener(listener);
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
    beverageCount: drankBeverage.value ? beverageCount.value : 0,
    isPayer: isPayer,
    bankAccount: isPayer ? _bankAccountOrNull : null,
    editedFields: {...edited},
    addedByHost: addedByHost,
  );

  void dispose() {
    name.dispose();
    joinTime.dispose();
    leaveTime.dispose();
    ateFood.dispose();
    drankAlcohol.dispose();
    drankBeverage.dispose();
    beverageCount.dispose();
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
                      onTap: () {
                        participant.edited.add(ParticipantField.food);
                        participant.ateFood.value = !value;
                      },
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
                      onTap: () {
                        participant.edited.add(ParticipantField.alcohol);
                        participant.drankAlcohol.value = !value;
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: participant.drankBeverage,
                    builder: (context, value, _) => _ToggleOption(
                      icon: Icons.local_drink,
                      label: '음료',
                      selected: value,
                      onTap: () {
                        participant.edited.add(ParticipantField.beverage);
                        participant.drankBeverage.value = !value;
                      },
                    ),
                  ),
                ),
              ],
            ),
            ValueListenableBuilder<bool>(
              valueListenable: participant.drankBeverage,
              builder: (context, drank, _) {
                if (!drank) return const SizedBox.shrink();
                return ValueListenableBuilder<int>(
                  valueListenable: participant.beverageCount,
                  builder: (context, count, _) => Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        Text(
                          count > 0 ? '마신 음료수' : '마신 음료수 개수를 적어 주세요',
                          style: TextStyle(
                            fontSize: 13,
                            color: count > 0
                                ? AppColors.textSecondary
                                : Theme.of(context).colorScheme.error,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: '음료수 1개 빼기',
                          visualDensity: VisualDensity.compact,
                          onPressed: count > 0
                              ? () {
                                  participant.edited
                                      .add(ParticipantField.beverage);
                                  participant.beverageCount.value = count - 1;
                                }
                              : null,
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text(
                          '$count개',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        IconButton(
                          tooltip: '음료수 1개 더하기',
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            participant.edited.add(ParticipantField.beverage);
                            participant.beverageCount.value = count + 1;
                          },
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    ),
                  ),
                );
              },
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

/// 술자리 시작·종료 시각. 종료는 영수증 결제 시각이 있으면 그 값을, 없으면
/// 총무가 고른 값을 쓴다. 시작은 모임방 기록이 있으면 그 값을, 없으면 총무가
/// 고른 값을 쓴다.
class _SessionTimeCard extends StatelessWidget {
  const _SessionTimeCard({
    required this.paidAt,
    required this.fixedStart,
    required this.startTime,
    required this.endTime,
    required this.onPickStart,
    required this.onPickEnd,
  });

  final DateTime? paidAt;
  final DateTime? fixedStart;
  final TimeOfDay? startTime;
  final TimeOfDay? endTime;
  final VoidCallback onPickStart;
  final VoidCallback onPickEnd;

  @override
  Widget build(BuildContext context) {
    final paid = paidAt;
    final start = fixedStart;
    final buttonStyle = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 40),
      padding: const EdgeInsets.symmetric(horizontal: 14),
    );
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
                  style: buttonStyle,
                ),
              ),
            const SizedBox(height: 6),
            if (paid != null)
              Text(
                '종료  ${TimeOfDay.fromDateTime(paid).format(context)} (영수증 결제 시각)',
                style: const TextStyle(color: AppColors.textPrimary),
              )
            else ...[
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: onPickEnd,
                  icon: const Icon(Icons.stop, size: 18),
                  label: Text(
                    endTime == null
                        ? '종료 시각 입력'
                        : '종료  ${endTime!.format(context)} (직접 입력)',
                  ),
                  style: buttonStyle,
                ),
              ),
              if (endTime == null) ...[
                const SizedBox(height: 6),
                const Text(
                  '영수증에 결제 시각이 없어요. 종료 시각을 입력해야 참석 시간에 '
                  '따라 나눠요. 비워 두면 참석 시간과 관계없이 계산합니다.',
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// 정산을 다시 열 때 임시 저장된 참여자([draft])와 모임방의 최신 기록
/// ([room])을 합친다.
///
/// - 모임방 참여자: 총무가 고친 칸([Participant.editedFields])은 임시 저장값,
///   나머지 칸은 모임방 최신 값. 결제자 계좌는 임시 저장값을 쓴다.
/// - 총무가 추가한 참여자: 그대로 둔다.
/// - 모임방에서 나간 참여자: 뺀다.
/// - 새로 들어온 모임방 참여자: 총무가 지운 사람([removedIds])이 아니면 뒤에 붙인다.
List<Participant> mergeRoomIntoDraft({
  required List<Participant> room,
  required List<Participant> draft,
  Set<String> removedIds = const {},
}) {
  final roomById = {for (final p in room) p.id: p};
  final merged = <Participant>[];
  for (final saved in draft) {
    final latest = roomById[saved.id];
    if (latest == null) {
      if (saved.addedByHost) merged.add(saved);
      continue;
    }
    bool keep(String field) => saved.editedFields.contains(field);
    final keepArrival = keep(ParticipantField.arrival);
    final keepLeave = keep(ParticipantField.leave);
    final keepBeverage = keep(ParticipantField.beverage);
    merged.add(
      Participant(
        id: saved.id,
        name: keep(ParticipantField.name) ? saved.name : latest.name,
        joinTime: keepArrival ? saved.joinTime : latest.joinTime,
        arrivedAt: keepArrival ? saved.arrivedAt : latest.arrivedAt,
        leaveTime: keepLeave ? saved.leaveTime : latest.leaveTime,
        leftAt: keepLeave ? saved.leftAt : latest.leftAt,
        ateFood: keep(ParticipantField.food) ? saved.ateFood : latest.ateFood,
        drankAlcohol: keep(ParticipantField.alcohol)
            ? saved.drankAlcohol
            : latest.drankAlcohol,
        drankBeverage:
            keepBeverage ? saved.drankBeverage : latest.drankBeverage,
        beverageCount:
            keepBeverage ? saved.beverageCount : latest.beverageCount,
        isPayer: saved.isPayer,
        bankAccount: saved.bankAccount,
        editedFields: saved.editedFields,
      ),
    );
  }
  final known = {for (final p in draft) p.id, ...removedIds};
  for (final p in room) {
    if (!known.contains(p.id)) merged.add(p);
  }
  return merged;
}

/// 영수증 단계에서 항목을 고친 뒤 참여자 입력으로 다시 왔을 때, 이전에
/// 해 둔 개인 주문 배정을 같은 항목에 다시 붙인다. 같은 id, 없으면 이름·금액·
/// 수량·분류가 모두 같은 항목을 같은 항목으로 본다. 맞는 항목이 없으면
/// 배정 없이 둔다.
List<SettlementItem> carryOverAssignments(
  List<SettlementItem> current,
  List<SettlementItem> previous,
) {
  final unused = List.of(previous);
  SettlementItem? takeMatch(SettlementItem item) {
    var index = unused.indexWhere((old) => old.id == item.id);
    if (index < 0) {
      index = unused.indexWhere(
        (old) =>
            old.name.trim() == item.name.trim() &&
            old.price == item.price &&
            old.quantity == item.quantity &&
            old.category == item.category,
      );
    }
    return index < 0 ? null : unused.removeAt(index);
  }

  return [
    for (final item in current)
      () {
        final match = takeMatch(item);
        if (match == null || match.assignments.isEmpty) return item;
        return item.copyWith(assignments: match.assignments);
      }(),
  ];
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
