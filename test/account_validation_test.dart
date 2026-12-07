import 'package:fair_split/services/account_validation.dart';
import 'package:fair_split/services/meeting_settlement_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('accountNumberError', () {
    test('빈 값은 입력 안내', () {
      expect(accountNumberError('  '), '계좌번호를 입력해주세요');
    });

    test('숫자·하이픈 말고 다른 글자가 있으면 막는다', () {
      expect(accountNumberError('1234ab567890'), '계좌번호는 숫자만 입력할 수 있어요');
    });

    test('자릿수가 너무 적거나 많으면 막는다', () {
      expect(accountNumberError('123456789'), contains('지금 9자리'));
      expect(accountNumberError('12345678901234567'), contains('지금 17자리'));
    });

    test('하이픈이 섞여 있어도 숫자 자릿수만 센다', () {
      expect(accountNumberError('3333-01-1234567'), isNull); // 13자리
    });

    test('10~16자리 숫자는 통과', () {
      expect(accountNumberError('1234567890'), isNull);
      expect(accountNumberError('1234567890123456'), isNull);
    });
  });

  test('accountHolderError는 빈 예금주만 막는다', () {
    expect(accountHolderError(' '), '예금주를 입력해주세요');
    expect(accountHolderError('엄기환'), isNull);
  });

  test('encodeStoredAccount는 하이픈을 빼고 저장하고, 다시 읽을 수 있다', () {
    final stored = encodeStoredAccount(
      bankName: '카카오뱅크',
      accountHolder: ' 엄기환 ',
      accountNumber: '3333-01-1234567',
    );
    expect(stored, '카카오뱅크|엄기환|3333011234567');
    final parsed = parseStoredAccount(stored);
    expect(parsed?.bankName, '카카오뱅크');
    expect(parsed?.accountHolder, '엄기환');
    expect(parsed?.accountNumber, '3333011234567');
  });
}
