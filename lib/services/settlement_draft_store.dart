import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:path_provider/path_provider.dart';

import '../models/settlement_models.dart';

/// 영수증 확인·직접 입력 화면에서 작성 중인 값. 컨트롤러에 들어 있는 글자를
/// 그대로 저장해, 다시 열었을 때 사용자가 보던 화면 그대로 복원한다.
class ReceiptDraft {
  const ReceiptDraft({
    required this.source,
    required this.rows,
    this.totalText = '',
    this.paidAt,
  });

  /// 'scan'(영수증 인식 후 확인) 또는 'manual'(직접 입력).
  final String source;
  final List<ReceiptDraftRow> rows;
  final String totalText;
  final DateTime? paidAt;

  bool get isManual => source == 'manual';

  Map<String, Object?> toJson() => {
    'source': source,
    'rows': [for (final row in rows) row.toJson()],
    'totalText': totalText,
    'paidAt': paidAt?.millisecondsSinceEpoch,
  };

  static ReceiptDraft? fromJson(Object? json) {
    if (json is! Map) return null;
    final rows = json['rows'];
    return ReceiptDraft(
      source: (json['source'] ?? 'scan').toString(),
      rows: [
        if (rows is List)
          for (final row in rows)
            if (row is Map) ReceiptDraftRow.fromJson(row),
      ],
      totalText: (json['totalText'] ?? '').toString(),
      paidAt: _dateFromMillis(json['paidAt']),
    );
  }
}

class ReceiptDraftRow {
  const ReceiptDraftRow({
    required this.name,
    required this.unitPrice,
    required this.quantity,
    required this.category,
  });

  final String name;
  final String unitPrice;
  final String quantity;
  final ItemCategory category;

  Map<String, Object?> toJson() => {
    'name': name,
    'unitPrice': unitPrice,
    'quantity': quantity,
    'category': category.name,
  };

  factory ReceiptDraftRow.fromJson(Map<dynamic, dynamic> json) => ReceiptDraftRow(
    name: (json['name'] ?? '').toString(),
    unitPrice: (json['unitPrice'] ?? '').toString(),
    quantity: (json['quantity'] ?? '1').toString(),
    category: _categoryFromName(json['category']),
  );
}

/// 영수증을 확정한 뒤 참여자 입력 화면에서 작성 중인 값.
class ParticipantInputDraft {
  const ParticipantInputDraft({
    required this.workingSet,
    required this.participants,
    this.payerId,
    this.startTime,
    this.endTime,
    this.removedParticipantIds = const {},
  });

  /// 항목(개인 주문 배정 포함)·영수증 총액·결제 시각.
  final ReceiptWorkingSet workingSet;
  final List<Participant> participants;
  final String? payerId;

  /// 영수증만으로 정산할 때 총무가 고른 술자리 시작 시각.
  final TimeOfDay? startTime;

  /// 영수증에 결제 시각이 없을 때 총무가 고른 술자리 종료 시각.
  final TimeOfDay? endTime;

  /// 총무가 참여자 입력 화면에서 지운 모임방 참여자 id. 정산을 다시 할 때도
  /// 다시 넣지 않는다.
  final Set<String> removedParticipantIds;

  Map<String, Object?> toJson() => {
    'items': [for (final item in workingSet.items) _itemToJson(item)],
    'totalAmount': workingSet.totalAmount,
    'paidAt': workingSet.paidAt?.millisecondsSinceEpoch,
    'participants': [for (final p in participants) _participantToJson(p)],
    'payerId': payerId,
    'startTime': _timeToJson(startTime),
    'endTime': _timeToJson(endTime),
    'removedParticipantIds': removedParticipantIds.toList(),
  };

  static ParticipantInputDraft? fromJson(Object? json) {
    if (json is! Map) return null;
    final items = json['items'];
    final participants = json['participants'];
    return ParticipantInputDraft(
      workingSet: ReceiptWorkingSet(
        items: [
          if (items is List)
            for (final item in items)
              if (item is Map) _itemFromJson(item),
        ],
        totalAmount: (json['totalAmount'] as num?)?.toInt(),
        paidAt: _dateFromMillis(json['paidAt']),
      ),
      participants: [
        if (participants is List)
          for (final p in participants)
            if (p is Map) _participantFromJson(p),
      ],
      payerId: json['payerId'] as String?,
      startTime: _timeFromJson(json['startTime']),
      endTime: _timeFromJson(json['endTime']),
      removedParticipantIds: {
        if (json['removedParticipantIds'] is List)
          for (final id in json['removedParticipantIds'] as List) id.toString(),
      },
    );
  }
}

/// 정산 중 작성 값을 저장하는 곳. 모임 정산은 Firestore, 영수증만으로 하는
/// 정산은 폰 안의 파일에 저장한다. 글자를 칠 때마다 저장하지 않도록 잠깐
/// 모아서 쓴다.
abstract class SettlementDraftStore {
  Future<({ReceiptDraft? receipt, ParticipantInputDraft? participantInput})>
  load();

  /// null이면 그 단계의 임시 저장값을 지운다.
  void saveReceipt(ReceiptDraft? draft);
  void saveParticipantInput(ParticipantInputDraft? draft);

  Future<void> clear();
}

/// meetings/{meetingId}.draft.receipt / draft.participantInput에 저장한다.
/// 총무가 앱을 껐다 켜거나 다른 폰으로 로그인해도 이어서 할 수 있다.
class FirestoreSettlementDraftStore extends SettlementDraftStore {
  FirestoreSettlementDraftStore(this.meetingId, {FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final String meetingId;
  final FirebaseFirestore _db;
  final _pending = <String, Object?>{};
  Timer? _timer;

  DocumentReference<Map<String, dynamic>> get _ref =>
      _db.collection('meetings').doc(meetingId);

  @override
  Future<({ReceiptDraft? receipt, ParticipantInputDraft? participantInput})>
  load() async {
    final draft = (await _ref.get()).data()?['draft'];
    if (draft is! Map) return (receipt: null, participantInput: null);
    return (
      receipt: ReceiptDraft.fromJson(draft['receipt']),
      participantInput: ParticipantInputDraft.fromJson(draft['participantInput']),
    );
  }

  @override
  void saveReceipt(ReceiptDraft? draft) =>
      _queue('draft.receipt', draft?.toJson());

  @override
  void saveParticipantInput(ParticipantInputDraft? draft) =>
      _queue('draft.participantInput', draft?.toJson());

  void _queue(String field, Map<String, Object?>? value) {
    _pending[field] = value ?? FieldValue.delete();
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 800), _flush);
  }

  Future<void> _flush() async {
    if (_pending.isEmpty) return;
    final update = Map<String, Object?>.of(_pending);
    _pending.clear();
    try {
      await _ref.update(update);
    } catch (_) {
      // 임시 저장 실패는 정산 진행을 막지 않는다. 다음 변경 때 다시 저장한다.
    }
  }

  @override
  Future<void> clear() async {
    _timer?.cancel();
    _pending.clear();
    await _ref.update({'draft': FieldValue.delete()});
  }
}

/// 폰 안의 문서 폴더에 settlement_draft.json으로 저장한다(모임 없이 정산).
class LocalSettlementDraftStore extends SettlementDraftStore {
  LocalSettlementDraftStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _directory;
  Map<String, Object?> _state = {};
  bool _loaded = false;
  Timer? _timer;

  Future<File> get _file async =>
      File('${(await _directory()).path}/settlement_draft.json');

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _file;
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) _state = Map<String, Object?>.from(decoded);
      }
    } catch (_) {
      _state = {};
    }
  }

  @override
  Future<({ReceiptDraft? receipt, ParticipantInputDraft? participantInput})>
  load() async {
    await _ensureLoaded();
    return (
      receipt: ReceiptDraft.fromJson(_state['receipt']),
      participantInput: ParticipantInputDraft.fromJson(_state['participantInput']),
    );
  }

  @override
  void saveReceipt(ReceiptDraft? draft) => _set('receipt', draft?.toJson());

  @override
  void saveParticipantInput(ParticipantInputDraft? draft) =>
      _set('participantInput', draft?.toJson());

  void _set(String key, Map<String, Object?>? value) {
    if (value == null) {
      _state.remove(key);
    } else {
      _state[key] = value;
    }
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 500), _write);
  }

  Future<void> _write() async {
    try {
      await _ensureLoaded();
      final file = await _file;
      if (_state.isEmpty) {
        if (await file.exists()) await file.delete();
      } else {
        await file.writeAsString(jsonEncode(_state));
      }
    } catch (_) {
      // 임시 저장 실패는 정산 진행을 막지 않는다.
    }
  }

  @override
  Future<void> clear() async {
    _timer?.cancel();
    _state = {};
    _loaded = true;
    await _write();
  }
}

// ---- 직렬화 도우미 ----

DateTime? _dateFromMillis(Object? value) =>
    value is num ? DateTime.fromMillisecondsSinceEpoch(value.toInt()) : null;

ItemCategory _categoryFromName(Object? name) => ItemCategory.values.firstWhere(
  (c) => c.name == name,
  orElse: () => ItemCategory.food,
);

int? _timeToJson(TimeOfDay? time) =>
    time == null ? null : time.hour * 60 + time.minute;

TimeOfDay? _timeFromJson(Object? value) => value is num
    ? TimeOfDay(hour: value.toInt() ~/ 60, minute: value.toInt() % 60)
    : null;

Map<String, Object?> _itemToJson(SettlementItem item) => {
  'id': item.id,
  'name': item.name,
  'price': item.price,
  'quantity': item.quantity,
  'category': item.category.name,
  'assignments': [
    for (final a in item.assignments)
      {'participantId': a.participantId, 'quantity': a.quantity},
  ],
};

SettlementItem _itemFromJson(Map<dynamic, dynamic> json) {
  final assignments = json['assignments'];
  return SettlementItem(
    id: (json['id'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    price: (json['price'] as num?)?.toInt() ?? 0,
    quantity: (json['quantity'] as num?)?.toInt() ?? 1,
    category: _categoryFromName(json['category']),
    assignments: [
      if (assignments is List)
        for (final a in assignments)
          if (a is Map)
            PersonalOrderAssignment(
              participantId: (a['participantId'] ?? '').toString(),
              quantity: (a['quantity'] as num?)?.toInt() ?? 0,
            ),
    ],
  );
}

Map<String, Object?> _participantToJson(Participant p) => {
  'id': p.id,
  'name': p.name,
  'joinTime': _timeToJson(p.joinTime),
  'leaveTime': _timeToJson(p.leaveTime),
  'arrivedAt': p.arrivedAt?.millisecondsSinceEpoch,
  'leftAt': p.leftAt?.millisecondsSinceEpoch,
  'ateFood': p.ateFood,
  'drankAlcohol': p.drankAlcohol,
  'drankBeverage': p.drankBeverage,
  'beverageCount': p.beverageCount,
  'isPayer': p.isPayer,
  'bankName': p.bankAccount?.bankName,
  'accountHolder': p.bankAccount?.accountHolder,
  'accountNumber': p.bankAccount?.accountNumber,
  'editedFields': p.editedFields.toList(),
  'addedByHost': p.addedByHost,
};

Participant _participantFromJson(Map<dynamic, dynamic> json) {
  final bank = (json['bankName'] ?? '').toString();
  final holder = (json['accountHolder'] ?? '').toString();
  final number = (json['accountNumber'] ?? '').toString();
  final hasAccount = bank.isNotEmpty || holder.isNotEmpty || number.isNotEmpty;
  return Participant(
    id: (json['id'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    joinTime: _timeFromJson(json['joinTime']),
    leaveTime: _timeFromJson(json['leaveTime']),
    arrivedAt: _dateFromMillis(json['arrivedAt']),
    leftAt: _dateFromMillis(json['leftAt']),
    ateFood: json['ateFood'] as bool? ?? true,
    drankAlcohol: json['drankAlcohol'] as bool? ?? false,
    drankBeverage: json['drankBeverage'] as bool? ?? false,
    beverageCount: (json['beverageCount'] as num?)?.toInt() ?? 0,
    isPayer: json['isPayer'] as bool? ?? false,
    bankAccount: hasAccount
        ? BankAccount(bankName: bank, accountHolder: holder, accountNumber: number)
        : null,
    editedFields: {
      if (json['editedFields'] is List)
        for (final field in json['editedFields'] as List) field.toString(),
    },
    addedByHost: json['addedByHost'] as bool? ?? false,
  );
}
