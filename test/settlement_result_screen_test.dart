// 정산 결과 화면의 결제자/송금 관련 기능을 검증하는 위젯 테스트.
// 실제 Gemini 호출이나 Firebase 없이, DemoSettlementCalculator(기존 계산
// 로직은 그대로 둔다)와 메모리 송금 상태 저장소만으로 확인한다.
//
// 참여자 3명 이상 + 요약 카드 + 분류별 합계까지 모두 보여주면 기본 테스트
// 화면(800x600)보다 내용이 길어진다. ListView 뷰포트 밖으로 밀려난 위젯은
// 기본 Finder가 찾지 못하므로(participant_input_screen_test.dart와 같은
// 이유), 화면을 충분히 키워 스크롤 없이 모든 위젯이 뷰포트 안에 들어오게
// 한다.
import 'package:fair_split/models/settlement_models.dart';
import 'package:fair_split/screens/settlement_result_screen.dart';
import 'package:fair_split/services/payment_status_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 음식 10,000원을 Alice(결제자)·Bob 둘이 나눠 먹고(5,000원씩),
  // Carol은 음식을 먹지 않아 부담액이 0원이 되는 시나리오.
  // → 송금 대상은 Bob 한 명만 남아야 한다(결제자 Alice, 0원인 Carol 제외).
  final items = [
    SettlementItem(
      id: 'food-1',
      name: '삼겹살',
      price: 10000,
      quantity: 1,
      category: ItemCategory.food,
    ),
  ];

  const alice = Participant(
    id: 'alice',
    name: 'Alice',
    isPayer: true,
    bankAccount: BankAccount(
      bankName: '한국은행',
      accountHolder: 'Alice Lee',
      accountNumber: '123-456-789',
    ),
  );
  const bob = Participant(id: 'bob', name: 'Bob');
  const carol = Participant(id: 'carol', name: 'Carol', ateFood: false);

  final participants = [alice, bob, carol];

  Widget buildScreen(PaymentStatusStore store, {List<Participant>? overrideParticipants}) {
    return MaterialApp(
      home: SettlementResultScreen(
        items: items,
        participants: overrideParticipants ?? participants,
        paymentStatusStore: store,
      ),
    );
  }

  testWidgets('결제자 배지는 결제자에게만 보이고, 송금 대상은 결제자·0원 부담자를 제외한 인원만 남는다', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1080, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(buildScreen(InMemoryPaymentStatusStore()));
    await tester.pump();

    expect(find.text('결제자'), findsOneWidget);
    // 송금 정보 보기·완료 체크 버튼은 Bob에게만 보여야 한다(Alice·Carol 제외).
    expect(find.text('송금 정보 보기'), findsOneWidget);
    expect(find.text('송금 완료 체크'), findsOneWidget);
    expect(find.text('0/1명 완료'), findsOneWidget);
  });

  testWidgets('송금 완료를 체크하면 진행률이 올라가고, 다시 취소하면 원래대로 돌아간다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1080, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(buildScreen(InMemoryPaymentStatusStore()));
    await tester.pump();

    await tester.tap(find.text('송금 완료 체크'));
    await tester.pump();

    expect(find.text('1/1명 완료'), findsOneWidget);
    expect(find.text('완료 취소'), findsOneWidget);

    await tester.tap(find.text('완료 취소'));
    await tester.pump();

    expect(find.text('0/1명 완료'), findsOneWidget);
    expect(find.text('송금 완료 체크'), findsOneWidget);
  });

  testWidgets('송금 정보 팝업은 결제자 이름·은행·계좌번호·보낼 금액을 보여주고, 계좌번호를 복사할 수 있다', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1080, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // 실제 클립보드 플러그인은 테스트 환경에 없어 Clipboard.setData 호출이
    // 끝나지 않고 멈춘다(receipt_flow_test.dart가 겪는 것과 같은 종류의
    // 무한 대기). 'flutter/platform' 채널을 직접 흉내 내 바로 응답하게 한다.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall methodCall) async {
        if (methodCall.method == 'Clipboard.setData') return null;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(buildScreen(InMemoryPaymentStatusStore()));
    await tester.pump();

    await tester.tap(find.text('송금 정보 보기'));
    await tester.pumpAndSettle();

    expect(find.text('송금 정보'), findsOneWidget);
    // 바탕 화면(정산 결과)에도 "Alice"가 보이므로, 팝업 내용으로 범위를
    // 좁혀서 확인한다.
    final dialog = find.byType(BottomSheet);
    expect(find.descendant(of: dialog, matching: find.text('Alice')), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('한국은행')), findsOneWidget);
    expect(
      find.descendant(of: dialog, matching: find.text('123-456-789')),
      findsOneWidget,
    );
    // Bob의 부담액(5,000원)이 보낼 금액으로 보여야 한다.
    expect(find.descendant(of: dialog, matching: find.text('5,000원')), findsOneWidget);

    await tester.tap(find.text('계좌번호 복사'));
    await tester.pump();

    expect(find.text('계좌번호를 복사했습니다.'), findsOneWidget);

    await tester.tap(find.byTooltip('닫기'));
    await tester.pumpAndSettle();

    expect(find.text('송금 정보'), findsNothing);
  });

  testWidgets('결제자의 계좌 정보가 없으면 실제 계좌번호 대신 미등록 안내를 보여준다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1080, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const aliceWithoutAccount = Participant(id: 'alice', name: 'Alice', isPayer: true);

    await tester.pumpWidget(
      buildScreen(
        InMemoryPaymentStatusStore(),
        overrideParticipants: [aliceWithoutAccount, bob, carol],
      ),
    );
    await tester.pump();

    await tester.tap(find.text('송금 정보 보기'));
    await tester.pumpAndSettle();

    expect(find.textContaining('계좌 정보가 등록되지 않았습니다'), findsOneWidget);
    expect(find.text('한국은행'), findsNothing);
  });

  testWidgets('결제자가 지정되지 않으면 송금 기능 대신 안내만 보여준다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1080, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const aliceNotPayer = Participant(id: 'alice', name: 'Alice');

    await tester.pumpWidget(
      buildScreen(
        InMemoryPaymentStatusStore(),
        overrideParticipants: [aliceNotPayer, bob, carol],
      ),
    );
    await tester.pump();

    expect(find.textContaining('결제자가 지정되지 않아'), findsOneWidget);
    expect(find.text('송금 정보 보기'), findsNothing);
  });

  testWidgets('화면을 벗어났다가 같은 정산으로 다시 들어오면 송금 완료 상태가 유지된다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1080, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final sharedStore = InMemoryPaymentStatusStore();

    await tester.pumpWidget(buildScreen(sharedStore));
    await tester.pump();

    await tester.tap(find.text('송금 완료 체크'));
    await tester.pump();
    expect(find.text('1/1명 완료'), findsOneWidget);

    // 다른 화면으로 이동했다가(이전 화면 dispose) 같은 품목·참여자 구성으로
    // 다시 들어온 상황을 흉내 낸다: 완전히 새 위젯 트리를 만든다.
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump();

    await tester.pumpWidget(buildScreen(sharedStore));
    await tester.pump();

    // 다시 체크하지 않아도 이미 완료 상태로 보여야 한다.
    expect(find.text('1/1명 완료'), findsOneWidget);
    expect(find.text('완료 취소'), findsOneWidget);
  });

  testWidgets('품목·참여자 구성이 다른 정산은 송금 완료 상태가 서로 섞이지 않는다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1080, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final sharedStore = InMemoryPaymentStatusStore();

    await tester.pumpWidget(buildScreen(sharedStore));
    await tester.pump();
    await tester.tap(find.text('송금 완료 체크'));
    await tester.pump();
    expect(find.text('1/1명 완료'), findsOneWidget);

    // 완전히 다른 품목·참여자 id로 구성된 별개의 정산.
    final otherItems = [
      SettlementItem(
        id: 'food-2',
        name: '냉면',
        price: 8000,
        quantity: 1,
        category: ItemCategory.food,
      ),
    ];
    const payer2 = Participant(id: 'dave', name: 'Dave', isPayer: true);
    const guest2 = Participant(id: 'erin', name: 'Erin');

    // 실제 앱에서는 Navigator.push로 화면을 옮길 때마다 새 State가
    // 만들어진다. pumpWidget을 곧바로 다시 호출하면(같은 위치에 같은 위젯
    // 타입) State가 재사용될 수 있으므로, 중간에 다른 화면을 끼워 넣어
    // 이전 State를 확실히 버리고 다시 만들게 한다.
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump();

    await tester.pumpWidget(
      MaterialApp(
        home: SettlementResultScreen(
          items: otherItems,
          participants: [payer2, guest2],
          paymentStatusStore: sharedStore,
        ),
      ),
    );
    await tester.pump();

    // 이전 정산의 완료 상태가 새 정산으로 넘어오지 않아야 한다.
    expect(find.text('0/1명 완료'), findsOneWidget);
    expect(find.text('송금 완료 체크'), findsOneWidget);
  });
}
