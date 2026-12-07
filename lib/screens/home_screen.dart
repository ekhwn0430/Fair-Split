import 'package:fair_split/widgets/email_verification_gate.dart';
import 'package:flutter/material.dart';
import 'package:fair_split/services/auth_service.dart';
import 'login_screen.dart';
import 'create_meeting_screen.dart';
import 'join_meeting_screen.dart';
import 'my_page_screen.dart';
import 'meeting_history_screen.dart';
import 'package:fair_split/widgets/bouncy_button.dart';
import 'package:fair_split/widgets/profile_required.dart';
import 'package:fair_split/config.dart';
import 'package:fair_split/services/gemini_receipt_service.dart';
import 'package:fair_split/services/receipt_storage_service.dart';
import 'package:fair_split/services/settlement_draft_store.dart';
import 'receipt_upload_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _authService = AuthService();
  Map<String, dynamic>? _profile;
  bool _profileLoaded = false;

  /// 프로필이 없을 때 마이페이지로 자동 이동은 한 번만 한다(돌아왔는데도
  /// 저장하지 않았으면 안내 카드만 보여 주고 다시 끌고 가지 않는다).
  bool _promptedProfileSetup = false;

  bool get _profileMissing => _profileLoaded && isProfileMissing(_profile);

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final Map<String, dynamic>? profile;
    try {
      profile = await _authService.getUserProfile();
    } catch (_) {
      // 네트워크 오류 등으로 못 읽었을 때는 프로필이 없다고 단정하지 않는다.
      return;
    }
    if (!mounted) return;
    setState(() {
      _profile = profile;
      _profileLoaded = true;
    });
    // 회원가입 중에는 Auth 계정이 생기는 순간 main.dart가 회원가입 화면
    // 아래에 홈을 먼저 그린다. 이때는 users 문서 저장 전일 수 있으므로,
    // 홈이 맨 위 화면일 때만 마이페이지로 보낸다(아니면 안내 카드만).
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? false;
    if (_profileMissing && !_promptedProfileSetup && isCurrent) {
      _promptedProfileSetup = true;
      await _openProfileSetup();
    }
  }

  Future<void> _openProfileSetup() async {
    await promptProfileSetup(context);
    if (mounted) await _loadProfile();
  }

  Future<void> _logout() async {
    await _authService.signOut();
    if (mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFF1D9E75),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.balance, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 8),
            const Text('Fair-Split'),
          ],
        ),
        actions: [
          // 마이페이지 버튼
          IconButton(
            icon: const Icon(Icons.person_outline_rounded),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MyPageScreen()),
              ).then((_) => _loadProfile());
            },
            tooltip: '마이페이지',
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded),
            onPressed: _logout,
            tooltip: '로그아웃',
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 프로필 카드
            if (_profileMissing)
              _ProfileMissingCard(onTap: _openProfileSetup)
            else if (_profile != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFF1D9E75),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: Colors.white.withValues(alpha: 0.3),
                          child: Text(
                            _profile!['name'].toString().substring(0, 1),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_profile!['name']}님, 안녕하세요!',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              (_profile!['email'] ??
                                      _authService.currentUser?.email ??
                                      '')
                                  .toString(),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.8),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.account_balance,
                              color: Colors.white, size: 16),
                          const SizedBox(width: 8),
                          Text(
                            _formatAccountNumber(
                                (_profile!['accountNumber'] ?? '').toString()),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 32),
            const Text(
              '무엇을 할까요?',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1B1B1B),
              ),
            ),
            const SizedBox(height: 16),
            _ActionCard(
              icon: Icons.add_circle_outline_rounded,
              title: '모임 생성',
              subtitle: '새로운 술자리를 만들고 코드를 공유하세요',
              color: const Color(0xFF1D9E75),
              onTap: () async {
                // 이메일 인증을 마친 계정만 모임을 만들 수 있다.
                if (!await ensureEmailVerified(context)) return;
                if (!context.mounted) return;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const CreateMeetingScreen()),
                );
              },
            ),
            const SizedBox(height: 12),
            _ActionCard(
              icon: Icons.login_rounded,
              title: '모임 참여',
              subtitle: '6자리 코드로 술자리에 참여하세요',
              color: const Color(0xFF3D7EFF),
              onTap: () async {
                // 이메일 인증을 마친 계정만 모임에 참여할 수 있다(게스트 참여는 별도).
                if (!await ensureEmailVerified(context)) return;
                if (!context.mounted) return;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const JoinMeetingScreen()),
                );
              },
            ),
            const SizedBox(height: 12),
            // 모임 없이 영수증만으로 바로 정산(참여자는 직접 입력).
            _ActionCard(
              icon: Icons.receipt_long_rounded,
              title: '영수증으로 바로 정산',
              subtitle: '모임 없이 영수증과 참여자만 입력해 정산해요',
              color: const Color(0xFFE67E22),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ReceiptUploadScreen(
                      service: GeminiReceiptService(apiKey: geminiApiKey),
                      storage: ReceiptStorageService(),
                      draftStore: LocalSettlementDraftStore(),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            _ActionCard(
              icon: Icons.history_rounded,
              title: '모임 이력',
              subtitle: '참여했던 모임 목록을 확인하세요',
              color: const Color(0xFF9B59B6),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const MeetingHistoryScreen()),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  String _formatAccountNumber(String raw) {
    final parts = raw.split('|');
    if (parts.length == 3) {
      return '${parts[0]}  ${parts[2]}  (${parts[1]})';
    }
    return raw;
  }
}

/// 프로필(users 문서)이 없을 때 프로필 카드 자리에 보여 주는 안내.
class _ProfileMissingCard extends StatelessWidget {
  final VoidCallback onTap;

  const _ProfileMissingCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFFF4E5),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: const Padding(
          padding: EdgeInsets.all(20),
          child: Row(
            children: [
              Icon(Icons.info_outline_rounded, color: Colors.orange),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  profileRequiredMessage,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF8A4B00),
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: Colors.orange),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _ActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return BouncyButton(
      onPressed: onTap,
      backgroundColor: Colors.white,
      padding: EdgeInsets.zero,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade100),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1B1B1B),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey.shade500,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: Colors.grey.shade400),
          ],
        ),
      ),
    );
  }
}