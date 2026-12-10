import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/settlement_models.dart';
import '../services/alcohol_category_classifier.dart';
import '../services/settlement_draft_store.dart';
import '../theme/app_theme.dart';
import '../widgets/settlement_step_indicator.dart';

/// 영수증 사진 없이 메뉴를 직접 입력해 정산 품목을 만드는 화면.
///
/// 확인을 누르면 [ReceiptWorkingSet]을 돌려주며 닫힌다. 원본 사진이 없는
/// 영수증을 로컬 보관함(ReceiptStorageService)에 저장하는 일은 이 화면을
/// 호출한 쪽(ReceiptUploadScreen)이 담당한다.
class ReceiptManualEntryScreen extends StatefulWidget {
  const ReceiptManualEntryScreen({super.key, this.draft, this.onDraftChanged});

  /// 정산 중 임시 저장해 둔 값. 있으면 이 값으로 화면을 채운다.
  final ReceiptDraft? draft;

  /// 값이 바뀔 때마다 현재 화면 값을 알려준다(임시 저장용).
  final ValueChanged<ReceiptDraft>? onDraftChanged;

  @override
  State<ReceiptManualEntryScreen> createState() =>
      _ReceiptManualEntryScreenState();
}

class _ReceiptManualEntryScreenState extends State<ReceiptManualEntryScreen> {
  final List<_ManualItem> _items = [];
  late final TextEditingController _totalText;

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    _totalText = TextEditingController(text: draft?.totalText ?? '')
      ..addListener(_onChanged);
    if (draft != null && draft.rows.isNotEmpty) {
      for (final row in draft.rows) {
        final item = _ManualItem(id: generateLocalId());
        item.name.text = row.name;
        item.unitPriceText.text = row.unitPrice;
        item.quantityText.text = row.quantity;
        item.category.value = row.category;
        // 이어서 작성하는 항목 중 뭔가 적혀 있던 줄은 이미 건드린 칸으로 보고
        // 오류를 바로 보여준다. 빈 줄은 새로 연 것처럼 둔다.
        final started =
            row.name.trim().isNotEmpty || row.unitPrice.trim().isNotEmpty;
        item
          ..nameTouched = started
          ..unitPriceTouched = started;
        _items.add(item..addListener(_onChanged));
      }
      return;
    }
    _addItem();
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
        source: 'manual',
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
      ),
    );
  }

  void _addItem() {
    setState(() {
      _items.add(_ManualItem(id: generateLocalId())..addListener(_onChanged));
    });
  }

  void _removeItem(_ManualItem item) {
    setState(() => _items.remove(item));
    // 입력칸이 화면에서 빠진 뒤에 정리한다(포커스 노드를 쓰는 중에 지우지 않게).
    WidgetsBinding.instance.addPostFrameCallback((_) => item.dispose());
  }

  int get _itemsTotal =>
      _items.fold(0, (sum, item) => sum + (item.lineTotal ?? 0));

  int? get _totalAmount => int.tryParse(_totalText.text);

  bool get _isValid => _items.isNotEmpty && _items.every((item) => item.isValid);

  void _confirm() {
    // 다음 단계에서 뒤로 돌아왔을 때 지금 값 그대로 다시 열 수 있게 한다.
    _emitDraft();
    Navigator.of(context).pop(
      ReceiptWorkingSet(
        items: [for (final item in _items) item.toSettlementItem()],
        totalAmount: _totalAmount,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      // LayoutBuilder·Column 구조는 키보드가 올라와도 하단 합계·버튼 바가
      // 가려지지 않게 하는 기존 방식을 그대로 유지한다.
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
                  const Text('무엇을 주문했나요?', style: AppTextStyles.screenTitle),
                  const SizedBox(height: 16),
                  if (_items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Center(
                        child: Text('항목을 추가해 주세요.', style: TextStyle(color: AppColors.textSecondary)),
                      ),
                    )
                  else
                    for (final item in _items) ...[
                      _ManualItemCard(
                        item: item,
                        onDelete: _items.length > 1 ? () => _removeItem(item) : null,
                      ),
                      const SizedBox(height: 12),
                    ],
                  _AddItemButton(onTap: _addItem),
                ],
              ),
            ),
            _BottomBar(
              itemsTotal: _itemsTotal,
              totalText: _totalText,
              totalAmount: _totalAmount,
              onConfirm: _isValid ? _confirm : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// 직접 입력 중인 품목 한 줄의 입력 상태. 가격은 단가로 입력받고,
/// 수량을 곱해 줄 합계를 계산한다(저장되는 [SettlementItem.price]는 줄 합계).
class _ManualItem {
  _ManualItem({required this.id})
    : name = TextEditingController(),
      unitPriceText = TextEditingController(),
      quantityText = TextEditingController(text: '1'),
      category = ValueNotifier<ItemCategory>(ItemCategory.food) {
    // 콜라·사이다는 '음료', 소주·병맥주는 '일반주류', 생맥주·하이볼은
    // '고가주류'처럼 이름만 봐도 아는 메뉴는 분류를 맞춘다. 사용자가 분류를
    // 직접 바꾼 뒤에는 건드리지 않는다.
    name.addListener(() {
      if (_categoryTouched) return;
      final next = categoryFromMenuName(name.text);
      if (category.value != next) {
        _autoSetting = true;
        category.value = next;
        _autoSetting = false;
      }
    });
    category.addListener(() {
      if (!_autoSetting) _categoryTouched = true;
    });
  }

  bool _categoryTouched = false;
  bool _autoSetting = false;

  /// 구글 폼처럼 한 번 건드린 칸(입력했거나 들어갔다 나온 칸)에만 빨간
  /// 오류를 보여준다. 화면을 열자마자 빈 칸에 오류가 뜨지 않게 한다.
  final nameFocus = FocusNode();
  final unitPriceFocus = FocusNode();
  bool nameTouched = false;
  bool unitPriceTouched = false;

  String? get nameError =>
      nameTouched && !isNameValid ? '메뉴명을 입력하세요' : null;
  String? get unitPriceError =>
      unitPriceTouched && !isUnitPriceValid ? '단가를 입력하세요' : null;

  final String id;
  final TextEditingController name;
  final TextEditingController unitPriceText;
  final TextEditingController quantityText;
  final ValueNotifier<ItemCategory> category;

  int? get unitPrice => int.tryParse(unitPriceText.text);
  int? get quantity => int.tryParse(quantityText.text);
  int? get lineTotal =>
      unitPrice != null && quantity != null ? unitPrice! * quantity! : null;

  bool get isNameValid => name.text.trim().isNotEmpty;
  bool get isUnitPriceValid => unitPrice != null && unitPrice! >= 0;
  bool get isQuantityValid => quantity != null && quantity! > 0;
  bool get isValid => isNameValid && isUnitPriceValid && isQuantityValid;

  void addListener(VoidCallback listener) {
    // 커서 이동(선택 영역 변경)에도 알림이 오므로 글자가 바뀐 경우만 본다.
    var lastName = name.text;
    var lastUnitPrice = unitPriceText.text;
    name.addListener(() {
      if (name.text != lastName) nameTouched = true;
      lastName = name.text;
    });
    unitPriceText.addListener(() {
      if (unitPriceText.text != lastUnitPrice) unitPriceTouched = true;
      lastUnitPrice = unitPriceText.text;
    });
    nameFocus.addListener(() {
      if (!nameFocus.hasFocus && !nameTouched) {
        nameTouched = true;
        listener();
      }
    });
    unitPriceFocus.addListener(() {
      if (!unitPriceFocus.hasFocus && !unitPriceTouched) {
        unitPriceTouched = true;
        listener();
      }
    });
    name.addListener(listener);
    unitPriceText.addListener(listener);
    quantityText.addListener(listener);
    category.addListener(listener);
  }

  /// +/- 버튼으로 수량을 바꾼다. 기존처럼 직접 숫자를 입력해도 같은
  /// [quantityText]를 거치므로 두 방식이 항상 같은 값을 공유한다.
  void incrementQuantity() {
    final current = quantity ?? 0;
    quantityText.text = (current + 1).toString();
  }

  void decrementQuantity() {
    final current = quantity ?? 1;
    if (current <= 1) return;
    quantityText.text = (current - 1).toString();
  }

  SettlementItem toSettlementItem() => SettlementItem(
    id: id,
    name: name.text.trim(),
    price: lineTotal!,
    quantity: quantity!,
    category: category.value,
  );

  void dispose() {
    nameFocus.dispose();
    unitPriceFocus.dispose();
    name.dispose();
    unitPriceText.dispose();
    quantityText.dispose();
    category.dispose();
  }
}

/// 메뉴 한 건의 입력 영역을 담은 흰색 카드.
class _ManualItemCard extends StatelessWidget {
  const _ManualItemCard({required this.item, required this.onDelete});

  final _ManualItem item;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: item.name,
                    focusNode: item.nameFocus,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: '메뉴명',
                      errorText: item.nameError,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  tooltip: '항목 삭제',
                  onPressed: onDelete,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: item.unitPriceText,
                    focusNode: item.unitPriceFocus,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.end,
                    inputFormatters: _amountInputFormatters,
                    decoration: InputDecoration(
                      labelText: '단가',
                      suffixText: '원',
                      errorText: item.unitPriceError,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: _QuantityStepper(item: item),
                ),
              ],
            ),
            const SizedBox(height: 12),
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
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 수량을 -/+ 버튼으로 조절하면서도, 가운데 입력칸에 직접 숫자를 입력할 수
/// 있게 둔 수량 선택 위젯. 두 방식 모두 같은 [TextEditingController]을
/// 쓰므로 항상 값이 일치한다.
class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({required this.item});

  final _ManualItem item;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: AppDimens.controlHeight,
      decoration: BoxDecoration(
        color: AppColors.inputBackground,
        borderRadius: BorderRadius.circular(AppDimens.controlRadius),
      ),
      child: Row(
        children: [
          IconButton(
            iconSize: 20,
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: item.decrementQuantity,
          ),
          Expanded(
            child: TextField(
              controller: item.quantityText,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              decoration: const InputDecoration(
                border: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(3),
              ],
            ),
          ),
          IconButton(
            iconSize: 20,
            icon: const Icon(Icons.add_circle_outline),
            onPressed: item.incrementQuantity,
          ),
        ],
      ),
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
              Text(
                '메뉴 추가',
                style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 화면 하단에 고정되는 총 주문 금액 + 다음 버튼 영역.
class _BottomBar extends StatelessWidget {
  const _BottomBar({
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
    final mismatch = totalAmount != null && totalAmount != itemsTotal;

    return Material(
      color: AppColors.cardBackground,
      child: SafeArea(
        top: false,
        child: Padding(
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
                  labelText: '영수증 총액 (선택)',
                  suffixText: '원',
                  helperText: totalAmount == null
                      ? '총액을 입력하면 항목 합계와 비교합니다.'
                      : null,
                  helperMaxLines: 2,
                ),
              ),
              if (mismatch) ...[
                const SizedBox(height: 8),
                _MismatchWarning(difference: (totalAmount! - itemsTotal).abs()),
              ],
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text('총 주문 금액', style: TextStyle(color: AppColors.textSecondary)),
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

/// 메뉴명만으로 짐작한 분류. 모르면 '음식'.
ItemCategory categoryFromMenuName(String name) {
  if (isBeverageName(name)) return ItemCategory.beverage;
  final alcohol = classifyAlcoholByName(name);
  if (alcohol != null) return fromGeminiCategory(alcohol);
  return ItemCategory.food;
}
