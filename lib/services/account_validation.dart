/// 계좌 입력 검증. 앱 안에서는 실제 예금주를 확인할 수 없으므로(오픈뱅킹
/// 이용기관만 가능), 형식이 맞는지만 확인해 숫자 누락 같은 실수를 막는다.
/// 실제 예금주는 송금할 때 은행 앱이 받는 사람 이름으로 보여준다.
library;

/// 회원가입·마이페이지·결제자 계좌 입력에서 같이 쓰는 은행 목록.
const majorBanks = [
  'KB국민은행', '신한은행', '우리은행', '하나은행', 'NH농협은행',
  'IBK기업은행', '카카오뱅크', '토스뱅크', '케이뱅크', 'SC제일은행',
  'Sh수협은행', 'iM뱅크',
];

const otherBanks = [
  'BNK부산은행', 'BNK경남은행', '광주은행', '전북은행', '제주은행',
  '지역농·축협', '우체국', '새마을금고', '신협', '저축은행',
  '산림조합', 'KDB산업은행',
];

/// 계좌번호 자릿수 범위. 은행마다, 또 같은 은행도 개설 시기에 따라 자릿수가
/// 달라서(예: 국민 12·14자리, 농협 11·13·14자리) 은행별로 딱 맞추면 정상
/// 계좌를 막을 수 있다. 국내 은행 계좌가 들어가는 범위로 검사한다.
const minAccountDigits = 10;
const maxAccountDigits = 16;

/// 하이픈·공백을 뺀 숫자만 남긴다.
String normalizeAccountNumber(String input) =>
    input.replaceAll(RegExp(r'[\s-]'), '');

/// 계좌번호 형식이 틀렸으면 안내 문구, 맞으면 null.
String? accountNumberError(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return '계좌번호를 입력해주세요';
  if (!RegExp(r'^[0-9\s-]+$').hasMatch(trimmed)) {
    return '계좌번호는 숫자만 입력할 수 있어요';
  }
  final digits = normalizeAccountNumber(trimmed).length;
  if (digits < minAccountDigits || digits > maxAccountDigits) {
    return '계좌번호는 $minAccountDigits~$maxAccountDigits자리여야 해요 (지금 $digits자리)';
  }
  return null;
}

/// 예금주가 비었으면 안내 문구, 아니면 null.
String? accountHolderError(String input) =>
    input.trim().isEmpty ? '예금주를 입력해주세요' : null;

/// users/{uid}.accountNumber와 모임 멤버 정보에 저장하는 형식
/// ("은행|예금주|계좌번호"). 계좌번호는 숫자만 저장한다.
String encodeStoredAccount({
  required String bankName,
  required String accountHolder,
  required String accountNumber,
}) =>
    '${bankName.trim()}|${accountHolder.trim()}|'
    '${normalizeAccountNumber(accountNumber)}';
