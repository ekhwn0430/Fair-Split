// 게스트 참여 정보는 게스트가 직접 로그아웃할 때만 지워진다.
import 'package:fair_split/services/guest_session_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('저장한 게스트 정보는 다시 불러올 수 있고, 지우면 사라진다', () async {
    SharedPreferences.setMockInitialValues({});
    const store = GuestSessionStore();
    expect(await store.load(), isNull);

    await store.save(
      const GuestSession(
        meetingId: 'm1',
        meetingName: '테스트1',
        guestId: 'guest_1',
        guestName: '민수 (게스트)',
      ),
    );
    final loaded = await store.load();
    expect(loaded?.meetingId, 'm1');
    expect(loaded?.meetingName, '테스트1');
    expect(loaded?.guestId, 'guest_1');
    expect(loaded?.guestName, '민수 (게스트)');

    await store.clear();
    expect(await store.load(), isNull);
  });
}
