import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 결제자의 계좌 정보를 "임시로" 입력받는 데모용 위젯.
///
/// 이 프로젝트는 독립 시연용이라 회원가입에서 계좌 정보를 등록하는 기능이
/// 없다. 실제로는 다른 팀원이 구현한 로그인·회원가입에서 이미 등록된
/// 계좌 정보(은행명·예금주·계좌번호)를 그대로 받아
/// [Participant.bankAccount]에 넣어주면 된다.
///
/// 그 전까지 독립적으로 시연하기 위해 이 위젯으로 같은 모양의 값을 화면에서
/// 직접 입력받는다. 나중에 실제 연동을 붙일 때는 이 파일만 지우고, 호출하는
/// 쪽(참여자 입력 화면)에서 이 위젯을 쓰던 자리를 실제 계좌 정보로 바꾸면
/// 된다.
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

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 1),
        const SizedBox(height: 12),
        const Text(
          '결제자 계좌 정보 (임시 입력, 선택)',
          style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
        ),
        const SizedBox(height: 4),
        const Text(
          '비워 두면 송금 정보 팝업에 계좌 미등록으로 표시됩니다. 계좌 정보가'
          ' 없어도 정산은 그대로 진행할 수 있습니다.',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: bankNameController,
          decoration: const InputDecoration(labelText: '은행명'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: accountHolderController,
          decoration: const InputDecoration(labelText: '예금주'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: accountNumberController,
          // 계좌번호는 은행마다 자릿수·하이픈 표기가 달라 문자열로만
          // 다룬다. 숫자 전용 입력으로 제한하지 않는다(앞자리 0도 그대로
          // 유지된다).
          keyboardType: TextInputType.text,
          decoration: const InputDecoration(labelText: '계좌번호'),
        ),
      ],
    );
  }
}
