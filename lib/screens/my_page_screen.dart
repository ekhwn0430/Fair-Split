import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fair_split/services/account_recovery_service.dart';
import 'package:fair_split/services/account_validation.dart';
import 'package:fair_split/widgets/email_verification_gate.dart';
import 'package:fair_split/services/auth_service.dart';
import 'package:fair_split/services/error_messages.dart';

class MyPageScreen extends StatefulWidget {
  const MyPageScreen({super.key});

  @override
  State<MyPageScreen> createState() => _MyPageScreenState();
}

class _MyPageScreenState extends State<MyPageScreen> {
  final _authService = AuthService();
  final _db = FirebaseFirestore.instance;
  final _nameController = TextEditingController();
  final _accountNumberController = TextEditingController();
  final _accountHolderController = TextEditingController();
  bool _isLoading = false;
  bool _isEditing = false;
  Map<String, dynamic>? _profile;

  String _selectedBank = 'KB국민은행';
  String? _accountError;
  String? _holderError;

  /// 아이디 찾기 질문. 답은 원문을 저장하지 않으므로 바꿀 때만 입력받는다.
  final _questionController = TextEditingController();
  final _answerController = TextEditingController();
  String? _questionError;
  String? _answerError;

  /// 예금주를 직접 고쳤는지. 안 고쳤으면 회원가입처럼 이름을 따라간다.
  bool _holderEdited = false;

  String get _avatarInitial {
    final name = (_profile?['name'] ?? '').toString().trim();
    return name.isEmpty ? '?' : name.substring(0, 1);
  }

  bool get _emailVerified =>
      _authService.currentUser?.emailVerified ?? false;

  @override
  void dispose() {
    _nameController.dispose();
    _accountNumberController.dispose();
    _accountHolderController.dispose();
    _questionController.dispose();
    _answerController.dispose();
    super.dispose();
  }

  Future<void> _verifyEmail() async {
    await ensureEmailVerified(context);
    if (mounted) setState(() {});
  }

  /// 목록에 없는 은행명이 저장돼 있어도(예전 데이터) 화면이 깨지지 않게
  /// 그 이름을 선택지에 더한다.
  List<String> get _extraBanks =>
      majorBanks.contains(_selectedBank) || otherBanks.contains(_selectedBank)
          ? const []
          : [_selectedBank];

  @override
  void initState() {
    super.initState();
    _nameController.addListener(() {
      if (!_holderEdited) _accountHolderController.text = _nameController.text;
    });
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    setState(() => _isLoading = true);
    final profile = await _authService.getUserProfile();
    if (!mounted) return;
    if (profile != null) {
      setState(() {
        _profile = profile;
        _nameController.text = profile['name'] ?? '';
        final accountRaw = profile['accountNumber'] ?? '';
        final parts = accountRaw.split('|');
        if (parts.length == 3) {
          if (parts[0].trim().isNotEmpty) _selectedBank = parts[0].trim();
          _accountHolderController.text = parts[1];
          _accountNumberController.text = parts[2];
        } else {
          _accountNumberController.text = accountRaw;
        }
        _questionController.text =
            (profile['recoveryQuestion'] ?? '').toString();
        // 예금주가 비어 있으면 가입 이름으로 채워 둔다.
        if (_accountHolderController.text.trim().isEmpty) {
          _accountHolderController.text = _nameController.text;
        }
        // 예금주가 이름과 같으면 이름을 고칠 때 같이 바뀐다.
        _holderEdited = _accountHolderController.text.trim() !=
            _nameController.text.trim();
      });
    } else {
      // 프로필 문서가 없으면 바로 입력할 수 있게 수정 모드로 연다.
      setState(() => _isEditing = true);
    }
    if (mounted) setState(() => _isLoading = false);
  }

  /// 아이디 찾기 질문·답 입력의 문제. 답을 입력했을 때만 질문·답을 새로
  /// 저장한다. 이름이나 질문을 바꿨는데 답이 비어 있으면 막는다(답 원문이
  /// 없어서 새 이름·질문으로 다시 만들 수 없다).
  ({String? question, String? answer}) _recoveryErrors() {
    final answer = _answerController.text;
    final question = _questionController.text.trim();
    final savedQuestion = (_profile?['recoveryQuestion'] ?? '').toString();
    final hasRecovery = _profile?['recoveryAnswerHash'] != null;
    final nameChanged =
        _nameController.text.trim() != (_profile?['name'] ?? '').toString();
    if (answer.trim().isNotEmpty) {
      return (
        question: recoveryQuestionError(question),
        answer: recoveryAnswerError(answer),
      );
    }
    if (question != savedQuestion && question.isNotEmpty) {
      return (question: null, answer: '질문을 바꾸려면 답도 입력해주세요');
    }
    if (nameChanged && hasRecovery) {
      return (question: null, answer: '이름을 바꾸면 아이디 찾기 답을 다시 입력해야 해요');
    }
    return (question: null, answer: null);
  }

  Future<void> _saveProfile() async {
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('이름을 입력해주세요')),
      );
      return;
    }
    final accountError = accountNumberError(_accountNumberController.text);
    final holderError = accountHolderError(_accountHolderController.text);
    final recovery = _recoveryErrors();
    if (accountError != null ||
        holderError != null ||
        recovery.question != null ||
        recovery.answer != null) {
      setState(() {
        _accountError = accountError;
        _holderError = holderError;
        _questionError = recovery.question;
        _answerError = recovery.answer;
      });
      return;
    }
    setState(() {
      _accountError = null;
      _holderError = null;
      _questionError = null;
      _answerError = null;
      _isLoading = true;
    });
    try {
      final user = _authService.currentUser!;
      final uid = user.uid;
      // users 문서가 없는 계정(규칙이 막혀 있던 기간에 가입한 경우 등)도
      // 저장되도록 update 대신 merge로 쓴다.
      await _db.collection('users').doc(uid).set({
        'name': _nameController.text.trim(),
        'accountNumber': encodeStoredAccount(
          bankName: _selectedBank,
          accountHolder: _accountHolderController.text,
          accountNumber: _accountNumberController.text,
        ),
        if (user.email != null) 'email': user.email,
        if (_profile == null) 'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      if (_answerController.text.trim().isNotEmpty) {
        await AccountRecoveryService().saveRecovery(
          uid: uid,
          name: _nameController.text.trim(),
          email: _authService.currentUser?.email ?? '',
          question: _questionController.text,
          answer: _answerController.text,
        );
        _answerController.clear();
      }
      final refreshed = await _authService.getUserProfile();
      if (!mounted) return;
      setState(() {
        _profile = refreshed ?? _profile;
        _isEditing = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('프로필이 저장됐어요!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('저장하지 못했습니다. ${friendlyErrorMessage(e)}')),
        );
      }
    }
    if (mounted) setState(() => _isLoading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: const Text('마이페이지'),
        backgroundColor: Colors.white,
        actions: [
          TextButton(
            onPressed: () {
              if (_isEditing) {
                _saveProfile();
              } else {
                setState(() => _isEditing = true);
              }
            },
            child: Text(
              _isEditing ? '저장' : '수정',
              style: const TextStyle(
                color: Color(0xFF1D9E75),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 프로필 아바타
            Center(
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 40,
                    backgroundColor: const Color(0xFF1D9E75),
                    child: Text(
                      _avatarInitial,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    (_profile?['email'] ?? _authService.currentUser?.email ?? '')
                        .toString(),
                    style: const TextStyle(
                      color: Colors.grey,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (_emailVerified)
                    const Text(
                      '이메일 인증 완료',
                      style: TextStyle(fontSize: 12, color: Color(0xFF1D9E75)),
                    )
                  else
                    TextButton.icon(
                      onPressed: _verifyEmail,
                      icon: const Icon(Icons.mark_email_unread_outlined, size: 18),
                      label: const Text('이메일 인증하기'),
                      style: TextButton.styleFrom(foregroundColor: Colors.orange),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 32),

            // 이름
            _SectionTitle(title: '이름'),
            const SizedBox(height: 8),
            TextField(
              controller: _nameController,
              enabled: _isEditing,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.person_outline, size: 20),
                hintText: '이름 입력',
              ),
            ),
            const SizedBox(height: 24),

            // 계좌 정보
            _SectionTitle(title: '계좌 정보'),
            const SizedBox(height: 8),

            // 은행 선택
            DropdownButtonFormField<String>(
              initialValue: _selectedBank,
              decoration: const InputDecoration(
                labelText: '은행',
              ),
              items: [
                const DropdownMenuItem(
                  enabled: false,
                  value: null,
                  child: Text('── 주요 은행 ──',
                      style: TextStyle(color: Colors.grey, fontSize: 13)),
                ),
                ...[..._extraBanks, ...majorBanks].map((bank) => DropdownMenuItem(
                  value: bank,
                  child: Text(bank),
                )),
                const DropdownMenuItem(
                  enabled: false,
                  value: null,
                  child: Text('── 추가 은행 ──',
                      style: TextStyle(color: Colors.grey, fontSize: 13)),
                ),
                ...otherBanks.map((bank) => DropdownMenuItem(
                  value: bank,
                  child: Text(bank),
                )),
              ],
              onChanged: _isEditing
                  ? (value) {
                if (value != null) {
                  setState(() => _selectedBank = value);
                }
              }
                  : null,
            ),
            const SizedBox(height: 12),

            // 예금주
            TextField(
              controller: _accountHolderController,
              enabled: _isEditing,
              onChanged: (_) => _holderEdited = true,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.person_outline, size: 20),
                hintText: '예금주 이름',
                labelText: '예금주',
                errorText: _holderError,
              ),
            ),
            const SizedBox(height: 12),

            // 계좌번호
            TextField(
              controller: _accountNumberController,
              enabled: _isEditing,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.account_balance, size: 20),
                hintText: '계좌번호 (- 없이)',
                labelText: '계좌번호',
                errorText: _accountError,
              ),
            ),
            const SizedBox(height: 24),

            // 아이디 찾기 질문
            _SectionTitle(title: '아이디 찾기 질문'),
            const SizedBox(height: 4),
            Text(
              _profile?['recoveryAnswerHash'] == null
                  ? '아직 설정하지 않았어요. 이메일을 잊었을 때 쓸 질문과 답을 만들어 주세요.'
                  : '답은 안전하게 암호화해서 저장해요. 바꿀 때만 새 답을 입력하세요.',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _questionController,
              enabled: _isEditing,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.help_outline, size: 20),
                labelText: '질문',
                hintText: '남이 추측하기 어려운 질문',
                errorText: _questionError,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _answerController,
              enabled: _isEditing,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.key_outlined, size: 20),
                labelText: '답',
                hintText: '바꿀 때만 입력',
                errorText: _answerError,
              ),
            ),
            const SizedBox(height: 32),

            // 저장 버튼
            if (_isEditing)
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _saveProfile,
                  child: const Text('저장하기'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  const _SectionTitle({required this.title});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: Color(0xFF444444),
      ),
    );
  }
}