// 정산 취소 후 다시 정산할 때, 총무가 고친 칸은 유지하고 나머지는 모임방
// 최신 기록으로 채우는지 확인한다.
import 'package:fair_split/models/settlement_models.dart';
import 'package:fair_split/screens/participant_input_screen.dart';
import 'package:fair_split/services/settlement_draft_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t1 = DateTime(2026, 12, 9, 19, 0);
  final t2 = DateTime(2026, 12, 9, 21, 0);
  final t3 = DateTime(2026, 12, 9, 22, 0);

  test('총무가 고친 칸만 유지하고 나머지는 모임방 최신 값을 쓴다', () {
    final draft = [
      Participant(
        id: 'a',
        name: '기환',
        arrivedAt: t1,
        isPayer: true,
        bankAccount: const BankAccount(
          bankName: '국민',
          accountHolder: '기환',
          accountNumber: '123456789012',
        ),
      ),
      const Participant(
        id: 'b',
        name: '지인',
        leaveTime: TimeOfDay(hour: 20, minute: 30),
        drankAlcohol: true,
        editedFields: {ParticipantField.leave, ParticipantField.alcohol},
      ),
    ];
    final room = [
      Participant(id: 'a', name: '기환', arrivedAt: t1, drankAlcohol: true),
      Participant(
        id: 'b',
        name: '지인',
        leftAt: t2,
        drankBeverage: true,
        beverageCount: 2,
      ),
    ];

    final merged = mergeRoomIntoDraft(room: room, draft: draft);

    final a = merged.firstWhere((p) => p.id == 'a');
    expect(a.drankAlcohol, isTrue); // 안 고친 칸은 모임방 최신
    expect(a.bankAccount?.accountNumber, '123456789012'); // 결제자 계좌 유지
    expect(a.isPayer, isTrue);

    final b = merged.firstWhere((p) => p.id == 'b');
    expect(b.leaveTime, const TimeOfDay(hour: 20, minute: 30)); // 총무 수정
    expect(b.leftAt, isNull);
    expect(b.drankAlcohol, isTrue); // 총무 수정
    expect(b.drankBeverage, isTrue); // 모임방 최신
    expect(b.beverageCount, 2);
  });

  test('총무가 추가한 사람은 남기고, 나간 사람은 빼고, 새로 온 사람은 붙인다', () {
    final draft = [
      const Participant(id: 'a', name: 'A'),
      const Participant(id: 'left', name: '나간 사람'),
      const Participant(id: 'local', name: '총무 추가', addedByHost: true),
    ];
    final room = [
      const Participant(id: 'a', name: 'A'),
      Participant(id: 'new', name: '새 참여자', arrivedAt: t3),
      const Participant(id: 'removed', name: '총무가 지운 사람'),
    ];

    final merged = mergeRoomIntoDraft(
      room: room,
      draft: draft,
      removedIds: {'removed'},
    );

    expect([for (final p in merged) p.id], ['a', 'local', 'new']);
  });

  test('수정 표시와 지운 참여자 목록은 임시 저장 후에도 남는다', () {
    final draft = ParticipantInputDraft(
      workingSet: ReceiptWorkingSet(items: const []),
      participants: const [
        Participant(
          id: 'b',
          name: 'B',
          drankBeverage: true,
          beverageCount: 3,
          editedFields: {ParticipantField.arrival},
          addedByHost: true,
        ),
      ],
      removedParticipantIds: const {'x'},
    );

    final restored = ParticipantInputDraft.fromJson(draft.toJson())!;

    final b = restored.participants.single;
    expect(b.editedFields, {ParticipantField.arrival});
    expect(b.addedByHost, isTrue);
    expect(b.beverageCount, 3);
    expect(restored.removedParticipantIds, {'x'});
  });

  testWidgets('정산 화면을 다시 열면 합친 값으로 채우고 임시 저장한다', (tester) async {
    final store = _RecordingStore();
    final start = DateTime(2026, 12, 9, 19, 0);
    final saved = ParticipantInputDraft(
      workingSet: ReceiptWorkingSet(
        items: [
          SettlementItem(
            id: 'i1',
            name: '하이볼',
            price: 16000,
            quantity: 3,
            category: ItemCategory.personalOrder,
            assignments: const [
              PersonalOrderAssignment(participantId: 'a', quantity: 1),
              PersonalOrderAssignment(participantId: 'gone', quantity: 1),
            ],
          ),
        ],
      ),
      participants: const [
        Participant(id: 'a', name: '기환', isPayer: true),
        Participant(
          id: 'b',
          name: '지인',
          drankAlcohol: true,
          editedFields: {ParticipantField.alcohol},
        ),
        Participant(id: 'gone', name: '나간 사람'),
      ],
      payerId: 'a',
      endTime: const TimeOfDay(hour: 22, minute: 0),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ParticipantInputScreen(
          workingSet: saved.workingSet,
          startedAt: start,
          restoredDraft: saved,
          draftStore: store,
          personalOrderHints: const {
            'c': ['하이볼'],
          },
          initialParticipants: const [
            Participant(id: 'a', name: '기환'),
            Participant(id: 'b', name: '지인', ateFood: false),
            Participant(id: 'c', name: '새 참여자'),
          ],
        ),
      ),
    );
    await tester.pump();

    final latest = store.latest!;
    expect([for (final p in latest.participants) p.id], ['a', 'b', 'c']);
    final b = latest.participants[1];
    expect(b.drankAlcohol, isTrue); // 총무가 고친 칸 유지
    expect(b.ateFood, isFalse); // 모임방 최신
    expect(latest.payerId, 'a');
    expect(latest.endTime, const TimeOfDay(hour: 22, minute: 0));
    // 나간 사람에게 배정된 수량은 풀리고 총무 배정은 남는다.
    // 새로 온 사람은 모임방에 적은 개인 주문만큼 미리 배정된다.
    final assignments = latest.workingSet.items.single.assignments;
    expect([for (final x in assignments) x.participantId], ['a', 'c']);
  });
}

class _RecordingStore extends SettlementDraftStore {
  ParticipantInputDraft? latest;

  @override
  Future<({ReceiptDraft? receipt, ParticipantInputDraft? participantInput})>
  load() async => (receipt: null, participantInput: latest);

  @override
  void saveReceipt(ReceiptDraft? draft) {}

  @override
  void saveParticipantInput(ParticipantInputDraft? draft) => latest = draft;

  @override
  Future<void> clear() async => latest = null;
}
