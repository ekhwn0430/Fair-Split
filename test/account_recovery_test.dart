import 'package:fair_split/services/account_recovery_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('maskEmail', () {
    test('앞 두 글자와 도메인만 보여준다', () {
      expect(maskEmail('ekhwn0430@gmail.com'), 'ek*******@gmail.com');
    });

    test('아이디가 짧으면 첫 글자만 보여준다', () {
      expect(maskEmail('ab@naver.com'), 'a*@naver.com');
    });

    test('형식이 이상하면 전부 가린다', () {
      expect(maskEmail('no-at-sign'), '***');
    });
  });

  group('recoveryAnswerHash', () {
    test('띄어쓰기·대소문자가 달라도 같은 답으로 본다', () {
      final a = recoveryAnswerHash(name: '엄기환', uid: 'u1', answer: 'Galaxy S8');
      final b = recoveryAnswerHash(name: '엄 기환', uid: 'u1', answer: 'galaxys8');
      expect(a, b);
    });

    test('답이나 계정이 다르면 다른 값이 나온다', () {
      final base = recoveryAnswerHash(name: '엄기환', uid: 'u1', answer: '갤럭시');
      expect(recoveryAnswerHash(name: '엄기환', uid: 'u1', answer: '아이폰'),
          isNot(base));
      expect(recoveryAnswerHash(name: '엄기환', uid: 'u2', answer: '갤럭시'),
          isNot(base));
    });

    test('답 원문이 해시에 그대로 드러나지 않는다', () {
      final hash = recoveryAnswerHash(name: '엄기환', uid: 'u1', answer: 'secret');
      expect(hash, isNot(contains('secret')));
      expect(hash.length, 64);
    });
  });

  test('이름 해시는 띄어쓰기를 무시한다', () {
    expect(recoveryNameHash('엄 기환'), recoveryNameHash('엄기환'));
  });

  test('질문·답 길이 검사', () {
    expect(recoveryQuestionError('취미?'), isNotNull);
    expect(recoveryQuestionError('처음 산 휴대폰 기종은?'), isNull);
    expect(recoveryAnswerError(' a '), isNotNull);
    expect(recoveryAnswerError('갤럭시'), isNull);
  });
}
