import 'package:flutter/material.dart';

import '../models/settlement_models.dart';
import '../services/gemini_receipt_service.dart';
import '../services/receipt_storage_service.dart';
import '../services/settlement_draft_store.dart';
import '../theme/app_theme.dart';
import 'participant_input_screen.dart';

/// 저장된 영수증의 원본 사진과 분석 결과를 보여주는 화면.
///
/// Gemini API를 다시 호출하지 않고, 저장된 데이터만 읽어서 보여준다.
class ReceiptDetailScreen extends StatefulWidget {
  const ReceiptDetailScreen({
    super.key,
    required this.receipt,
    required this.storage,
    this.meeting,
    this.draftStore,
  });

  final StoredReceipt receipt;
  final ReceiptStorageService storage;

  /// 모임방에서 들어왔으면 그 모임 기록.
  final MeetingContext? meeting;

  /// 정산 중 작성 값을 임시 저장할 곳.
  final SettlementDraftStore? draftStore;

  @override
  State<ReceiptDetailScreen> createState() => _ReceiptDetailScreenState();
}

class _ReceiptDetailScreenState extends State<ReceiptDetailScreen> {
  bool _isDeleting = false;
  String? _errorMessage;

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('영수증 삭제'),
        content: const Text('이 영수증을 삭제하시겠습니까? 되돌릴 수 없습니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() {
      _isDeleting = true;
      _errorMessage = null;
    });

    try {
      await widget.storage.delete(widget.receipt.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isDeleting = false;
        _errorMessage = error is ReceiptStorageException
            ? error.message
            : '영수증을 삭제하지 못했습니다.';
      });
    }
  }

  void _settleWithThisReceipt() {
    // Gemini를 다시 호출하지 않고, 저장된 분석 결과(사진·메뉴·가격·수량·분류)
    // 그대로 참여자 입력 화면으로 넘긴다. 저장된 원본 데이터는 건드리지 않는다.
    final workingSet = fromArchivedReceiptAnalysis(widget.receipt.analysis);

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ParticipantInputScreen.forMeeting(
          workingSet: workingSet,
          meeting: widget.meeting,
          draftStore: widget.draftStore,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final analysis = widget.receipt.analysis;
    final imageFile = widget.receipt.imageFile;
    final itemsTotal = analysis.items.fold<int>(0, (sum, item) => sum + item.price);
    final date = analysis.paidAt ?? widget.receipt.savedAt;

    return Scaffold(
      appBar: AppBar(
        title: const Text('영수증 상세'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: '삭제',
            onPressed: _isDeleting ? null : _confirmDelete,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppDimens.screenPadding,
            16,
            AppDimens.screenPadding,
            16,
          ),
          children: [
            _SummaryCard(date: date, total: analysis.totalAmount ?? itemsTotal),
            const SizedBox(height: 16),
            if (imageFile != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(AppDimens.cardRadius),
                child: Image.file(imageFile),
              )
            else
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 24),
                decoration: BoxDecoration(
                  color: AppColors.cardBackground,
                  borderRadius: BorderRadius.circular(AppDimens.cardRadius),
                ),
                child: const Column(
                  children: [
                    Icon(Icons.edit_note, color: AppColors.textSecondary, size: 32),
                    SizedBox(height: 8),
                    Text('직접 입력한 영수증', style: TextStyle(color: AppColors.textSecondary)),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            const Text('주문 내역', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    for (var i = 0; i < analysis.items.length; i++) ...[
                      _ReadOnlyItemRow(item: analysis.items[i]),
                      if (i != analysis.items.length - 1) const Divider(height: 20),
                    ],
                    const Divider(height: 24),
                    _AmountRow(label: '항목 합계', amount: itemsTotal),
                    if (analysis.totalAmount != null) ...[
                      const SizedBox(height: 4),
                      _AmountRow(label: '영수증 총액', amount: analysis.totalAmount!, emphasize: true),
                    ],
                  ],
                ),
              ),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 16),
              Text(
                _errorMessage!,
                style: const TextStyle(color: AppColors.error),
                textAlign: TextAlign.center,
              ),
            ],
            if (_isDeleting) ...[
              const SizedBox(height: 16),
              const Center(child: CircularProgressIndicator(color: AppColors.primary)),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _isDeleting ? null : _settleWithThisReceipt,
              icon: const Icon(Icons.calculate_outlined),
              label: const Text('이 영수증으로 정산하기'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.date, required this.total});

  final DateTime date;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(AppDimens.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_formatDateTime(date), style: TextStyle(color: Colors.white.withValues(alpha: 0.85))),
          const SizedBox(height: 6),
          Text(
            '${_formatWon(total)}원',
            style: AppTextStyles.amountLarge.copyWith(color: Colors.white),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _ReadOnlyItemRow extends StatelessWidget {
  const _ReadOnlyItemRow({required this.item});

  final ReceiptItem item;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.name,
                style: const TextStyle(color: AppColors.textPrimary),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '수량 ${item.quantity} · ${item.category.label}',
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        Text('${_formatWon(item.price)}원', style: const TextStyle(color: AppColors.textPrimary)),
      ],
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({required this.label, required this.amount, this.emphasize = false});

  final String label;
  final int amount;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: AppColors.textPrimary,
      fontWeight: emphasize ? FontWeight.w700 : FontWeight.w400,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [Text(label, style: style), Text('${_formatWon(amount)}원', style: style)],
      ),
    );
  }
}

String _formatWon(int amount) =>
    amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

String _formatDateTime(DateTime value) {
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return '${value.year}-${twoDigits(value.month)}-${twoDigits(value.day)} '
      '${twoDigits(value.hour)}:${twoDigits(value.minute)}';
}
