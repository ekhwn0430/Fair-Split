import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 정산 결과로 넘어가기 전에 띄우는 룰렛 팝업.
///
/// 당첨자는 계산기가 이미 정해 두었고([winnerIndex]), 룰렛은 그 결과를
/// 보여주는 연출이다. 그래서 몇 번을 열어도 같은 사람이 나온다.
/// '정산 결과 보기'를 누르면 true를 돌려준다.
Future<bool> showRouletteDialog(
  BuildContext context, {
  required List<String> names,
  required int winnerIndex,
  required int amount,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => RouletteDialog(
      names: names,
      winnerIndex: winnerIndex,
      amount: amount,
    ),
  );
  return confirmed ?? false;
}

class RouletteDialog extends StatefulWidget {
  const RouletteDialog({
    super.key,
    required this.names,
    required this.winnerIndex,
    required this.amount,
  });

  final List<String> names;
  final int winnerIndex;
  final int amount;

  @override
  State<RouletteDialog> createState() => _RouletteDialogState();
}

enum _Phase { ready, spinning, done }

class _RouletteDialogState extends State<RouletteDialog>
    with SingleTickerProviderStateMixin {
  static const _turns = 5;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );
  late final Animation<double> _curve =
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);

  // 당첨 칸 안에서 바늘이 멈출 위치(칸 가운데 기준, -0.3 ~ 0.3칸).
  final double _offsetInSegment = (Random().nextDouble() - 0.5) * 0.6;
  _Phase _phase = _Phase.ready;

  double get _segment => 2 * pi / widget.names.length;

  /// 바늘(위쪽)이 당첨 칸에 오도록 돌릴 최종 각도.
  double get _targetAngle =>
      2 * pi * _turns -
      (widget.winnerIndex + 0.5 + _offsetInSegment) * _segment;

  Future<void> _spin() async {
    setState(() => _phase = _Phase.spinning);
    await _controller.forward();
    if (mounted) setState(() => _phase = _Phase.done);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _won(int value) => value.toString().replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+$)'),
        (m) => '${m[1]},',
      );

  @override
  Widget build(BuildContext context) {
    final winner = widget.names[widget.winnerIndex];
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('룰렛', textAlign: TextAlign.center),
        content: SizedBox(
          width: 280,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '100원 단위로 정리하고 남은 ${_won(widget.amount)}원을 '
                '낼 한 명을 뽑아요.',
                textAlign: TextAlign.center,
                style: AppTextStyles.caption,
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: 240,
                height: 256,
                child: Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    Positioned(
                      top: 14,
                      child: AnimatedBuilder(
                        animation: _curve,
                        builder: (context, _) => CustomPaint(
                          size: const Size(240, 240),
                          painter: _WheelPainter(
                            widget.names,
                            _targetAngle * _curve.value,
                          ),
                        ),
                      ),
                    ),
                    const CustomPaint(
                      size: Size(26, 24),
                      painter: _PointerPainter(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 48,
                child: Center(
                  child: _phase == _Phase.done
                      ? Text(
                          '$winner님 당첨!\n남은 ${_won(widget.amount)}원을 더 내요.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: switch (_phase) {
                _Phase.ready => _spin,
                _Phase.spinning => null,
                _Phase.done => () => Navigator.of(context).pop(true),
              },
              child: Text(switch (_phase) {
                _Phase.ready => '돌리기',
                _Phase.spinning => '돌아가는 중...',
                _Phase.done => '정산 결과 보기',
              }),
            ),
          ),
        ],
      ),
    );
  }
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.names, this.rotation);

  final List<String> names;

  /// 시계 방향으로 돌린 각도(라디안).
  final double rotation;

  static const _colors = [
    Color(0xFF1D9B72),
    Color(0xFFF2A93B),
    Color(0xFF387BF5),
    Color(0xFFE5484D),
    Color(0xFF8B6FE8),
    Color(0xFF2BB5C8),
    Color(0xFF5BC0A0),
    Color(0xFFFF8A65),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final segment = 2 * pi / names.length;
    // 돌리기 전에는 0번 칸이 12시 방향에서 시작해 시계 방향으로 이어진다.
    final start = -pi / 2 + rotation;

    for (var i = 0; i < names.length; i++) {
      var color = _colors[i % _colors.length];
      // 칸 수가 색 수보다 하나 많으면 마지막 칸과 첫 칸 색이 겹치지 않게.
      if (i == names.length - 1 && i % _colors.length == 0 && i > 0) {
        color = _colors[1];
      }
      canvas.drawArc(
        rect,
        start + segment * i,
        segment,
        true,
        Paint()..color = color,
      );
      canvas.drawArc(
        rect,
        start + segment * i,
        segment,
        true,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );

      final mid = start + segment * (i + 0.5);
      final label = TextPainter(
        text: TextSpan(
          text: names[i],
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        maxLines: 1,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: radius * 0.75);
      // 이름은 바퀴가 돌아도 똑바로 서 있게 그린다.
      final at = center + Offset(cos(mid), sin(mid)) * (radius * 0.6);
      label.paint(canvas, at - Offset(label.width / 2, label.height / 2));
    }

    canvas.drawCircle(center, 14, Paint()..color = Colors.white);
    canvas.drawCircle(
      center,
      14,
      Paint()
        ..color = AppColors.divider
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_WheelPainter oldDelegate) =>
      oldDelegate.names != names || oldDelegate.rotation != rotation;
}

/// 바퀴 위에서 아래를 가리키는 바늘.
class _PointerPainter extends CustomPainter {
  const _PointerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = AppColors.textPrimary);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_PointerPainter oldDelegate) => false;
}
