import 'package:flutter/material.dart';

import '../services/account_recovery_service.dart';
import '../services/error_messages.dart';

/// 아이디(가입한 이메일) 찾기. 이름을 입력하면 그 이름으로 가입한 계정의
/// 질문을 보여주고, 질문을 골라 답을 맞히면 가린 이메일을 보여준다.
class FindIdScreen extends StatefulWidget {
  const FindIdScreen({super.key, this.service});

  final AccountRecoveryService? service;

  @override
  State<FindIdScreen> createState() => _FindIdScreenState();
}

class _FindIdScreenState extends State<FindIdScreen> {
  late final AccountRecoveryService _service =
      widget.service ?? AccountRecoveryService();
  final _nameController = TextEditingController();
  final _answerController = TextEditingController();

  List<({String uid, String question})>? _questions;
  String? _selectedUid;
  String? _foundEmail;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _nameController.dispose();
    _answerController.dispose();
    super.dispose();
  }

  Future<void> _searchQuestions() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '이름을 입력해주세요');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _foundEmail = null;
    });
    try {
      final questions = await _service.findQuestions(name);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _questions = questions;
        _selectedUid = questions.length == 1 ? questions.first.uid : null;
        if (questions.isEmpty) {
          _error = '이 이름으로 등록된 아이디 찾기 질문이 없어요.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = friendlyErrorMessage(e);
      });
    }
  }

  Future<void> _checkAnswer() async {
    final uid = _selectedUid;
    if (uid == null) {
      setState(() => _error = '질문을 골라주세요');
      return;
    }
    if (_answerController.text.trim().isEmpty) {
      setState(() => _error = '답을 입력해주세요');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final email = await _service.findMaskedEmail(
        name: _nameController.text,
        uid: uid,
        answer: _answerController.text,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _foundEmail = email;
        if (email == null) _error = '답이 맞지 않아요.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = friendlyErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final questions = _questions;
    final found = _foundEmail;
    return Scaffold(
      appBar: AppBar(title: const Text('아이디 찾기')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text(
              'Fair-Split의 아이디는 가입할 때 입력한 이메일입니다. 가입할 때 만든 '
              '질문에 답하면 이메일 일부를 알려드려요.',
              style: TextStyle(color: Colors.grey, height: 1.5),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _nameController,
              enabled: found == null,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _searchQuestions(),
              decoration: const InputDecoration(
                labelText: '가입한 이름',
                prefixIcon: Icon(Icons.person_outline, size: 20),
              ),
            ),
            const SizedBox(height: 12),
            if (questions == null || questions.isEmpty)
              FilledButton(
                onPressed: _busy ? null : _searchQuestions,
                child: const Text('다음'),
              ),
            if (questions != null && questions.isNotEmpty && found == null) ...[
              const SizedBox(height: 12),
              const Text(
                '내가 만든 질문을 골라주세요',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: _selectedUid,
                onChanged: (value) => setState(() => _selectedUid = value),
                child: Column(
                  children: [
                    for (final q in questions)
                      RadioListTile<String>(
                        value: q.uid,
                        title: Text(q.question),
                        contentPadding: EdgeInsets.zero,
                      ),
                  ],
                ),
              ),
              TextField(
                controller: _answerController,
                onSubmitted: (_) => _checkAnswer(),
                decoration: const InputDecoration(
                  labelText: '답',
                  helperText: '띄어쓰기와 대소문자는 구분하지 않아요',
                  prefixIcon: Icon(Icons.key_outlined, size: 20),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _checkAnswer,
                child: const Text('아이디 확인'),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
            if (found != null) ...[
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FAF6),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    const Text('가입한 아이디(이메일)'),
                    const SizedBox(height: 8),
                    Text(
                      found,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1D9E75),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '보안을 위해 일부만 보여드려요.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('로그인으로 돌아가기'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
