import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

/// Firebase 등에서 받은 오류를 사용자에게 보여줄 한글 문장으로 바꾼다.
///
/// 오류 코드를 그대로 보여주면 영어 문장과 내부 코드가 섞여 나오므로,
/// 자주 나오는 코드는 한글 안내로 바꾸고 나머지는 일반 문장으로 보여준다.
String friendlyErrorMessage(Object error) {
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
      case 'INVALID_LOGIN_CREDENTIALS':
        return '이메일 또는 비밀번호가 올바르지 않습니다.';
      case 'invalid-email':
        return '이메일 형식이 올바르지 않습니다.';
      case 'missing-password':
      case 'channel-error':
        return '이메일과 비밀번호를 모두 입력해 주세요.';
      case 'user-disabled':
        return '사용이 중지된 계정입니다.';
      case 'email-already-in-use':
        return '이미 가입된 이메일입니다.';
      case 'weak-password':
        return '비밀번호는 6자 이상으로 입력해 주세요.';
      case 'too-many-requests':
        return '시도 횟수가 너무 많습니다. 잠시 후 다시 시도해 주세요.';
      case 'network-request-failed':
        return '인터넷 연결을 확인해 주세요.';
      case 'operation-not-allowed':
        return '현재 사용할 수 없는 로그인 방식입니다.';
    }
    return '로그인 처리 중 문제가 생겼습니다. 다시 시도해 주세요.';
  }
  if (error is FirebaseException) {
    switch (error.code) {
      case 'permission-denied':
        return '권한이 없어 처리하지 못했습니다.';
      case 'unavailable':
      case 'deadline-exceeded':
        return '서버에 연결하지 못했습니다. 인터넷 연결을 확인해 주세요.';
      case 'not-found':
        return '모임 정보를 찾을 수 없습니다.';
    }
    return '서버 처리 중 문제가 생겼습니다. 다시 시도해 주세요.';
  }
  return '문제가 생겼습니다. 다시 시도해 주세요.';
}
