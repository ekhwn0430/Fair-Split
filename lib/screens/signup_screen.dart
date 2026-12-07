import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:fair_split/services/account_recovery_service.dart';
import 'package:fair_split/services/account_validation.dart';
import 'package:fair_split/widgets/email_verification_gate.dart';
import 'package:fair_split/services/auth_service.dart';
import 'home_screen.dart';
import 'package:fair_split/services/error_messages.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  final _accountHolderController = TextEditingController();
  final _accountNumberController = TextEditingController();
  final _questionController = TextEditingController();
  final _answerController = TextEditingController();
  final _authService = AuthService();
  String? _questionError;
  String? _answerError;
  bool _isLoading = false;

  String _selectedBank = 'KB국민은행';

  /// 예금주를 직접 고치기 전까지는 이름을 그대로 따라 채운다.
  bool _holderEdited = false;
  String? _accountError;

  @override
  void initState() {
    super.initState();
    _nameController.addListener(() {
      if (!_holderEdited) _accountHolderController.text = _nameController.text;
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    _accountHolderController.dispose();
    _accountNumberController.dispose();
    _questionController.dispose();
    _answerController.dispose();
    super.dispose();
  }

  Future<void> _signup() async {
    if (_nameController.text.trim().isEmpty ||
        _emailController.text.trim().isEmpty ||
        _passwordController.text.trim().isEmpty ||
        _accountHolderController.text.trim().isEmpty ||
        _accountNumberController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('모든 항목을 입력해주세요')),
      );
      return;
    }
    final accountError = accountNumberError(_accountNumberController.text);
    final questionError = recoveryQuestionError(_questionController.text);
    final answerError = recoveryAnswerError(_answerController.text);
    if (accountError != null || questionError != null || answerError != null) {
      setState(() {
        _accountError = accountError;
        _questionError = questionError;
        _answerError = answerError;
      });
      return;
    }

    setState(() => _isLoading = true);
    try {
      final credential = await _authService.signUp(
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
        name: _nameController.text.trim(),
        accountNumber: encodeStoredAccount(
          bankName: _selectedBank,
          accountHolder: _accountHolderController.text,
          accountNumber: _accountNumberController.text,
        ),
      );
      // 계정은 이미 만들어졌으므로, 아래 두 가지가 실패해도 가입은 끝낸다.
      // 아이디 찾기 질문은 마이페이지에서, 인증 메일은 모임을 만들 때 다시
      // 할 수 있다.
      var recoverySaved = true;
      try {
        await AccountRecoveryService().saveRecovery(
          uid: credential.user!.uid,
          name: _nameController.text.trim(),
          email: _emailController.text.trim(),
          question: _questionController.text,
          answer: _answerController.text,
        );
      } catch (_) {
        recoverySaved = false;
      }
      final mailError = await sendVerificationEmail();
      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        // 가입 중 Auth 계정이 생기는 순간 main.dart가 이 화면 아래 루트를
        // 이미 홈으로 바꿔 둔다. pushReplacement를 쓰면 홈이 두 개 쌓이므로
        // (뒤로가기 시 홈이 한 번 더 나옴) 쌓인 화면을 모두 지우고 홈 하나만
        // 남긴다. 새 홈은 users 문서 저장이 끝난 뒤 프로필을 읽는다.
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const HomeScreen()),
          (_) => false,
        );
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 6),
            content: Text(
              [
                mailError == null
                    ? '가입한 이메일로 인증 메일을 보냈어요. 인증해야 모임을 만들거나 참여할 수 있어요.'
                    : '인증 메일을 보내지 못했어요. 모임을 만들 때 다시 보낼 수 있어요.',
                if (!recoverySaved) '아이디 찾기 질문은 마이페이지에서 다시 저장해 주세요.',
              ].join('\n'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(e))),
        );
      }
    }
    if (mounted) setState(() => _isLoading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('회원가입'),
        backgroundColor: const Color(0xFF1D9E75),
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 16),
                // 이름
                TextField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: '이름',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                // 이메일
                TextField(
                  controller: _emailController,
                  decoration: const InputDecoration(
                    labelText: '이메일',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.emailAddress,
                ),
                const SizedBox(height: 16),
                // 비밀번호
                TextField(
                  controller: _passwordController,
                  decoration: const InputDecoration(
                    labelText: '비밀번호',
                    border: OutlineInputBorder(),
                  ),
                  obscureText: true,
                ),
                const SizedBox(height: 24),
                // 계좌 등록 섹션
                const Row(
                  children: [
                    Icon(Icons.account_balance, color: Color(0xFF1D9E75)),
                    SizedBox(width: 8),
                    Text(
                      '계좌 등록',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1D9E75),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // 은행 선택
                DropdownButtonFormField<String>(
                  initialValue: _selectedBank,
                  decoration: const InputDecoration(
                    labelText: '은행 선택',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(
                      enabled: false,
                      value: null,
                      child: Text('── 주요 은행 ──',
                          style: TextStyle(color: Colors.grey, fontSize: 13)),
                    ),
                    ...majorBanks.map((bank) => DropdownMenuItem(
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
                  onChanged: (value) {
                    if (value != null) setState(() => _selectedBank = value);
                  },
                ),
                const SizedBox(height: 16),
                // 예금주
                TextField(
                  controller: _accountHolderController,
                  onChanged: (_) => _holderEdited = true,
                  decoration: const InputDecoration(
                    labelText: '예금주',
                    hintText: '예금주 이름',
                    helperText: '본인 계좌가 아니면 예금주 이름으로 바꿔주세요',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                // 계좌번호
                TextField(
                  controller: _accountNumberController,
                  onChanged: (_) {
                    if (_accountError != null) {
                      setState(() => _accountError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: '계좌번호',
                    hintText: '계좌번호 입력 (- 없이)',
                    errorText: _accountError,
                    border: const OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                ),
                const SizedBox(height: 24),
                // 아이디 찾기 질문
                const Row(
                  children: [
                    Icon(Icons.help_outline, color: Color(0xFF1D9E75)),
                    SizedBox(width: 8),
                    Text(
                      '아이디 찾기 질문',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1D9E75),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  '이메일을 잊었을 때 이 질문에 답하면 찾을 수 있어요. 남이 추측하기 '
                  '어려운 질문을 직접 만들어 주세요. (예: 처음 산 휴대폰 기종은?)',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _questionController,
                  onChanged: (_) {
                    if (_questionError != null) {
                      setState(() => _questionError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: '질문',
                    errorText: _questionError,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _answerController,
                  onChanged: (_) {
                    if (_answerError != null) setState(() => _answerError = null);
                  },
                  decoration: InputDecoration(
                    labelText: '답',
                    helperText: '띄어쓰기와 대소문자는 구분하지 않아요',
                    errorText: _answerError,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _signup,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1D9E75),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: _isLoading
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Text('회원가입', style: TextStyle(fontSize: 18)),
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}