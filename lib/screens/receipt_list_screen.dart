import 'package:flutter/material.dart';

import '../models/settlement_models.dart';
import '../services/receipt_storage_service.dart';
import '../services/settlement_draft_store.dart';
import '../theme/app_theme.dart';
import 'receipt_detail_screen.dart';

/// 앱 내부에 저장된 영수증 목록을 보여주는 화면.
class ReceiptListScreen extends StatefulWidget {
  const ReceiptListScreen({
    super.key,
    required this.storage,
    this.meeting,
    this.draftStore,
  });

  final ReceiptStorageService storage;

  /// 모임방에서 들어왔으면 그 모임 기록(상세 화면을 거쳐 정산까지 넘긴다).
  final MeetingContext? meeting;

  /// 정산 중 작성 값을 임시 저장할 곳(상세 → 참여자 입력까지 넘긴다).
  final SettlementDraftStore? draftStore;

  @override
  State<ReceiptListScreen> createState() => _ReceiptListScreenState();
}

class _ReceiptListScreenState extends State<ReceiptListScreen> {
  late Future<List<StoredReceipt>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.storage.loadAll();
  }

  void _reload() {
    setState(() {
      _future = widget.storage.loadAll();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('영수증 보관함')),
      body: FutureBuilder<List<StoredReceipt>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator(color: AppColors.primary));
          }

          if (snapshot.hasError) {
            final error = snapshot.error;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error is ReceiptStorageException
                      ? error.message
                      : '저장된 영수증을 불러오지 못했습니다.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ),
            );
          }

          final receipts = snapshot.data ?? [];

          if (receipts.isEmpty) {
            return const _EmptyState();
          }

          final groups = _groupByMonth(receipts);

          return RefreshIndicator(
            onRefresh: () async => _reload(),
            color: AppColors.primary,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppDimens.screenPadding,
                16,
                AppDimens.screenPadding,
                16,
              ),
              children: [
                Text(
                  '총 ${receipts.length}건의 영수증',
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                for (final group in groups) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      group.monthLabel,
                      style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                  ),
                  for (final receipt in group.receipts) ...[
                    _ReceiptCard(
                      receipt: receipt,
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => ReceiptDetailScreen(
                              receipt: receipt,
                              storage: widget.storage,
                              meeting: widget.meeting,
                              draftStore: widget.draftStore,
                            ),
                          ),
                        );
                        _reload();
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MonthGroup {
  _MonthGroup(this.monthLabel, this.receipts);

  final String monthLabel;
  final List<StoredReceipt> receipts;
}

/// 결제일(없으면 저장일) 기준으로 영수증을 월별로 묶는다. 목록은 이미
/// [ReceiptStorageService.loadAll]에서 최신순으로 정렬돼 있으므로, 그
/// 순서를 그대로 유지한 채 같은 달끼리만 묶는다.
List<_MonthGroup> _groupByMonth(List<StoredReceipt> receipts) {
  final groups = <_MonthGroup>[];

  for (final receipt in receipts) {
    final label = _monthLabelFor(receipt);
    if (groups.isNotEmpty && groups.last.monthLabel == label) {
      groups.last.receipts.add(receipt);
    } else {
      groups.add(_MonthGroup(label, [receipt]));
    }
  }

  return groups;
}

String _monthLabelFor(StoredReceipt receipt) {
  final date = receipt.analysis.paidAt ?? receipt.savedAt;
  return '${date.year}년 ${date.month}월';
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({required this.receipt, required this.onTap});

  final StoredReceipt receipt;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final analysis = receipt.analysis;
    final date = analysis.paidAt ?? receipt.savedAt;
    // 사진이 있으면 Gemini 분석, 없으면 직접 입력(분석 로직은 사진을
    // 저장하지 않는 경로가 없으므로 이 구분은 항상 정확하다).
    final isAiAnalyzed = receipt.imageFile != null;

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimens.cardRadius),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: AppColors.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isAiAnalyzed ? Icons.auto_awesome : Icons.edit_note,
                  color: AppColors.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(_formatDate(date), style: const TextStyle(color: AppColors.textSecondary)),
                        const SizedBox(width: 6),
                        _Badge(label: isAiAnalyzed ? 'AI 분석' : '직접 입력'),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '메뉴 ${analysis.items.length}건',
                      style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (analysis.totalAmount != null)
                Text(
                  '${_formatWon(analysis.totalAmount!)}원',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, color: AppColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: AppColors.inputBackground,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.inbox_outlined, size: 64, color: AppColors.textSecondary),
          SizedBox(height: 12),
          Text('저장된 영수증이 없습니다.', style: TextStyle(color: AppColors.textSecondary)),
        ],
      ),
    );
  }
}

String _formatWon(int amount) =>
    amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

String _formatDate(DateTime value) {
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return '${value.year}.${twoDigits(value.month)}.${twoDigits(value.day)}';
}
