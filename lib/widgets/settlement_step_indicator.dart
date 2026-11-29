import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 영수증 입력 → 참여자 설정 → 정산 결과로 이어지는 3단계 흐름 중 현재
/// 어디에 있는지 보여주는 간단한 표시. 화면 이동이나 뒤로 가기 동작에는
/// 영향을 주지 않는, 순수하게 보여주기 위한 위젯이다.
enum SettlementStep {
  receipt('영수증 입력 및 확인'),
  participants('참여자 설정'),
  result('정산 결과');

  const SettlementStep(this.label);

  final String label;
}

/// [SettlementStep.receipt]·[SettlementStep.participants]·
/// [SettlementStep.result] 화면 상단에서 공통으로 쓰는 진행 표시.
/// 여러 화면이 재사용하므로 별도 위젯으로 분리했다.
class SettlementStepIndicator extends StatelessWidget {
  const SettlementStepIndicator({super.key, required this.currentStep});

  final SettlementStep currentStep;

  @override
  Widget build(BuildContext context) {
    final currentIndex = SettlementStep.values.indexOf(currentStep);
    final stepNumber = (currentIndex + 1).toString().padLeft(2, '0');

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < SettlementStep.values.length; i++)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i <= currentIndex ? AppColors.primary : AppColors.divider,
              ),
            ),
          ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            'STEP $stepNumber · ${currentStep.label}',
            style: const TextStyle(
              color: AppColors.primary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
