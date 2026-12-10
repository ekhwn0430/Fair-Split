import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/guest_session_store.dart';
import 'home_screen.dart';
import 'login_screen.dart';
import 'meeting_room_screen.dart';

/// 앱의 첫 화면. 회원이 로그인해 있으면 홈, 게스트로 참여 중이면 그
/// 모임방, 둘 다 아니면 로그인 화면을 보여준다. 회원과 게스트 모두 직접
/// 로그아웃하기 전까지는 앱을 껐다 켜도 그대로 유지된다.
class AppRoot extends StatefulWidget {
  const AppRoot({super.key, this.guestStore = const GuestSessionStore()});

  final GuestSessionStore guestStore;

  /// 게스트 로그아웃 등으로 처음 화면부터 다시 시작한다.
  static void restart(BuildContext context) {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AppRoot()),
      (_) => false,
    );
  }

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> {
  late final Future<GuestSession?> _guest = widget.guestStore.load();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _Loading();
        }
        if (snapshot.hasData) return const HomeScreen();
        return FutureBuilder<GuestSession?>(
          future: _guest,
          builder: (context, guest) {
            if (guest.connectionState != ConnectionState.done) {
              return const _Loading();
            }
            final session = guest.data;
            if (session == null) return const LoginScreen();
            return MeetingRoomScreen(
              meetingId: session.meetingId,
              meetingName: session.meetingName,
              isHost: false,
              guestId: session.guestId,
              guestName: session.guestName,
            );
          },
        );
      },
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: CircularProgressIndicator(color: Color(0xFF1D9E75)),
      ),
    );
  }
}
