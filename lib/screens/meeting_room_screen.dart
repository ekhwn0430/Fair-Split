import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fair_split/config.dart';
import 'package:fair_split/models/settlement_models.dart';
import 'package:fair_split/screens/receipt_upload_screen.dart';
import 'package:fair_split/services/auth_service.dart';
import 'package:fair_split/services/error_messages.dart';
import 'package:fair_split/services/gemini_receipt_service.dart';
import 'package:fair_split/screens/app_root.dart';
import 'package:fair_split/services/guest_session_store.dart';
import 'package:fair_split/services/meeting_settlement_service.dart';
import 'package:fair_split/services/receipt_storage_service.dart';
import 'package:fair_split/services/settlement_draft_store.dart';
import 'package:fair_split/widgets/meeting_code_panel.dart';
import 'payment_screen.dart';

class MeetingRoomScreen extends StatefulWidget {
  final String meetingId;
  final String meetingName;
  final bool isHost;
  final String? guestId;
  final String? guestName;

  const MeetingRoomScreen({
    super.key,
    required this.meetingId,
    required this.meetingName,
    required this.isHost,
    this.guestId,
    this.guestName,
  });

  @override
  State<MeetingRoomScreen> createState() => _MeetingRoomScreenState();
}

class _MeetingRoomScreenState extends State<MeetingRoomScreen> {
  final _authService = AuthService();
  final _db = FirebaseFirestore.instance;
  bool _isLoading = false;

  /// 내 입력값(체크 항목·개인 주문)을 서버 기록으로 한 번 채웠는지.
  /// 모임 이력으로 다시 들어와도 화면이 '도착 전' 빈 상태로 돌아가지 않게
  /// 서버에 저장된 값에서 시작한다.
  bool _loadedMyInfo = false;

  bool _eatFood = true;
  bool _drinkAlcohol = false;
  bool _drinkSoftDrink = false;
  /// 0이면 아직 개수를 안 적은 것. 적으라고 빨간 안내를 보여준다.
  int _softDrinkCount = 0;

  // 개인 주문 목록 (이름, 금액)
  final List<Map<String, dynamic>> _personalOrders = [];
  final _orderNameController = TextEditingController();
  final _orderPriceController = TextEditingController();

  String get _myId =>
      widget.guestId ?? _authService.currentUser?.uid ?? 'unknown';

  @override
  void initState() {
    super.initState();
    _syncMyAccount();
  }

  /// 회원가입 때 등록한 내 계좌를 모임 멤버 정보에 올려 둔다. 총무가 나를
  /// 결제자로 고르면 이 계좌가 자동으로 채워진다. 마이페이지에서 계좌를
  /// 바꿨어도 모임방에 들어올 때마다 최신 값으로 맞춘다. 게스트는 없다.
  Future<void> _syncMyAccount() async {
    if (widget.guestId != null) return;
    final uid = _authService.currentUser?.uid;
    if (uid == null) return;
    try {
      final profile = await _authService.getUserProfile();
      final account = profile?['accountNumber'];
      if (account is! String || parseStoredAccount(account) == null) return;
      await _db.collection('meetings').doc(widget.meetingId).update({
        'members.$uid.account': account,
      });
    } catch (_) {
      // 계좌를 못 올려도 모임방은 그대로 쓴다(결제자 계좌는 직접 입력 가능).
    }
  }

  void _showAddOrderDialog() {
    _orderNameController.clear();
    _orderPriceController.clear();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('개인 주문 추가'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _orderNameController,
              decoration: const InputDecoration(
                labelText: '메뉴 이름',
                hintText: '예) 하이볼, 양주',
                prefixIcon: Icon(Icons.restaurant_menu, size: 20),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _orderPriceController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '금액 (원)',
                hintText: '예) 9000',
                prefixIcon: Icon(Icons.attach_money, size: 20),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () {
              final name = _orderNameController.text.trim();
              final price = int.tryParse(_orderPriceController.text.trim());
              if (name.isEmpty || price == null || price <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('이름과 금액을 올바르게 입력해주세요')),
                );
                return;
              }
              setState(() {
                _personalOrders.add({'name': name, 'price': price});
              });
              Navigator.pop(context);
              _saveMyInfo();
            },
            child: const Text('추가'),
          ),
        ],
      ),
    );
  }

  /// 서버에 저장된 내 입력값으로 화면 값을 채운다. 처음 한 번만 한다.
  void _loadMyInfo(Map<String, dynamic>? me) {
    if (_loadedMyInfo || me == null) return;
    _eatFood = me['eatFood'] as bool? ?? true;
    _drinkAlcohol = me['drinkAlcohol'] as bool? ?? false;
    _drinkSoftDrink = me['drinkSoftDrink'] as bool? ?? false;
    final count = (me['softDrinkCount'] as num?)?.toInt() ?? 0;
    _softDrinkCount = count > 0 ? count : 0;
    _personalOrders
      ..clear()
      ..addAll([
        for (final order in me['personalOrders'] as List<dynamic>? ?? const [])
          if (order is Map)
            {
              'name': (order['name'] ?? '').toString(),
              'price': (order['price'] as num?)?.toInt() ?? 0,
            },
      ]);
    _loadedMyInfo = true;
  }

  /// 체크 항목·개인 주문을 바꿀 때마다 바로 서버에 저장한다. 술자리 도중에
  /// 술을 마시기 시작한 경우처럼 도착 후에도 바꿀 수 있고, 총무가 정산을
  /// 시작하면 이 입력 칸 자체가 사라진다.
  Future<void> _saveMyInfo() async {
    final totalPersonal = _personalOrders.fold<int>(
        0, (total, order) => total + (order['price'] as int));
    try {
      await _db.collection('meetings').doc(widget.meetingId).update({
        'members.$_myId.eatFood': _eatFood,
        'members.$_myId.drinkAlcohol': _drinkAlcohol,
        'members.$_myId.drinkSoftDrink': _drinkSoftDrink,
        'members.$_myId.softDrinkCount': _drinkSoftDrink ? _softDrinkCount : 0,
        'members.$_myId.personalOrders': _personalOrders,
        'members.$_myId.personalTotal': totalPersonal,
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('저장하지 못했습니다. ${friendlyErrorMessage(e)}')),
        );
      }
    }
  }

  Future<void> _arrive() async {
    setState(() => _isLoading = true);
    try {
      await _db.collection('meetings').doc(widget.meetingId).update({
        'members.$_myId.arrivedAt': FieldValue.serverTimestamp(),
      });
      await _saveMyInfo();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('도착 완료! 술자리 도중에도 체크 항목을 바꿀 수 있어요'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('도착을 기록하지 못했습니다. ${friendlyErrorMessage(e)}')),
        );
      }
    }
    if (mounted) setState(() => _isLoading = false);
  }

  /// 먼저 자리를 뜨는 참여자의 퇴장 시각을 기록한다. 기록이 없으면
  /// 결제 시각까지 있었던 것으로 계산한다.
  Future<void> _leave() async {
    await _db.collection('meetings').doc(widget.meetingId).update({
      'members.$_myId.leftAt': FieldValue.serverTimestamp(),
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('퇴장 시간이 기록됐어요. 조심히 가세요!')),
      );
    }
  }

  /// 총무: 모임을 '정산 중'으로 바꾸고 정산 화면으로 간다. 이때부터 참여자는
  /// 자기 정보를 바꿀 수 없다(정산 도중 금액이 바뀌는 혼선 방지).
  Future<void> _beginSettlement(Map<String, dynamic> data) async {
    if (data['status'] != 'settling') {
      await _db.collection('meetings').doc(widget.meetingId).update({
        'status': 'settling',
        'settlingAt': FieldValue.serverTimestamp(),
      });
    }
    // 잠근 뒤의 최신 참여자 기록으로 정산을 시작한다.
    final latest =
        await _db.collection('meetings').doc(widget.meetingId).get();
    if (!mounted) return;
    await _openSettlement(latest.data() ?? data);
  }

  /// 총무: 잘못 만든 모임 등을 정산 전에 취소한다. 모임 정보를 지우므로
  /// 참여자 화면에는 '총무가 모임을 취소했어요'가 뜨고, 모두의 이력에서
  /// 사라진다.
  Future<void> _cancelMeeting() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('모임을 취소할까요?'),
        content: const Text(
          '모임과 참여자 기록이 모두 삭제되고, 참여자 화면에도 취소되었다고 '
          '표시됩니다. 되돌릴 수 없어요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('아니요'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('모임 취소'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _isLoading = true);
    try {
      final ref = _db.collection('meetings').doc(widget.meetingId);
      final latest = await ref.get();
      final status = latest.data()?['status'];
      if (status != 'waiting' && status != 'started') {
        throw StateError('정산이 시작된 모임은 취소할 수 없어요.');
      }
      await ref.delete();
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('모임을 취소했어요.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is StateError ? e.message : '모임을 취소하지 못했습니다. ${friendlyErrorMessage(e)}',
          ),
        ),
      );
    }
  }

  /// 총무: 정산을 취소하고 '술자리 진행 중'으로 되돌린다. 참여자 입력이 다시
  /// 열린다. 정산 결과는 지우고, 이미 보낸 사람의 송금 완료 표시는 남긴다.
  Future<void> _cancelSettlement() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('정산을 취소할까요?'),
        content: const Text(
          '모임이 다시 \'술자리 진행 중\'으로 돌아가고, 참여자들이 자기 정보를 '
          '다시 고칠 수 있게 됩니다. 지금까지 계산한 정산 결과는 지워지고, '
          '입력해 둔 영수증 항목, 총무가 고친 참여자 정보, 송금 완료 표시는 '
          '남아 있고, 나머지는 참여자들이 새로 고친 값으로 바뀝니다. 다시 '
          '정산해서 금액이 바뀌면 송금 화면에 차액이 표시됩니다.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('아니요'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('정산 취소'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await cancelMeetingSettlement(widget.meetingId);
  }

  /// 총무: 모임방 기록(참여자·도착/퇴장·체크·개인 주문)을 가지고 영수증
  /// 정산 화면으로 이동한다. 참여자 입력을 총무가 다시 하지 않아도 된다.
  Future<void> _openSettlement(Map<String, dynamic> data) async {
    if (geminiApiKey.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('GEMINI_API_KEY가 없어 영수증 인식을 쓸 수 없습니다. '
              '직접 입력은 영수증 화면에서 가능합니다.'),
        ),
      );
    }

    DateTime? toDate(Object? value) =>
        value is Timestamp ? value.toDate() : null;

    final members = data['members'] as Map<String, dynamic>? ?? {};
    final participants = <Participant>[];
    final hints = <String, List<String>>{};
    final accounts = <String, BankAccount>{};
    for (final entry in members.entries) {
      final member = entry.value as Map<String, dynamic>;
      final account = parseStoredAccount(member['account']);
      if (account != null) accounts[entry.key] = account;
      participants.add(
        Participant(
          id: entry.key,
          name: memberDisplayName(member),
          arrivedAt: toDate(member['arrivedAt']),
          leftAt: toDate(member['leftAt']),
          ateFood: member['eatFood'] as bool? ?? true,
          drankAlcohol: member['drinkAlcohol'] as bool? ?? false,
          drankBeverage: member['drinkSoftDrink'] as bool? ?? false,
          beverageCount: (member['softDrinkCount'] as num?)?.toInt() ?? 0,
        ),
      );
      final orders = member['personalOrders'] as List<dynamic>? ?? const [];
      hints[entry.key] = [
        for (final order in orders)
          if (order is Map && order['name'] != null) order['name'].toString(),
      ];
    }

    // 결제자는 기본으로 총무, 계좌는 회원가입 때 등록한 값을 쓴다.
    BankAccount? hostAccount;
    try {
      final profile = await _authService.getUserProfile();
      hostAccount = parseStoredAccount(profile?['accountNumber']);
    } catch (_) {
      // 계좌를 못 불러와도 정산은 진행하고, 참여자 입력 화면에서 입력한다.
    }
    if (!mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: settlementFlowRouteName),
        builder: (_) => ReceiptUploadScreen(
          service: GeminiReceiptService(apiKey: geminiApiKey),
          storage: ReceiptStorageService(),
          draftStore: FirestoreSettlementDraftStore(widget.meetingId),
          meeting: MeetingContext(
            meetingId: widget.meetingId,
            participants: participants,
            startedAt: toDate(data['startedAt']),
            personalOrderHints: hints,
            payerId: _myId,
            payerAccount: hostAccount,
            memberAccounts: accounts,
          ),
        ),
      ),
    );
  }

  Future<void> _startMeeting() async {
    await _db.collection('meetings').doc(widget.meetingId).update({
      'startedAt': FieldValue.serverTimestamp(),
      'status': 'started',
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('술자리 시작! 시작 시간이 기록됐어요')),
      );
    }
  }

  Future<void> _showMeetingCode() async {
    try {
      final doc = await _db.collection('meetings').doc(widget.meetingId).get();
      final code = doc.data()?['code'] as String?;
      if (!mounted) return;
      if (code == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('참여 코드를 찾을 수 없어요.')),
        );
        return;
      }
      await showMeetingCodeDialog(context, code);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('참여 코드를 불러오지 못했습니다. ${friendlyErrorMessage(e)}')),
      );
    }
  }

  /// 게스트 로그아웃. 정산이 시작되기 전이면 모임 참여자 명단에서도 지운다.
  /// 정산이 시작된 뒤에는 다른 사람의 정산 금액이 깨지지 않게 기록은 남기고
  /// 이 기기에서만 나간다.
  Future<void> _confirmGuestLogout() async {
    final guestId = widget.guestId;
    if (guestId == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('로그아웃할까요?'),
        content: const Text(guestLogoutWarning),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('로그아웃'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final ref = _db.collection('meetings').doc(widget.meetingId);
      final status = (await ref.get()).data()?['status'];
      if (status == 'waiting' || status == 'started') {
        await ref.update({
          'memberIds': FieldValue.arrayRemove([guestId]),
          'members.$guestId': FieldValue.delete(),
        });
      }
    } catch (_) {
      // 명단에서 못 지워도 이 기기에서는 나간다.
    }
    await const GuestSessionStore().clear();
    if (mounted) AppRoot.restart(context);
  }

  @override
  Widget build(BuildContext context) {
    // 게스트가 뒤로 가기를 눌러도 로그아웃 확인 창을 거치게 한다.
    return PopScope(
      canPop: widget.guestId == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmGuestLogout();
      },
      child: _buildScaffold(context),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: Text(widget.meetingName),
        backgroundColor: Colors.white,
        actions: [
          // 생성 완료 창을 닫은 뒤에도 코드를 다시 보고 공유할 수 있게 한다.
          TextButton.icon(
            onPressed: _showMeetingCode,
            icon: const Icon(Icons.key_rounded, size: 18),
            label: const Text('참여 코드'),
          ),
          // 게스트는 계정이 없어서, 나가면 같은 게스트로 다시 들어올 수 없다.
          if (widget.guestId != null)
            TextButton(
              onPressed: _confirmGuestLogout,
              child: const Text('로그아웃'),
            ),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: _db.collection('meetings').doc(widget.meetingId).snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final data = snapshot.data!.data() as Map<String, dynamic>?;
          if (data == null) {
            // 총무가 모임을 취소(삭제)했다. 게스트는 돌아올 모임이 없으므로
            // 기기에 남겨 둔 참여 정보를 지운다.
            if (widget.guestId != null) {
              const GuestSessionStore().clear();
            }
            return _CancelledNotice(isGuest: widget.guestId != null);
          }
          final members = data['members'] as Map<String, dynamic>? ?? {};
          final status = data['status'] ?? 'waiting';
          // 정산 중·정산 완료에는 참여자가 자기 정보를 바꿀 수 없다.
          final locked = status == 'settling' || status == 'settled';
          final me = members[_myId] as Map<String, dynamic>?;
          _loadMyInfo(me);
          final arrived = me?['arrivedAt'] != null;
          final left = me?['leftAt'] != null;
          final banner = _statusBanner(status as String);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 상태 배너
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: banner.color,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(banner.icon, color: Colors.white),
                      const SizedBox(width: 8),
                      Text(
                        banner.label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // 총무 전용: 시작 버튼
                if (widget.isHost && status == 'waiting') ...[
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _startMeeting,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('술자리 시작!'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orange,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
                // 정산이 끝나면 모두에게: 총무는 송금 현황, 참여자는 내 금액·송금
                if (data['settlement'] != null) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PaymentScreen(
                              meetingId: widget.meetingId,
                              isHost: widget.isHost,
                              myId: _myId,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.payments_outlined),
                      label: Text(
                        status == 'settled'
                            ? '최종 정산 결과 보기'
                            : widget.isHost
                                ? '송금 현황 확인'
                                : '내 정산 금액 · 송금하기',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF3D7EFF),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],

                // 총무 전용: 영수증으로 정산 (정산 중이면 이어서 하기·취소)
                if (widget.isHost &&
                    (status == 'started' || status == 'settling')) ...[
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () => _beginSettlement(data),
                      icon: const Icon(Icons.receipt_long),
                      label: Text(
                        status == 'settling' ? '정산 이어서 하기' : '영수증으로 정산하기',
                      ),
                    ),
                  ),
                  if (status == 'started') ...[
                    const SizedBox(height: 6),
                    const Text(
                      '정산을 시작하면 참여자들은 자기 정보를 더 이상 바꿀 수 없어요.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                  if (status == 'settling') ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _cancelSettlement,
                        icon: const Icon(Icons.undo),
                        label: const Text('정산 취소 (참여자 입력 다시 열기)'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                ],

                // 참여자: 정산 중·완료에는 입력 대신 안내만
                if (!widget.isHost && locked) ...[
                  _LockedNotice(
                    settled: status == 'settled',
                    me: me,
                  ),
                  const SizedBox(height: 24),
                ],

                // 참여자: 도착 체크 + 체크박스 (술자리 중에는 도착 후에도 수정 가능)
                if (!widget.isHost && !locked) ...[
                  const Text(
                    '내 정보 입력',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1B1B1B),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    arrived
                        ? '바꾸면 바로 저장돼요. 총무가 정산을 시작하기 전까지 고칠 수 있어요.'
                        : '오늘 먹고 마실 것들을 선택해주세요',
                    style: const TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                  const SizedBox(height: 16),

                  // 기본 체크박스
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.grey.shade100),
                    ),
                    child: Column(
                      children: [
                        CheckboxListTile(
                          title: const Text('음식 먹어요'),
                          subtitle: const Text('안주, 음식류 (시간 비례 분담)'),
                          value: _eatFood,
                          activeColor: const Color(0xFF1D9E75),
                          onChanged: (val) {
                            setState(() => _eatFood = val!);
                            _saveMyInfo();
                          },
                        ),
                        const Divider(height: 1),
                        CheckboxListTile(
                          title: const Text('일반 주류 마셔요'),
                          subtitle: const Text('소주·병맥주 (음주자끼리 시간 비례 분담)'),
                          value: _drinkAlcohol,
                          activeColor: const Color(0xFF1D9E75),
                          onChanged: (val) {
                            setState(() => _drinkAlcohol = val!);
                            _saveMyInfo();
                          },
                        ),
                        const Divider(height: 1),
                        CheckboxListTile(
                          title: const Text('음료수 마셔요'),
                          subtitle: const Text('콜라, 사이다 등'),
                          value: _drinkSoftDrink,
                          activeColor: const Color(0xFF1D9E75),
                          onChanged: (val) {
                            setState(() => _drinkSoftDrink = val!);
                            _saveMyInfo();
                          },
                        ),
                        if (_drinkSoftDrink)
                          Padding(
                            padding:
                            const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            child: Row(
                              children: [
                                const Text('음료수 개수:',
                                    style: TextStyle(fontSize: 14)),
                                const SizedBox(width: 16),
                                IconButton(
                                  onPressed: _softDrinkCount > 0
                                      ? () {
                                          setState(() => _softDrinkCount--);
                                          _saveMyInfo();
                                        }
                                      : null,
                                  icon: const Icon(
                                      Icons.remove_circle_outline),
                                  color: const Color(0xFF1D9E75),
                                ),
                                Text(
                                  '$_softDrinkCount',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                IconButton(
                                  onPressed: () {
                                    setState(() => _softDrinkCount++);
                                    _saveMyInfo();
                                  },
                                  icon:
                                  const Icon(Icons.add_circle_outline),
                                  color: const Color(0xFF1D9E75),
                                ),
                              ],
                            ),
                          ),
                        if (_drinkSoftDrink && _softDrinkCount == 0)
                          const Padding(
                            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                            child: Text(
                              '마신 음료수 개수를 적어 주세요. 개수만큼 음료값을 나눠요.',
                              style: TextStyle(color: Colors.red, fontSize: 13),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 개인 주문 섹션
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '개인 주문',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1B1B1B),
                            ),
                          ),
                          Text(
                            '나만 먹는 것 (본인 전액 부담)',
                            style:
                            TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ),
                      TextButton.icon(
                          onPressed: _showAddOrderDialog,
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('추가'),
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFF1D9E75),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  if (_personalOrders.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.grey.shade100),
                      ),
                      child: const Text(
                        '개인 주문 없음',
                        style: TextStyle(color: Colors.grey, fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                    )
                  else
                    ...List.generate(_personalOrders.length, (i) {
                      final order = _personalOrders[i];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey.shade100),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.receipt_outlined,
                                size: 18, color: Colors.grey),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                order['name'],
                                style: const TextStyle(
                                    fontWeight: FontWeight.w500),
                              ),
                            ),
                            Text(
                              '${order['price']}원',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1D9E75),
                              ),
                            ),
                            IconButton(
                                onPressed: () {
                                  setState(() => _personalOrders.removeAt(i));
                                  _saveMyInfo();
                                },
                                icon: const Icon(Icons.close,
                                    size: 18, color: Colors.grey),
                              ),
                          ],
                        ),
                      );
                    }),

                  if (_personalOrders.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        '합계: ${_personalOrders.fold<int>(0, (s, o) => s + (o['price'] as int))}원',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1D9E75),
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: arrived || _isLoading ? null : _arrive,
                      icon: const Icon(Icons.check_circle_outline),
                      label: Text(arrived ? '도착 완료' : '도착했어요!'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: arrived
                            ? Colors.grey
                            : const Color(0xFF1D9E75),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                    ),
                  ),
                  if (arrived) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: left ? null : _leave,
                        icon: const Icon(Icons.logout),
                        label: Text(left ? '퇴장 기록됨' : '먼저 가요 (퇴장 기록)'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                ],

                // 참여자 현황
                const Text(
                  '참여자 현황',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1B1B1B),
                  ),
                ),
                const SizedBox(height: 12),
                ...members.entries.map((entry) {
                  final member = entry.value as Map<String, dynamic>;
                  final arrived = member['arrivedAt'] != null;
                  final eats = member['eatFood'] ?? true;
                  final drinks = member['drinkAlcohol'] ?? false;
                  final drinksSoft = member['drinkSoftDrink'] ?? false;
                  final softCount = member['softDrinkCount'] ?? 0;
                  final isGuest = member['isGuest'] ?? false;
                  final personalTotal = member['personalTotal'] ?? 0;
                  final personalOrders =
                      member['personalOrders'] as List<dynamic>? ?? [];

                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade100),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          backgroundColor: arrived
                              ? const Color(0xFF1D9E75)
                              : Colors.grey.shade300,
                          radius: 20,
                          child: Text(
                            member['name'].toString().substring(0, 1),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    memberDisplayName(member),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                                  ),
                                  if (isGuest) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF3D7EFF)
                                            .withValues(alpha: 0.1),
                                        borderRadius:
                                        BorderRadius.circular(10),
                                      ),
                                      child: const Text(
                                        '게스트',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: Color(0xFF3D7EFF),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 4,
                                runSpacing: 4,
                                children: [
                                  if (eats)
                                    _Tag(
                                        label: '음식',
                                        color: Colors.green),
                                  if (drinks)
                                    _Tag(
                                        label: '일반주류',
                                        color: Colors.orange),
                                  if (!drinks)
                                    _Tag(
                                        label: '비음주',
                                        color: Colors.grey),
                                  if (drinksSoft)
                                    _Tag(
                                        label: softCount == 0 ? '음료수 개수 미입력' : '음료수 $softCount잔',
                                        color: Colors.blue),
                                  if (personalOrders.isNotEmpty)
                                    _Tag(
                                        label:
                                        '개인주문 $personalTotal원',
                                        color: Colors.deepPurple),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          arrived
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          color: arrived
                              ? const Color(0xFF1D9E75)
                              : Colors.grey,
                        ),
                      ],
                    ),
                  );
                }),

                // 총무 전용: 정산 전까지는 모임을 취소(삭제)할 수 있다.
                if (widget.isHost &&
                    (status == 'waiting' || status == 'started')) ...[
                  const SizedBox(height: 24),
                  Center(
                    child: TextButton.icon(
                      onPressed: _isLoading ? null : _cancelMeeting,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('모임 취소'),
                      style: TextButton.styleFrom(foregroundColor: Colors.red),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 총무가 모임을 취소해 모임 정보가 사라졌을 때 참여자 화면에 보여준다.
class _CancelledNotice extends StatelessWidget {
  const _CancelledNotice({required this.isGuest});

  final bool isGuest;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.event_busy, size: 56, color: Colors.grey),
            const SizedBox(height: 16),
            const Text(
              '총무가 모임을 취소했어요',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              '이 모임의 기록은 모두 삭제되었습니다.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 24),
            FilledButton(
              // 게스트는 이 모임방이 첫 화면일 수 있어 처음 화면부터 다시 연다.
              onPressed: () => isGuest
                  ? AppRoot.restart(context)
                  : Navigator.of(context).pop(),
              child: const Text('나가기'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String label;
  final Color color;

  const _Tag({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, color: color),
      ),
    );
  }
}

/// 모임 단계별 상단 배너 모양.
({Color color, IconData icon, String label}) _statusBanner(String status) {
  switch (status) {
    case 'started':
      return (color: const Color(0xFF1D9E75), icon: Icons.local_bar, label: '술자리 진행 중');
    case 'settling':
      return (color: const Color(0xFF3D7EFF), icon: Icons.calculate, label: '총무가 정산 중');
    case 'settled':
      return (color: const Color(0xFF455A64), icon: Icons.task_alt, label: '정산 완료');
    default:
      return (color: Colors.orange, icon: Icons.hourglass_top, label: '참여자 대기 중...');
  }
}

/// 정산 중·정산 완료일 때 참여자에게 입력 칸 대신 보여주는 안내.
/// 정산에 들어간 내 정보를 읽기 전용으로 함께 보여준다.
class _LockedNotice extends StatelessWidget {
  const _LockedNotice({required this.settled, required this.me});

  final bool settled;
  final Map<String, dynamic>? me;

  @override
  Widget build(BuildContext context) {
    final info = me ?? const <String, dynamic>{};
    final choices = [
      if (info['eatFood'] as bool? ?? true) '음식',
      if (info['drinkAlcohol'] as bool? ?? false) '일반 주류',
      if (info['drinkSoftDrink'] as bool? ?? false) '음료수 ${info['softDrinkCount'] ?? 0}잔',
    ];
    final orders = [
      for (final order in info['personalOrders'] as List<dynamic>? ?? const [])
        if (order is Map) (order['name'] ?? '').toString(),
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.lock_outline, size: 18, color: Colors.grey),
              const SizedBox(width: 6),
              Text(
                settled ? '정산이 끝났어요' : '총무가 정산 중이에요',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            settled
                ? '아래에서 최종 정산 결과를 확인할 수 있어요.'
                : '정산이 끝날 때까지 내 정보는 바꿀 수 없어요. 고칠 게 있으면 총무에게 말해 주세요.',
            style: const TextStyle(fontSize: 13, color: Colors.grey),
          ),
          const Divider(height: 24),
          Text('정산에 들어간 내 정보: ${choices.isEmpty ? '없음' : choices.join(', ')}',
              style: const TextStyle(fontSize: 13)),
          if (orders.isNotEmpty)
            Text('개인 주문: ${orders.join(', ')}', style: const TextStyle(fontSize: 13)),
        ],
      ),
    );
  }
}
