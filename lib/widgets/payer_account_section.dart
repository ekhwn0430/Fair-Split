import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/account_validation.dart';
import '../theme/app_theme.dart';

/// 결제자의 계좌 정보(은행·예금주·계좌번호) 입력칸.
///
/// 모임 정산에서는 결제자로 고른 참여자가 회원가입 때 등록한 계좌가 미리
/// 채워진다. 게스트처럼 등록된 계좌가 없으면 여기서 직접 입력한다.
///
/// 결제자 선택과 한 카드로 묶어서 보여주는 용도라, 이 위젯 자체는 카드로
/// 감싸지 않고 내용만 돌려준다(바깥쪽 카드는 참여자 입력 화면이 맡는다).
class PayerAccountSection extends StatelessWidget {
  const PayerAccountSection({
    super.key,
    required this.bankNameController,
    required this.accountHolderController,
    required this.accountNumberController,
  });

  final TextEditingController bankNameController;
  final TextEditingController accountHolderController;
  final TextEditingController accountNumberController;

  /// 계좌번호를 입력했는데 형식이 틀렸으면 안내 문구. 비어 있으면 null
  /// (계좌 정보 없이도 정산은 할 수 있다).
  static String? numberErrorOf(String number) =>
      number.trim().isEmpty ? null : accountNumberError(number);

  @override
  Widget build(BuildContext context) {
    final bank = bankNameController.text.trim();
    final banks = [
      if (bank.isNotEmpty && !majorBanks.contains(bank) && !otherBanks.contains(bank))
        bank,
      ...majorBanks,
      ...otherBanks,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 1),
        const SizedBox(height: 12),
        const Text(
          '결제자 계좌 정보 (선택)',
          style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
        ),
        const SizedBox(height: 4),
        const Text(
          '회원가입 때 등록한 계좌가 있으면 자동으로 채워집니다. 비워 두면 송금'
          ' 정보 팝업에 계좌 미등록으로 표시되고, 정산은 그대로 진행할 수 있습니다.',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          // 결제자를 바꾸면 다른 사람의 은행이 보이도록 값마다 새로 만든다.
          key: ValueKey(bank),
          initialValue: bank.isEmpty ? null : bank,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '은행명'),
          items: [
            for (final name in banks)
              DropdownMenuItem(value: name, child: Text(name)),
          ],
          onChanged: (value) {
            if (value != null) bankNameController.text = value;
          },
        ),
        const SizedBox(height: 8),
        TextField(
          controller: accountHolderController,
          decoration: const InputDecoration(labelText: '예금주'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: accountNumberController,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9-]'))],
          decoration: InputDecoration(
            labelText: '계좌번호',
            hintText: '- 없이 숫자만',
            errorText: numberErrorOf(accountNumberController.text),
          ),
        ),
      ],
    );
  }
}
