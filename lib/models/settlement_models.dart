// 정산(참여자 입력 ~ 결과 화면) 흐름에서 쓰는 데이터 모델.
//
// Gemini 분석 결과(ReceiptAnalysis/ReceiptItem/ReceiptItemCategory, 분류 3종)와는
// 별개로, 정산 화면은 '개인 주문'을 포함한 4종 분류([ItemCategory])를 쓴다.
// gemini_receipt_service.dart는 읽기만 하고 수정하지 않는다.
import 'package:flutter/material.dart' show TimeOfDay;

import '../services/gemini_receipt_service.dart';

int _localIdCounter = 0;

/// 영수증 품목/참여자 id로 쓸 새 로컬 id를 발급한다.
String generateLocalId() {
  _localIdCounter += 1;
  return '${DateTime.now().microsecondsSinceEpoch}_$_localIdCounter';
}

/// 정산 화면에서 쓰는 품목 분류. Gemini가 내놓는 3종 분류와 달리
/// '개인 주문'이 추가된 정산 전용 분류다.
enum ItemCategory {
  food,
  regularAlcohol,
  premiumAlcohol,
  beverage,
  personalOrder;

  String get label {
    switch (this) {
      case ItemCategory.food:
        return '음식';
      case ItemCategory.regularAlcohol:
        return '일반주류';
      case ItemCategory.premiumAlcohol:
        return '고가주류';
      case ItemCategory.beverage:
        return '음료';
      case ItemCategory.personalOrder:
        return '개인 주문';
    }
  }
}

/// Gemini의 3종 분류를 정산용 [ItemCategory]로 변환한다.
ItemCategory fromGeminiCategory(ReceiptItemCategory category) {
  switch (category) {
    case ReceiptItemCategory.food:
      return ItemCategory.food;
    case ReceiptItemCategory.regularAlcohol:
      return ItemCategory.regularAlcohol;
    case ReceiptItemCategory.premiumAlcohol:
      return ItemCategory.premiumAlcohol;
    case ReceiptItemCategory.beverage:
      return ItemCategory.beverage;
  }
}

/// '개인 주문' 항목의 수량 중 일부를 특정 참여자에게 배정한 내역.
///
/// 같은 메뉴를 여러 참여자가 수량을 나눠 주문했을 때(예: 파인애플맥주 3잔
/// 중 2잔은 참여자 A, 1잔은 참여자 B) 품목 하나에 여러 배정이 함께 있을 수
/// 있다.
class PersonalOrderAssignment {
  const PersonalOrderAssignment({
    required this.participantId,
    required this.quantity,
  });

  final String participantId;
  final int quantity;
}

/// 정산 화면에서 다루는 영수증 품목 한 줄.
class SettlementItem {
  SettlementItem({
    required this.id,
    required this.name,
    required this.price,
    required this.quantity,
    required this.category,
    List<PersonalOrderAssignment>? assignments,
  }) : assignments = assignments ?? const [];

  final String id;
  final String name;

  /// 단가가 아니라 해당 품목 줄의 합계 금액.
  final int price;
  final int quantity;
  final ItemCategory category;

  /// [ItemCategory.personalOrder]일 때, 수량을 나눠 부담할 참여자별 배정
  /// 내역. 그 외 분류에서는 항상 빈 목록이다.
  final List<PersonalOrderAssignment> assignments;

  /// 지금까지 배정된 수량의 합.
  int get assignedQuantity =>
      assignments.fold(0, (sum, assignment) => sum + assignment.quantity);

  /// 품목의 전체 수량이 참여자들에게 정확히 다 배정됐는지.
  /// 개인 주문이 아니면 항상 true다(배정이 필요 없으므로).
  bool get isFullyAssigned =>
      category != ItemCategory.personalOrder || assignedQuantity == quantity;

  SettlementItem copyWith({
    String? name,
    int? price,
    int? quantity,
    ItemCategory? category,
    List<PersonalOrderAssignment>? assignments,
  }) {
    return SettlementItem(
      id: id,
      name: name ?? this.name,
      price: price ?? this.price,
      quantity: quantity ?? this.quantity,
      category: category ?? this.category,
      assignments: assignments ?? this.assignments,
    );
  }
}

/// [amount]를 [count]개로 1원 단위까지 정확히 나눈다. 나머지는 앞에서부터
/// 1원씩 더 받으며, 반환값의 합은 항상 [amount]와 같다.
///
/// '개인 주문' 품목의 줄 합계를 수량 단위로 나눠, 참여자별 배정 수량에
/// 비례한 금액을 계산하는 데 쓴다(음식/일반 주류/고가 주류를 참여자 수로
/// 나누는 기존 로직과는 별개다).
List<int> splitAmountByQuantity(int amount, int count) {
  if (count <= 0) return const [];
  final base = amount ~/ count;
  final remainder = amount % count;
  return List.generate(count, (index) => base + (index < remainder ? 1 : 0));
}

/// Gemini 분석(혹은 수정) 결과를 정산 화면으로 넘기기 위한 중간 결과물.
///
/// 영수증 수정 화면과 직접 입력 화면이 공통으로 돌려주는 타입이다.
class ReceiptWorkingSet {
  const ReceiptWorkingSet({required this.items, this.totalAmount, this.paidAt});

  final List<SettlementItem> items;
  final int? totalAmount;
  final DateTime? paidAt;
}

/// [ReceiptWorkingSet]을 로컬 보관함(ReceiptStorageService) 저장용
/// [ReceiptAnalysis]로 변환한다.
///
/// 로컬 보관함은 Gemini 분류 3종만 지원하므로, category에는 '개인 주문'을
/// '음식'으로 저장한다. 다만 [ReceiptItem.isPersonalOrder]에 실제 분류를
/// 별도로 남겨 두어, 저장된 영수증으로 다시 정산할 때
/// ([fromArchivedReceiptAnalysis]) '개인 주문' 분류를 복원할 수 있게 한다.
ReceiptAnalysis toArchivedReceiptAnalysis(ReceiptWorkingSet workingSet) {
  return ReceiptAnalysis(
    items: [
      for (final item in workingSet.items)
        ReceiptItem(
          name: item.name,
          price: item.price,
          quantity: item.quantity,
          category: _toGeminiCategory(item.category),
          isPersonalOrder: item.category == ItemCategory.personalOrder,
        ),
    ],
    paidAt: workingSet.paidAt,
    totalAmount: workingSet.totalAmount,
  );
}

/// 저장된 영수증([ReceiptAnalysis])을 Gemini를 다시 호출하지 않고
/// [ReceiptWorkingSet]으로 되돌린다. 저장된 사진은 그대로 두고, 메뉴명·가격
/// (항목 합계)·수량·분류('개인 주문' 포함)를 그대로 가져와 참여자 입력
/// 화면으로 바로 이동할 수 있게 한다.
///
/// 참여자 배정([SettlementItem.assignments])은 매 정산마다 새로 입력하는
/// 참여자에 종속되므로 복원하지 않는다.
ReceiptWorkingSet fromArchivedReceiptAnalysis(ReceiptAnalysis analysis) {
  return ReceiptWorkingSet(
    items: [
      for (final item in analysis.items)
        SettlementItem(
          id: generateLocalId(),
          name: item.name,
          price: item.price,
          quantity: item.quantity,
          category: item.isPersonalOrder
              ? ItemCategory.personalOrder
              : fromGeminiCategory(item.category),
        ),
    ],
    totalAmount: analysis.totalAmount,
    paidAt: analysis.paidAt,
  );
}

ReceiptItemCategory _toGeminiCategory(ItemCategory category) {
  switch (category) {
    case ItemCategory.food:
    case ItemCategory.personalOrder:
      return ReceiptItemCategory.food;
    case ItemCategory.regularAlcohol:
      return ReceiptItemCategory.regularAlcohol;
    case ItemCategory.premiumAlcohol:
      return ReceiptItemCategory.premiumAlcohol;
    case ItemCategory.beverage:
      return ReceiptItemCategory.beverage;
  }
}

/// 결제자의 계좌 정보.
///
/// 다른 팀원이 구현한 회원가입 화면에서 이미 은행명·예금주·계좌번호를
/// 입력받으므로, 이 프로젝트는 그 값을 외부에서 그대로 전달받아 담는
/// 평범한 데이터 모양만 정의한다(회원가입·계좌 등록 기능을 다시 만들지
/// 않는다). 계좌번호는 은행마다 자릿수·구분자가 달라 문자열로만 다룬다.
class BankAccount {
  const BankAccount({
    required this.bankName,
    required this.accountHolder,
    required this.accountNumber,
  });

  final String bankName;
  final String accountHolder;
  final String accountNumber;

  /// 은행명·예금주·계좌번호가 모두 채워져 있어야 실제로 쓸 수 있는
  /// 계좌 정보로 본다. 하나라도 비어 있으면 "미등록"으로 취급한다.
  bool get isComplete =>
      bankName.trim().isNotEmpty &&
      accountHolder.trim().isNotEmpty &&
      accountNumber.trim().isNotEmpty;
}

/// 모임방에서 정산을 시작했을 때 영수증 화면들을 거쳐 참여자 입력 화면까지
/// 그대로 넘겨주는 모임 정보. 영수증만으로 정산할 때는 null이다.
class MeetingContext {
  const MeetingContext({
    required this.meetingId,
    this.participants = const [],
    this.startedAt,
    this.personalOrderHints = const {},
    this.payerId,
    this.payerAccount,
    this.memberAccounts = const {},
  });

  final String meetingId;

  /// 참여자 이름·도착/퇴장 시각·체크 항목(모임방 기록).
  final List<Participant> participants;

  /// '술자리 시작' 버튼을 누른 시각.
  final DateTime? startedAt;

  /// 참여자 id → 모임방에서 본인이 적은 개인 주문 메뉴명.
  final Map<String, List<String>> personalOrderHints;

  /// 기본 결제자(총무)와 회원가입 때 등록한 계좌.
  final String? payerId;
  final BankAccount? payerAccount;

  /// 참여자 id → 회원가입 때 등록한 계좌. 결제자를 다른 사람으로 바꾸면 그
  /// 사람 계좌를 채운다. 게스트는 없다.
  final Map<String, BankAccount> memberAccounts;
}

/// 정산에 참여하는 사람 한 명.
///
/// 술자리 하나(영수증 한 장)만 다루므로 참여자 한 명당 참여 시간/음식·음주·
/// 음료 여부를 한 번씩만 가진다. 1차·2차는 술자리를 따로 만들어 정산한다.
class Participant {
  const Participant({
    required this.id,
    required this.name,
    this.joinTime,
    this.leaveTime,
    this.arrivedAt,
    this.leftAt,
    this.ateFood = true,
    this.drankAlcohol = false,
    this.drankBeverage = false,
    this.beverageCount = 0,
    this.isPayer = false,
    this.bankAccount,
    this.editedFields = const {},
    this.addedByHost = false,
  });

  final String id;
  final String name;

  /// 도착 시각(시:분). 날짜가 없으므로 계산기가 술자리 날짜에 맞춰 해석한다.
  /// [arrivedAt]이 있으면 그쪽을 우선한다.
  final TimeOfDay? joinTime;

  /// 퇴장 시각(시:분). 비어 있으면 결제 시각까지 있었던 것으로 본다.
  final TimeOfDay? leaveTime;

  /// 서버에 기록된 도착 시각(도착 버튼 로그). [joinTime]보다 우선한다.
  final DateTime? arrivedAt;

  /// 서버에 기록된 퇴장 시각(퇴장 버튼 로그). [leaveTime]보다 우선한다.
  final DateTime? leftAt;

  final bool ateFood;
  final bool drankAlcohol;

  /// 음료수(콜라·사이다 등)를 마셨는지. '음료' 항목은 마신 사람끼리
  /// [beverageCount] 비율로 나눈다.
  final bool drankBeverage;

  /// 마신 음료수 개수. [drankBeverage]인데 0이면 개수를 안 적은 것이라
  /// 정산 전에 적으라고 안내한다.
  final int beverageCount;

  /// 음료수를 마셨다고 했는데 개수를 안 적었는지.
  bool get isMissingBeverageCount => drankBeverage && beverageCount <= 0;

  /// '음료' 항목을 나눌 때 쓰는 가중치. 안 마셨으면 0.
  int get beverageWeight =>
      drankBeverage && beverageCount > 0 ? beverageCount : 0;

  /// 영수증을 먼저 결제한 사람인지. 정산 결과 화면에서 송금 대상(받는
  /// 사람)을 정하는 기준으로만 쓰이고, 정산 계산기의
  /// 계산식에는 영향을 주지 않는다.
  final bool isPayer;

  /// 결제자의 계좌 정보. 결제자가 아니면 보통 null이고, 결제자라도 아직
  /// 입력하지 않았으면 null일 수 있다(계좌 정보가 없어도 정산 자체는
  /// 가능해야 한다).
  final BankAccount? bankAccount;

  /// 총무가 참여자 입력 화면에서 직접 고친 칸([ParticipantField]). 정산을
  /// 취소하고 다시 할 때 이 칸은 총무 값을 유지하고, 나머지는 모임방의 최신
  /// 기록으로 채운다.
  final Set<String> editedFields;

  /// 모임방 참여자가 아니라 총무가 참여자 입력 화면에서 추가한 사람인지.
  final bool addedByHost;
}

/// [Participant.editedFields]에 쓰는 칸 이름.
abstract final class ParticipantField {
  static const name = 'name';
  static const arrival = 'arrival';
  static const leave = 'leave';
  static const food = 'food';
  static const alcohol = 'alcohol';
  static const beverage = 'beverage';
}

/// 참여자 한 명의 정산 결과 상세.
class ParticipantBreakdown {
  const ParticipantBreakdown({
    required this.participantId,
    required this.participantName,
    required this.foodShare,
    required this.regularAlcoholShare,
    required this.premiumAlcoholShare,
    required this.personalOrderShare,
    this.beverageShare = 0,
    this.discountShare = 0,
    this.roundingAdjustment = 0,
    this.attendedMinutes,
  });

  final String participantId;
  final String participantName;
  final int foodShare;
  final int regularAlcoholShare;
  final int premiumAlcoholShare;
  final int personalOrderShare;

  /// '음료' 항목 중 마신 개수만큼의 몫.
  final int beverageShare;

  /// 영수증 총액과 항목 합계의 차이(할인이면 음수)를 부담 비율대로 나눈 몫.
  final int discountShare;

  /// 100원 단위 내림으로 빠진 금액(음수)과 룰렛 당첨 시 더해진 나머지(양수).
  final int roundingAdjustment;

  /// 시간 가중치로 쓴 참석 시간(분). 시간 정보 없이 계산했으면 null.
  final int? attendedMinutes;

  /// 반올림 전 금액(항목 몫 + 할인 몫).
  int get subtotal =>
      foodShare +
      regularAlcoholShare +
      premiumAlcoholShare +
      beverageShare +
      personalOrderShare +
      discountShare;

  int get total => subtotal + roundingAdjustment;
}

/// 정산 계산 전체 결과.
class SettlementResult {
  const SettlementResult({
    required this.breakdowns,
    required this.foodTotal,
    required this.regularAlcoholTotal,
    required this.premiumAlcoholTotal,
    required this.personalOrderTotal,
    this.beverageTotal = 0,
    required this.receiptTotalAmount,
    this.roundingUnit = 1,
    this.remainder = 0,
    this.remainderPayerId,
    this.rouletteCandidateIds = const [],
    this.isTimeWeighted = false,
  });

  final List<ParticipantBreakdown> breakdowns;
  final int foodTotal;
  final int regularAlcoholTotal;
  final int premiumAlcoholTotal;
  final int personalOrderTotal;
  final int beverageTotal;

  /// 영수증(혹은 직접 입력)에 적힌 총액. 없으면 비교 없이 항목 합계만 쓴다.
  final int? receiptTotalAmount;

  /// 개인 부담액을 맞춘 단위(원). 1이면 반올림하지 않은 것.
  final int roundingUnit;

  /// 단위 내림 후 남은 금액. 룰렛 당첨자가 낸다.
  final int remainder;

  /// 룰렛 당첨자 id. 나머지가 0이면 null.
  final String? remainderPayerId;

  /// 룰렛 후보(낼 돈이 있는 참여자) id. 나머지가 0이면 비어 있다.
  final List<String> rouletteCandidateIds;

  /// 참석 시간 가중치를 적용했는지(시간 정보가 없으면 false).
  final bool isTimeWeighted;

  int get itemsGrandTotal =>
      foodTotal +
      regularAlcoholTotal +
      premiumAlcoholTotal +
      beverageTotal +
      personalOrderTotal;

  /// 실제로 걷어야 하는 금액. 영수증 총액이 있으면 그것, 없으면 항목 합계.
  int get payableTotal {
    final receipt = receiptTotalAmount;
    return receipt != null && receipt > 0 ? receipt : itemsGrandTotal;
  }

  int get discountTotal => payableTotal - itemsGrandTotal;

  int get participantsGrandTotal =>
      breakdowns.fold(0, (sum, breakdown) => sum + breakdown.total);

  /// 참여자별 부담액 합계가 실제 결제 금액과 일치하는지.
  bool get isBalanced => participantsGrandTotal == payableTotal;
}
