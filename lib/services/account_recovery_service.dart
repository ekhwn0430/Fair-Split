import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// 아이디(이메일) 찾기와 비밀번호 재설정.
///
/// 아이디 찾기는 가입할 때 사용자가 직접 만든 질문과 답으로 한다. 로그인하지
/// 않은 사람도 찾을 수 있어야 해서 회원 정보(users)를 직접 검색하지 않고,
/// 아래 두 컬렉션만 문서 id로 하나씩 읽는다. 목록 조회는 하지 않는다.
///
/// - idRecoveryQuestions/{이름 해시}: { questions: { uid: 질문 } }
///   이름을 아는 사람에게 그 이름으로 가입한 계정들의 질문만 보여준다.
/// - idRecovery/{이름·uid·답 해시}: { maskedEmail, uid }
///   이름·질문·답이 모두 맞아야 문서 id를 알 수 있다. 답은 원문으로
///   저장하지 않고, 이메일도 가려서 저장한다. uid는 보안 규칙이 만든
///   계정만 고치거나 지울 수 있게 확인하는 데 쓴다. 12/8 이전에 저장된
///   문서에는 uid가 없고, 규칙상 읽기만 된다.
class AccountRecoveryService {
  AccountRecoveryService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _db = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  CollectionReference<Map<String, dynamic>> get _questions =>
      _db.collection('idRecoveryQuestions');
  CollectionReference<Map<String, dynamic>> get _answers =>
      _db.collection('idRecovery');

  /// 아이디 찾기 질문과 답을 저장(또는 바꿈)한다. 예전 질문·답 문서는 지운다.
  Future<void> saveRecovery({
    required String uid,
    required String name,
    required String email,
    required String question,
    required String answer,
  }) async {
    final userRef = _db.collection('users').doc(uid);
    final previous = (await userRef.get()).data();
    final oldNameHash = previous?['recoveryNameHash'] as String?;
    final oldAnswerHash = previous?['recoveryAnswerHash'] as String?;

    final nameHash = recoveryNameHash(name);
    final answerHash = recoveryAnswerHash(name: name, uid: uid, answer: answer);
    final answerRef = _answers.doc(answerHash);

    // 같은 답을 다시 저장하는데 그 문서가 uid 없는 예전 문서면 규칙상
    // 고칠 수 없다. 내용(가린 이메일)은 그대로 맞으니 건드리지 않는다.
    var writeAnswer = true;
    if (oldAnswerHash == answerHash) {
      final existing = (await answerRef.get()).data();
      writeAnswer = existing == null || existing['uid'] == uid;
    }

    final batch = _db.batch();
    if (oldNameHash != null && oldNameHash != nameHash) {
      batch.set(_questions.doc(oldNameHash), {
        'questions': {uid: FieldValue.delete()},
      }, SetOptions(merge: true));
    }
    batch.set(_questions.doc(nameHash), {
      'questions': {uid: question.trim()},
    }, SetOptions(merge: true));
    if (writeAnswer) {
      batch.set(answerRef, {'maskedEmail': maskEmail(email), 'uid': uid});
    }
    batch.set(userRef, {
      'recoveryQuestion': question.trim(),
      'recoveryNameHash': nameHash,
      'recoveryAnswerHash': answerHash,
    }, SetOptions(merge: true));
    await batch.commit();

    // 예전 답 문서는 따로 지운다. uid 없는 예전 문서는 규칙상 지울 수 없어
    // 실패하는데, 새 답은 이미 저장됐으므로 저장 자체를 실패로 보지 않는다.
    if (oldAnswerHash != null && oldAnswerHash != answerHash) {
      try {
        await _answers.doc(oldAnswerHash).delete();
      } on FirebaseException {
        // 무시: 남은 문서도 본인 이메일을 가린 값이라 새어 나갈 정보는 없다.
      }
    }
  }

  /// [name]으로 가입한 계정들의 질문. 없으면 빈 목록.
  Future<List<({String uid, String question})>> findQuestions(String name) async {
    final doc = await _questions.doc(recoveryNameHash(name)).get();
    final questions = doc.data()?['questions'];
    if (questions is! Map) return const [];
    return [
      for (final entry in questions.entries)
        if (entry.value is String && (entry.value as String).isNotEmpty)
          (uid: entry.key.toString(), question: entry.value as String),
    ];
  }

  /// 이름·질문(uid)·답이 맞으면 가린 이메일, 아니면 null.
  Future<String?> findMaskedEmail({
    required String name,
    required String uid,
    required String answer,
  }) async {
    final doc = await _answers
        .doc(recoveryAnswerHash(name: name, uid: uid, answer: answer))
        .get();
    final data = doc.data();
    if (data == null) return null;
    // 다른 계정이 만든 문서면 믿지 않는다. uid 없는 예전 문서는 그대로 쓴다.
    final owner = data['uid'];
    if (owner != null && owner != uid) return null;
    return data['maskedEmail'] as String?;
  }

  /// 비밀번호 재설정 메일을 보낸다. 가입하지 않은 이메일이어도 오류를
  /// 드러내지 않는다(이메일 가입 여부를 남이 알아낼 수 없게).
  Future<void> sendPasswordReset(String email) async {
    await _auth.setLanguageCode('ko');
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') return;
      rethrow;
    }
  }
}

/// 띄어쓰기·대소문자 차이로 답이 틀리지 않게 맞춘다.
String normalizeRecoveryText(String input) =>
    input.toLowerCase().replaceAll(RegExp(r'\s+'), '');

String _sha256(String input) => sha256.convert(utf8.encode(input)).toString();

String recoveryNameHash(String name) =>
    _sha256('fair-split:name:${normalizeRecoveryText(name)}');

String recoveryAnswerHash({
  required String name,
  required String uid,
  required String answer,
}) => _sha256(
  'fair-split:answer:${normalizeRecoveryText(name)}:$uid:'
  '${normalizeRecoveryText(answer)}',
);

/// ekhwn0430@gmail.com → ek*******@gmail.com
String maskEmail(String email) {
  final at = email.indexOf('@');
  if (at <= 0) return '***';
  final local = email.substring(0, at);
  final domain = email.substring(at);
  final visible = local.length <= 2 ? 1 : 2;
  return '${local.substring(0, visible)}${'*' * (local.length - visible)}$domain';
}

/// 질문이 너무 짧거나 추측하기 쉬운지. 문제가 있으면 안내 문구.
String? recoveryQuestionError(String question) {
  final trimmed = question.trim();
  if (trimmed.isEmpty) return '질문을 입력해주세요';
  if (trimmed.length < 5) return '질문을 5자 이상으로 적어주세요';
  return null;
}

/// 답이 너무 짧은지. 문제가 있으면 안내 문구.
String? recoveryAnswerError(String answer) {
  final normalized = normalizeRecoveryText(answer);
  if (normalized.isEmpty) return '답을 입력해주세요';
  if (normalized.length < 2) return '답을 2자 이상으로 적어주세요';
  return null;
}
