import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/settlement_models.dart';
import '../theme/app_theme.dart';

/// 송금 정보 안내 팝업.
///
/// 받는 사람(결제자)의 이름·은행명·계좌번호와 보낼 금액을 화면 아래에서
/// 올라오는 바텀시트로 보여주고, 계좌번호를 복사할 수 있게 한다. 계좌
/// 정보가 없으면 미등록 안내만 보여주며, 실제로 존재하는 계좌번호를
/// 임의로 지어내 보여주지 않는다.
///
/// 계좌번호 복사는 편의 기능일 뿐 송금 완료 처리와는 무관하다. 완료 체크는
/// 이 바텀시트가 아니라 정산 결과 화면에서 참여자가 직접 한다. 기존
/// 호출 쪽(SettlementResultScreen)은 그대로 [TransferDialog.show]만
/// 부르면 되도록, 호출 인터페이스는 이전과 같게 유지했다.
class TransferDialog extends StatelessWidget {
  const TransferDialog({
    super.key,
    required this.payerName,
    required this.bankAccount,
    required this.amount,
  });

  final String payerName;
  final BankAccount? bankAccount;
  final int amount;

  static Future<void> show(
    BuildContext context, {
    required String payerName,
    required BankAccount? bankAccount,
    required int amount,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => TransferDialog(
        payerName: payerName,
        bankAccount: bankAccount,
        amount: amount,
      ),
    );
  }

  Future<void> _copyAccountNumber(BuildContext context, String accountNumber) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await Clipboard.setData(ClipboardData(text: accountNumber));
      messenger?.showSnackBar(const SnackBar(content: Text('계좌번호를 복사했습니다.')));
    } catch (_) {
      messenger?.showSnackBar(const SnackBar(content: Text('계좌번호 복사에 실패했습니다.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = bankAccount;
    final hasAccount = account != null && account.isComplete;

    return SafeArea(
      top: false,
      child: Padding(
        // 키보드가 올라와도(이 화면 자체엔 입력칸이 없지만 안전하게) 내용이
        // 가려지지 않게 한다.
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppDimens.screenPadding,
            12,
            AppDimens.screenPadding,
            20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 상단 드래그 핸들.
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(
                      color: AppColors.primarySoft,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.account_balance, color: AppColors.primary, size: 20),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('송금 정보', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: '닫기',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(payerName, style: const TextStyle(color: AppColors.textSecondary)),
              const SizedBox(height: 4),
              Text(
                '${_formatWon(amount)}원',
                style: AppTextStyles.amountLarge,
                softWrap: true,
              ),
              const SizedBox(height: 20),
              if (hasAccount)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.inputBackground,
                    borderRadius: BorderRadius.circular(AppDimens.controlRadius),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _InfoRow(label: '은행', value: account.bankName),
                      const SizedBox(height: 10),
                      _InfoRow(label: '계좌번호', value: account.accountNumber),
                      const SizedBox(height: 10),
                      _InfoRow(label: '예금주', value: account.accountHolder),
                    ],
                  ),
                )
              else
                const _UnregisteredAccountNotice(),
              if (hasAccount) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => _copyAccountNumber(context, account.accountNumber),
                  icon: const Icon(Icons.copy_outlined),
                  label: const Text('계좌번호 복사'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 64,
          child: Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        ),
        const SizedBox(width: 8),
        // 긴 계좌번호도 줄바꿈으로 흡수해 overflow를 막는다. 앞자리 0은
        // 계좌번호를 문자열 그대로 보여주므로 그대로 유지된다.
        Expanded(
          child: Text(
            value,
            softWrap: true,
            style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textPrimary),
          ),
        ),
      ],
    );
  }
}

class _UnregisteredAccountNotice extends StatelessWidget {
  const _UnregisteredAccountNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.inputBackground,
        borderRadius: BorderRadius.circular(AppDimens.controlRadius),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: AppColors.textSecondary),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              '결제자의 계좌 정보가 등록되지 않았습니다. 결제자에게 직접 계좌번호를'
              ' 물어봐 주세요.',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatWon(int amount) =>
    amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
