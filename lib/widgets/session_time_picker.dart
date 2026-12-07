import 'package:flutter/material.dart';

/// [showSessionTimePicker]의 결과. 시각을 골랐거나, 아래의 '술자리 시작
/// 시각'/'술자리 종료 시각' 버튼을 눌렀다.
class SessionTimePick {
  const SessionTimePick.time(TimeOfDay this.time) : useSessionBound = false;
  const SessionTimePick.sessionBound() : time = null, useSessionBound = true;

  /// 시계에서 고른 시각. [useSessionBound]이면 null.
  final TimeOfDay? time;

  /// 술자리 시작(도착 창) 또는 종료(퇴장 창) 시각을 그대로 쓰기로 했는지.
  final bool useSessionBound;
}

const _sessionBoundMarker = Object();

/// 한글 문구의 시간 선택 창. [sessionBoundLabel]이 있으면 시계 아래에 그
/// 문구의 버튼을 붙여, 누르면 술자리 시작/종료 시각을 바로 고를 수 있게 한다.
/// Flutter 기본 시간 선택 창은 취소·확인 옆에 버튼을 더 넣을 수 없어서
/// 창 바로 아래에 둔다. 취소하면 null.
Future<SessionTimePick?> showSessionTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  String? sessionBoundLabel,
}) async {
  final result = await showDialog<Object>(
    context: context,
    builder: (dialogContext) {
      final picker = TimePickerDialog(
        initialTime: initialTime,
        helpText: '시간 선택',
        cancelText: '취소',
        confirmText: '확인',
      );
      final label = sessionBoundLabel;
      if (label == null) return picker;
      return Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              picker,
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: () =>
                          Navigator.pop(dialogContext, _sessionBoundMarker),
                      icon: const Icon(Icons.flag_outlined, size: 18),
                      label: Text(label),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 52),
                        backgroundColor: Theme.of(dialogContext)
                            .colorScheme
                            .surfaceContainerHigh,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (result is TimeOfDay) return SessionTimePick.time(result);
  if (identical(result, _sessionBoundMarker)) {
    return const SessionTimePick.sessionBound();
  }
  return null;
}
