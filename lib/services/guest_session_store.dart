import 'package:shared_preferences/shared_preferences.dart';

/// 게스트로 참여한 모임 정보. 회원 로그인처럼 게스트가 직접 로그아웃하기
/// 전까지 기기에 남겨 두고, 앱을 다시 열면 그 모임방으로 바로 들어간다.
class GuestSession {
  const GuestSession({
    required this.meetingId,
    required this.meetingName,
    required this.guestId,
    required this.guestName,
  });

  final String meetingId;
  final String meetingName;
  final String guestId;
  final String guestName;
}

/// [GuestSession]을 기기(SharedPreferences)에 저장한다.
class GuestSessionStore {
  const GuestSessionStore();

  static const _meetingId = 'guest.meetingId';
  static const _meetingName = 'guest.meetingName';
  static const _guestId = 'guest.guestId';
  static const _guestName = 'guest.guestName';

  Future<GuestSession?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final meetingId = prefs.getString(_meetingId);
    final guestId = prefs.getString(_guestId);
    if (meetingId == null || guestId == null) return null;
    return GuestSession(
      meetingId: meetingId,
      meetingName: prefs.getString(_meetingName) ?? '',
      guestId: guestId,
      guestName: prefs.getString(_guestName) ?? '',
    );
  }

  Future<void> save(GuestSession session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_meetingId, session.meetingId);
    await prefs.setString(_meetingName, session.meetingName);
    await prefs.setString(_guestId, session.guestId);
    await prefs.setString(_guestName, session.guestName);
  }

  /// 게스트가 로그아웃했을 때(또는 모임이 사라졌을 때)만 지운다.
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_meetingId);
    await prefs.remove(_meetingName);
    await prefs.remove(_guestId);
    await prefs.remove(_guestName);
  }
}
