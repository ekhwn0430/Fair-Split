import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/settlement_models.dart';
import '../services/alcohol_category_classifier.dart';
import '../services/gemini_receipt_service.dart';
import '../services/settlement_draft_store.dart';
import '../theme/app_theme.dart';
import '../widgets/settlement_step_indicator.dart';

/// 영수증 분석 결과를 확인하고 메뉴명, 단가, 수량, 분류를 고치거나
/// 항목을 추가·삭제하는 화면.
///
/// 확인 버튼을 누르면 정산 화면에서 쓸 [ReceiptWorkingSet]을 돌려주며
/// 닫힌다. 뒤로 가면 null을 돌려준다. 총액을 비워 두면 결과의 총액은 null이다.
class ReceiptEditScreen extends StatefulWidget {
  const ReceiptEditScreen({
    super.key,
    required this.analysis,
    this.draft,
    this.onDraftChanged,
  });

  final ReceiptAnalysis analysis;

  /// 정산 중 임시 저장해 둔 값. 있으면 [analysis] 대신 이 값으로 화면을 채운다.
  final ReceiptDraft? draft;

  /// 값이 바뀔 때마다 현재 화면 값을 알려준다(임시 저장용).
  final ValueChanged<ReceiptDraft>? onDraftChanged;

  DateTime? get paidAt => draft?.paidAt ?? analysis.paidAt;

  @override
  State<ReceiptEditScreen> createState() => _ReceiptEditScreenState();
}

class _ReceiptEditScreenState extends State<ReceiptEditScreen> {
  late List<_EditableItem> _items;
  late final TextEditingController _totalText;

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    if (draft != null) {
      _items = [
        for (final row in draft.rows)
          _EditableItem(
            id: generateLocalId(),
            name: row.name,
            unitPrice: row.unitPrice,
            quantity: row.quantity,
            category: row.category,
            isExpanded: false,
          )..addListener(_onChanged),
      ];
      _totalText = TextEditingController(text: draft.totalText)
        ..addListener(_onChanged);
      return;
    }
    _items = [
      for (final item in widget.analysis.items)
        _EditableItem(
          id: generateLocalId(),
          name: item.name,
          // Gemini가 돌려주는 item.price는 단가가 아니라 해당 줄의 합계
          // 금액이므로, 화면에서 수량과 함께 다룰 단가는 합계를 수량으로
          // 나누어 역산한다(보통 영수증은 단가 × 수량이 합계와 정확히
          // 맞아떨어진다). 나머지가 있으면(= 나누어떨어지지 않으면) 수정
          // 화면의 '항목 합계와 영수증 총액 차액' 경고로 드러난다.
          unitPrice: '${(item.price / item.quantity).round()}',
          quantity: '${item.quantity}',
          category: fromGeminiCategory(_resolveCategory(item)),
          // AI가 이미 인식한 항목이므로 기본은 접어서 간결하게 보여준다.
          isExpanded: false,
        )..addListener(_onChanged),
    ];
    _totalText = TextEditingController(
      text: widget.analysis.totalAmount?.toString() ?? '',
    )..addListener(_onChanged);
  }

  /// Gemini가 이미 '주류'로 분류한 항목만, 메뉴명으로 일반/고가 주류 등급을
  /// 보정한다. '음식'으로 분류된 항목은 이름에 우연히 비슷한 글자가 섞여
  /// 있어도 건드리지 않는다(음식을 주류로 잘못 바꾸는 위험을 피하기 위함).
  /// 메뉴명만으로 확신할 수 없으면 Gemini의 분류를 그대로 쓰고, 사용자가
  /// 화면에서 직접 바꿀 수 있다.
  ///
  /// 콜라·사이다처럼 이름만 봐도 음료인 메뉴는 Gemini가 '음식'으로 줘도
  /// '음료'로 바꾼다.
  ReceiptItemCategory _resolveCategory(ReceiptItem item) {
    if (item.category != ReceiptItemCategory.premiumAlcohol &&
        item.category != ReceiptItemCategory.regularAlcohol &&
        isBeverageName(item.name)) {
      return ReceiptItemCategory.beverage;
    }
    if (item.category == ReceiptItemCategory.food ||
        item.category == ReceiptItemCategory.beverage) {
      return item.category;
    }
    return classifyAlcoholByName(item.name) ?? item.category;
  }

  @override
  void dispose() {
    for (final item in _items) {
      item.dispose();
    }
    _totalText.dispose();
    super.dispose();
  }

  void _onChanged() => setState(() {});

  /// 화면 값이 바뀔 때마다(항목 추가·삭제 포함) 임시 저장값을 알린다.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _emitDraft();
  }

  void _emitDraft() {
    widget.onDraftChanged?.call(
      ReceiptDraft(
        source: 'scan',
        rows: [
          for (final item in _items)
            ReceiptDraftRow(
              name: item.name.text,
              unitPrice: item.unitPriceText.text,
              quantity: item.quantityText.text,
              category: item.category.value,
            ),
        ],
        totalText: _totalText.text,
        paidAt: widget.paidAt,
      ),
    );
  }

  void _addItem() {
    setState(() {
      _items.add(
        _EditableItem(
          id: generateLocalId(),
          name: '',
          unitPrice: '',
          quantity: '1',
          category: ItemCategory.food,
          // 새로 추가한 항목은 바로 입력할 수 있도록 편집 영역을 펼친다.
          isExpanded: true,
        )..addListener(_onChanged),
      );
    });
  }

  void _removeItem(_EditableItem item) {
    setState(() {
      _items.remove(item);
      item.dispose();
    });
  }

  void _toggleExpanded(_EditableItem item) {
    setState(() => item.isExpanded = !item.isExpanded);
  }

  int get _itemsTotal =>
      _items.fold(0, (sum, item) => sum + (item.lineTotal ?? 0));

  int? get _totalAmount => int.tryParse(_totalText.text);

  bool get _isValid => _items.every((item) => item.isValid);

  void _confirm() {
    // 다음 단계에서 뒤로 돌아왔을 때 지금 값 그대로 다시 열 수 있게 한다.
    _emitDraft();
    Navigator.of(context).pop(
      ReceiptWorkingSet(
        items: [for (final item in _items) item.toSettlementItem()],
        totalAmount: _totalAmount,
        paidAt: widget.paidAt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final paidAt = widget.paidAt;

    return Scaffold(
      appBar: AppBar(title: const Text('영수증 확인')),
      body: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppDimens.screenPadding,
                  0,
                  AppDimens.screenPadding,
                  16,
                ),
                children: [
                  const SettlementStepIndicator(currentStep: SettlementStep.receipt),
                  const SizedBox(height: 12),
                  const _AnalysisDoneBanner(),
                  if (paidAt != null) ...[
                    const SizedBox(height: 12),
                    _PaidAtRow(paidAt: paidAt),
                  ],
                  const SizedBox(height: 16),
                  if (_items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Center(
                        child: Text(
                          '추가된 메뉴가 없습니다. 항목을 추가해 주세요.',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ),
                    )
                  else
                    for (final item in _items) ...[
                      _ItemCard(
                        item: item,
                        onDelete: () => _removeItem(item),
                        onToggleExpanded: () => _toggleExpanded(item),
                      ),
                      const SizedBox(height: 12),
                    ],
                  _AddItemButton(onTap: _addItem),
                ],
              ),
            ),
            _Summary(
              itemsTotal: _itemsTotal,
              totalText: _totalText,
              totalAmount: _totalAmount,
              // 합계 차액 경고가 떠 있어도 확인할 수 있다. 할인이나 봉사료가 있으면
              // 항목이 정확해도 합계와 총액이 다를 수 있기 때문이다.
              onConfirm: _isValid && _items.isNotEmpty ? _confirm : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// 수정 중인 품목 한 줄의 입력 상태. 가격은 단가로 입력받고, 수량을 곱해
/// 항목 합계를 계산한다(저장되는 [SettlementItem.price]는 단가가 아니라
/// 항목 합계이며, 수량으로 다시 곱하지 않는다).
class _EditableItem {
  _EditableItem({
    required this.id,
    required String name,
    required String unitPrice,
    required String quantity,
    required ItemCategory category,
    required this.isExpanded,
  }) : name = TextEditingController(text: name),
       unitPriceText = TextEditingController(text: unitPrice),
       quantityText = TextEditingController(text: quantity),
       category = ValueNotifier<ItemCategory>(category);

  final String id;
  final TextEditingController name;
  final TextEditingController unitPriceText;
  final TextEditingController quantityText;
  final ValueNotifier<ItemCategory> category;

  /// 카드가 펼쳐져 있는지(상세 입력창이 보이는지). 접고 펼쳐도 위 컨트롤러는
  /// 그대로 유지되므로 입력한 값이 사라지지 않는다.
  bool isExpanded;

  int? get unitPrice => int.tryParse(unitPriceText.text);
  int? get quantity => int.tryParse(quantityText.text);
  int? get lineTotal =>
      unitPrice != null && quantity != null ? unitPrice! * quantity! : null;

  bool get isNameValid => name.text.trim().isNotEmpty;
  bool get isUnitPriceValid => unitPrice != null && unitPrice! >= 0;
  bool get isQuantityValid => quantity != null && quantity! > 0;
  bool get isValid => isNameValid && isUnitPriceValid && isQuantityValid;

  void addListener(VoidCallback listener) {
    name.addListener(listener);
    unitPriceText.addListener(listener);
    quantityText.addListener(listener);
    category.addListener(listener);
  }

  SettlementItem toSettlementItem() => SettlementItem(
    id: id,
    name: name.text.trim(),
    price: lineTotal!,
    quantity: quantity!,
    category: category.value,
  );

  void dispose() {
    name.dispose();
    unitPriceText.dispose();
    quantityText.dispose();
    category.dispose();
  }
}

class _AnalysisDoneBanner extends StatelessWidget {
  const _AnalysisDoneBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppDimens.controlRadius),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.auto_awesome, color: AppColors.primary),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'AI 분석이 완료됐습니다. 내용을 확인하고 필요하면 수정해 주세요.',
              style: TextStyle(color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _PaidAtRow extends StatelessWidget {
  const _PaidAtRow({required this.paidAt});

  final DateTime paidAt;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(Icons.schedule, size: 16, color: AppColors.textSecondary),
        const SizedBox(width: 6),
        Text(
          '결제 시각  ${_formatDateTime(paidAt)}',
          style: const TextStyle(color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// 메뉴 한 건의 카드. 접혀 있으면 요약만, 펼치면 상세 입력창을 보여준다.
class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.item,
    required this.onDelete,
    required this.onToggleExpanded,
  });

  final _EditableItem item;
  final VoidCallback onDelete;
  final VoidCallback onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ItemCardHeader(
              item: item,
              onDelete: onDelete,
              onToggleExpanded: onToggleExpanded,
            ),
            if (item.isExpanded) ...[
              const SizedBox(height: 12),
              _ItemEditFields(item: item),
            ] else if (!item.isValid) ...[
              const SizedBox(height: 6),
              const Row(
                children: [
                  Icon(Icons.error_outline, size: 16, color: AppColors.error),
                  SizedBox(width: 4),
                  Text('입력값을 확인해 주세요', style: TextStyle(color: AppColors.error, fontSize: 13)),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ItemCardHeader extends StatelessWidget {
  const _ItemCardHeader({
    required this.item,
    required this.onDelete,
    required this.onToggleExpanded,
  });

  final _EditableItem item;
  final VoidCallback onDelete;
  final VoidCallback onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ItemCategory>(
      valueListenable: item.category,
      builder: (context, category, _) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name.text.trim().isEmpty ? '(메뉴명 없음)' : item.name.text.trim(),
                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  if (!item.isExpanded)
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        _CategoryBadge(category: category),
                        if (item.unitPrice != null && item.quantity != null)
                          Text(
                            '단가 ${_formatWon(item.unitPrice!)}원 · 수량 ${item.quantity}개',
                            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                          ),
                      ],
                    ),
                ],
              ),
            ),
            if (!item.isExpanded && item.lineTotal != null)
              Padding(
                padding: const EdgeInsets.only(left: 8, top: 2),
                child: Text(
                  '${_formatWon(item.lineTotal!)}원',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              ),
            IconButton(
              icon: Icon(item.isExpanded ? Icons.check_circle_outline : Icons.edit_outlined, size: 20),
              tooltip: item.isExpanded ? '접기' : '수정',
              onPressed: onToggleExpanded,
              color: AppColors.primary,
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 20),
              tooltip: '항목 삭제',
              onPressed: onDelete,
              color: AppColors.textSecondary,
            ),
          ],
        );
      },
    );
  }
}

class _CategoryBadge extends StatelessWidget {
  const _CategoryBadge({required this.category});

  final ItemCategory category;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.inputBackground,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        category.label,
        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
    );
  }
}

/// 펼친 카드에서 보이는 메뉴명·단가·수량·분류 입력창과 줄 합계.
class _ItemEditFields extends StatelessWidget {
  const _ItemEditFields({required this.item});

  final _EditableItem item;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: item.name,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: '메뉴명',
            errorText: item.isNameValid ? null : '메뉴명을 입력하세요',
          ),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: item.unitPriceText,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.end,
                inputFormatters: _amountInputFormatters,
                decoration: InputDecoration(
                  labelText: '단가',
                  suffixText: '원',
                  errorText: item.isUnitPriceValid ? null : '단가를 입력하세요',
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: TextField(
                controller: item.quantityText,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.end,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(3),
                ],
                decoration: InputDecoration(
                  labelText: '수량',
                  errorText: item.isQuantityValid ? null : '수량을 입력하세요',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ValueListenableBuilder<ItemCategory>(
          valueListenable: item.category,
          builder: (context, category, _) {
            return DropdownButtonFormField<ItemCategory>(
              initialValue: category,
              decoration: const InputDecoration(labelText: '분류'),
              items: [
                for (final value in ItemCategory.values)
                  DropdownMenuItem(value: value, child: Text(value.label)),
              ],
              onChanged: (value) {
                if (value != null) item.category.value = value;
              },
            );
          },
        ),
        if (item.lineTotal != null) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              '줄 합계 ${_formatWon(item.lineTotal!)}원',
              style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ],
    );
  }
}

class _AddItemButton extends StatelessWidget {
  const _AddItemButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primarySoft,
      borderRadius: BorderRadius.circular(AppDimens.controlRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimens.controlRadius),
        child: const Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add, color: AppColors.primary, size: 20),
              SizedBox(width: 6),
              Text('항목 추가', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.itemsTotal,
    required this.totalText,
    required this.totalAmount,
    required this.onConfirm,
  });

  final int itemsTotal;
  final TextEditingController totalText;
  final int? totalAmount;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final total = totalAmount;
    final matches = total != null && total == itemsTotal;
    final mismatches = total != null && total != itemsTotal;

    return Material(
      color: AppColors.cardBackground,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppDimens.screenPadding,
            16,
            AppDimens.screenPadding,
            16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: totalText,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.end,
                inputFormatters: _amountInputFormatters,
                decoration: InputDecoration(
                  labelText: '영수증 총액',
                  suffixText: '원',
                  helperText: total == null ? '총액을 입력하면 항목 합계와 비교합니다.' : null,
                  helperMaxLines: 2,
                ),
              ),
              if (matches) ...[
                const SizedBox(height: 8),
                const _MatchBanner(),
              ],
              if (mismatches) ...[
                const SizedBox(height: 8),
                _MismatchWarning(difference: (total - itemsTotal).abs()),
              ],
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // 아래 금액은 항목들을 더한 값이다. 영수증 총액은 위 입력칸에 따로 있다.
                  const Text('항목 합계', style: TextStyle(color: AppColors.textSecondary)),
                  Flexible(
                    child: Text(
                      '${_formatWon(itemsTotal)}원',
                      style: AppTextStyles.amountLarge,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: onConfirm, child: const Text('다음')),
            ],
          ),
        ),
      ),
    );
  }
}

class _MatchBanner extends StatelessWidget {
  const _MatchBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppDimens.controlRadius),
      ),
      child: const Row(
        children: [
          Icon(Icons.check_circle, color: AppColors.primary, size: 20),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              '항목 합계와 영수증 총액이 일치합니다.',
              style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _MismatchWarning extends StatelessWidget {
  const _MismatchWarning({required this.difference});

  final int difference;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.error.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppDimens.controlRadius),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.warning_amber, color: AppColors.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '항목 합계와 영수증 총액이 ${_formatWon(difference)}원 다릅니다. '
                '메뉴명과 가격을 확인해 주세요.',
                style: const TextStyle(color: AppColors.error),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final _amountInputFormatters = <TextInputFormatter>[
  FilteringTextInputFormatter.digitsOnly,
  LengthLimitingTextInputFormatter(10),
];

String _formatWon(int amount) =>
    amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

String _formatDateTime(DateTime value) {
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return '${value.year}-${twoDigits(value.month)}-${twoDigits(value.day)} '
      '${twoDigits(value.hour)}:${twoDigits(value.minute)}';
}
