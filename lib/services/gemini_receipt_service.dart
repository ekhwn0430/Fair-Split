
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_generative_ai/google_generative_ai.dart';

/// 영수증 항목의 분류.
enum ReceiptItemCategory {
  food('food', '음식'),
  regularAlcohol('regular_alcohol', '일반주류'),
  premiumAlcohol('premium_alcohol', '고가주류'),
  beverage('beverage', '음료');

  const ReceiptItemCategory(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static ReceiptItemCategory fromApiValue(String value) {
    for (final category in values) {
      if (category.apiValue == value) {
        return category;
      }
    }

    throw const FormatException('알 수 없는 메뉴 분류입니다.');
  }
}

/// 영수증 메뉴 한 줄.
class ReceiptItem {
  const ReceiptItem({
    required this.name,
    required this.price,
    required this.quantity,
    required this.category,
    this.isPersonalOrder = false,
  });

  factory ReceiptItem.fromJson(Map<String, dynamic> json) {
    final name = json['name'];
    final price = json['price'];
    final quantity = json['quantity'];
    final category = json['category'];
    final isPersonalOrder = json['isPersonalOrder'];

    if (name is! String ||
        name.trim().isEmpty ||
        price is! num ||
        quantity is! num ||
        category is! String) {
      throw const FormatException(
        '영수증 메뉴 데이터 형식이 올바르지 않습니다.',
      );
    }

    if (!price.isFinite ||
        !quantity.isFinite ||
        price < 0 ||
        quantity <= 0 ||
        price != price.truncateToDouble() ||
        quantity != quantity.truncateToDouble()) {
      throw const FormatException(
        '영수증 메뉴의 가격 또는 수량이 올바르지 않습니다.',
      );
    }

    return ReceiptItem(
      name: name.trim(),
      price: price.toInt(),
      quantity: quantity.toInt(),
      category: ReceiptItemCategory.fromApiValue(category),
      // 기존에 저장된 영수증(이 필드가 없던 버전)은 모두 개인 주문이 아니었던
      // 것으로 간주한다.
      isPersonalOrder: isPersonalOrder == true,
    );
  }

  final String name;

  /// 단가가 아니라 해당 메뉴 줄의 합계 금액.
  final int price;

  final int quantity;
  final ReceiptItemCategory category;

  /// 정산 화면에서 '개인 주문'으로 지정됐던 항목인지.
  ///
  /// Gemini는 이 분류를 모르므로(3종 분류만 추출) 항상 false로 응답하며,
  /// 로컬 보관함에 저장할 때 정산 화면의 분류를 보존하기 위해서만 쓰인다.
  final bool isPersonalOrder;

  Map<String, dynamic> toJson() => {
        'name': name,
        'price': price,
        'quantity': quantity,
        'category': category.apiValue,
        'isPersonalOrder': isPersonalOrder,
      };
}

/// 영수증 전체 분석 결과.
class ReceiptAnalysis {
  const ReceiptAnalysis({
    required this.items,
    this.paidAt,
    this.totalAmount,
  });

  factory ReceiptAnalysis.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];

    if (rawItems is! List || rawItems.isEmpty) {
      throw const FormatException(
        '영수증에서 메뉴를 찾지 못했습니다.',
      );
    }

    final items = <ReceiptItem>[];

    for (final item in rawItems) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException(
          '영수증 메뉴 데이터가 잘못되었습니다.',
        );
      }

      items.add(ReceiptItem.fromJson(item));
    }

    DateTime? paidAt;

    final rawPaidAt = json['paidAt'];
    if (rawPaidAt is String && rawPaidAt.isNotEmpty) {
      paidAt = DateTime.tryParse(rawPaidAt);
    }

    int? totalAmount;

    final rawTotalAmount = json['totalAmount'];
    if (rawTotalAmount != null) {
      if (rawTotalAmount is! num ||
          !rawTotalAmount.isFinite ||
          rawTotalAmount < 0 ||
          rawTotalAmount != rawTotalAmount.truncateToDouble()) {
        throw const FormatException(
          '최종 결제 금액이 잘못되었습니다.',
        );
      }

      totalAmount = rawTotalAmount.toInt();
    }

    return ReceiptAnalysis(
      items: items,
      paidAt: paidAt,
      totalAmount: totalAmount,
    );
  }

  final List<ReceiptItem> items;
  final DateTime? paidAt;
  final int? totalAmount;

  Map<String, dynamic> toJson() => {
        'items': items.map((item) => item.toJson()).toList(),
        'paidAt': paidAt?.toIso8601String(),
        'totalAmount': totalAmount,
      };
}

/// 사용자에게 표시할 안전한 오류.
class ReceiptAnalysisException implements Exception {
  const ReceiptAnalysisException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Gemini를 이용한 영수증 분석 서비스.
///
/// 1순위 모델([primaryModelName])을 가장 먼저 호출하고, 사용량 한도
/// 초과(429)·모델 사용 불가(404)·서버 쪽 일시적 오류(5xx)·요청 시간 초과처럼
/// 모델을 바꾸면 해결될 가능성이 있는 오류일 때만 2순위 → 3순위 모델로
/// 순서대로 다시 시도한다([_isFallbackEligible]).
///
/// 잘못된 API 키, 인증 실패, 인터넷 연결 끊김처럼 모델을 바꿔도 해결되지
/// 않는 오류는 그 자리에서 바로 실패로 처리하고, 남은 모델을 추가로
/// 호출하지 않는다. 모델마다 최대 한 번씩만 호출하고 요청마다
/// [_requestTimeout]을 적용하므로 무한정 재시도하지 않는다.
class GeminiReceiptService {
  GeminiReceiptService({
    required String apiKey,
    String modelName = primaryModelName,
    String secondaryModelName = GeminiReceiptService.secondaryModelName,
    String tertiaryModelName = GeminiReceiptService.tertiaryModelName,
  }) : _models = [
          _buildModel(apiKey, modelName),
          _buildModel(apiKey, secondaryModelName),
          _buildModel(apiKey, tertiaryModelName),
        ];

  /// 기존 테스트 코드와의 호환성을 유지한다. 모델을 하나만 쓰므로 이
  /// 경로로 만든 서비스는 폴백 없이 해당 모델의 성공/실패만 그대로
  /// 돌려준다.
  GeminiReceiptService.withModel(GenerativeModel model) : _models = [model];

  /// 모델별 폴백 순서를 모킹으로 검증하기 위한 테스트 전용 생성자.
  /// 실제 Gemini API 키나 네트워크 호출 없이, [models]에 준 순서 그대로
  /// 시도한다.
  @visibleForTesting
  GeminiReceiptService.withModels(List<GenerativeModel> models)
      : _models = models;

  /// 1순위: 중간발표까지 정상 작동하던 모델. 항상 가장 먼저 호출한다.
  static const primaryModelName = 'gemini-3.1-flash-lite';

  /// 2순위: 1순위와 같은 체급(flash-lite)의 다음 세대 Stable(GA) 모델.
  /// 1순위가 한도 초과·일시 오류일 때 비슷한 속도·비용으로 대체한다.
  static const secondaryModelName = 'gemini-3.5-flash-lite';

  /// 3순위: 1·2순위와 다른 모델 계열(flash, lite 아님)의 Stable(GA) 모델.
  /// 세대/계열이 달라 호출 한도가 별도로 집계되는 최종 대안이다.
  static const tertiaryModelName = 'gemini-3.8-flash';

  /// 기존 코드가 참조할 수 있어 이름을 유지한다. 1순위 모델명과 같다.
  static const defaultModelName = primaryModelName;

  /// 모델 1개 호출당 응답을 기다리는 최대 시간.
  /// 네트워크가 끊겼거나 응답이 없을 때 무한정 대기하지 않게 한다.
  static const _requestTimeout = Duration(seconds: 20);

  final List<GenerativeModel> _models;

  static const _instructions = '''
당신은 한국 음식점 영수증 분석 도구입니다.

이미지에 실제로 보이는 내용만 추출하세요.
읽을 수 없는 정보는 추측하지 마세요.

추출 규칙:
- items에는 주문 메뉴만 포함합니다.
- 소계, 합계, 부가세, 할인, 결제수단은 제외합니다.
- name은 영수증에 적힌 메뉴명입니다.
- price는 해당 메뉴 줄의 합계 금액입니다.
- quantity는 수량이며 표시가 없으면 1입니다.
- paidAt은 YYYY-MM-DDTHH:mm:ss 형식입니다.
- 결제 시각을 읽을 수 없으면 null입니다.
- totalAmount는 영수증의 최종 결제 금액입니다.
- 할인된 금액이 있으면 최종 결제 금액을 사용합니다.
- 최종 결제 금액을 읽을 수 없으면 null입니다.
- 보이지 않는 금액을 임의로 계산하지 마세요.

분류 기준:
food:
음식, 안주, 식사 메뉴

beverage:
콜라, 사이다, 제로콜라, 환타, 탄산음료, 주스, 에이드, 생수, 커피, 차 등
알코올이 없는 음료

regular_alcohol:
소주, 병맥주, 막걸리, 청하 등 일반 주류

premium_alcohol:
생맥주, 하이볼, 와인, 샴페인, 위스키,
양주, 코냑, 사케, 고량주 등 고가 주류

반드시 지정된 JSON 형식으로 응답하세요.
''';

  static const _prompt =
      '이 영수증에서 메뉴, 수량, 금액, 결제 시각, '
      '최종 결제 금액을 추출하고 메뉴를 분류해 주세요.';

  static final _responseSchema = Schema.object(
    properties: {
      'items': Schema.array(
        items: Schema.object(
          properties: {
            'name': Schema.string(
              description: '영수증에 적힌 메뉴명',
            ),
            'price': Schema.integer(
              description: '해당 메뉴 줄의 합계 금액',
            ),
            'quantity': Schema.integer(
              description: '메뉴 수량',
            ),
            'category': Schema.enumString(
              enumValues: [
                'food',
                'regular_alcohol',
                'premium_alcohol',
                'beverage',
              ],
            ),
          },
          requiredProperties: [
            'name',
            'price',
            'quantity',
            'category',
          ],
        ),
      ),
      'paidAt': Schema.string(
        description: '결제 시각',
        nullable: true,
      ),
      'totalAmount': Schema.integer(
        description: '최종 결제 금액',
        nullable: true,
      ),
    },
    requiredProperties: [
      'items',
      'paidAt',
      'totalAmount',
    ],
  );

  static GenerativeModel _buildModel(
    String apiKey,
    String modelName,
  ) {
    return GenerativeModel(
      model: modelName,
      apiKey: apiKey,
      systemInstruction: Content.system(_instructions),
      generationConfig: GenerationConfig(
        temperature: 0,
        responseMimeType: 'application/json',
        responseSchema: _responseSchema,
      ),
    );
  }

  /// 영수증 이미지를 Gemini로 분석한다.
  ///
  /// 1순위 모델부터 차례로 시도한다. 모델을 바꾸면 해결될 가능성이 있는
  /// 오류([_isFallbackEligible]이 true)일 때만 다음 모델로 넘어가고,
  /// 그렇지 않은 오류나 마지막 모델의 실패는 바로 예외를 던진다.
  /// 모델마다 최대 한 번씩만 호출하므로 무한정 재시도하지 않는다.
  Future<ReceiptAnalysis> analyzeReceipt(
    Uint8List imageBytes, {
    String mimeType = 'image/jpeg',
  }) async {
    if (imageBytes.isEmpty) {
      throw const ReceiptAnalysisException(
        '이미지 파일이 비어 있습니다.',
      );
    }

    if (mimeType != 'image/jpeg' &&
        mimeType != 'image/png' &&
        mimeType != 'image/webp') {
      throw const ReceiptAnalysisException(
        '지원하지 않는 이미지 형식입니다.',
      );
    }

    Object lastError = const FormatException('Gemini 응답이 비어 있습니다.');

    for (var index = 0; index < _models.length; index++) {
      debugPrint('[Gemini] ${index + 1}/${_models.length}번째 모델 분석 시작');

      try {
        final response = await _models[index]
            .generateContent([
              Content.multi([
                TextPart(_prompt),
                DataPart(mimeType, imageBytes),
              ]),
            ])
            .timeout(_requestTimeout);

        final text = response.text;

        if (text == null || text.trim().isEmpty) {
          throw const FormatException(
            'Gemini 응답이 비어 있습니다.',
          );
        }

        final cleaned = _stripMarkdownCodeBlock(text);
        final decoded = jsonDecode(cleaned);

        if (decoded is! Map<String, dynamic>) {
          throw const FormatException(
            'Gemini 응답이 JSON 객체가 아닙니다.',
          );
        }

        final analysis = ReceiptAnalysis.fromJson(decoded);

        debugPrint('[Gemini] ${index + 1}/${_models.length}번째 모델에서 분석 성공');

        return analysis;
      } catch (error) {
        lastError = error;

        final isLastModel = index == _models.length - 1;
        final canFallback = !isLastModel && _isFallbackEligible(error);

        // API 키나 요청 URL이 포함될 수 있는 원본 오류는 출력하지 않는다.
        debugPrint(
          '[Gemini] ${index + 1}/${_models.length}번째 모델 실패'
          '(${canFallback ? '다음 모델로 재시도' : '중단'}): '
          '${_safeErrorMessage(error)}',
        );

        if (!canFallback) {
          throw ReceiptAnalysisException(_safeErrorMessage(error));
        }
        // 폴백 가능한 오류면 반복문이 자연스럽게 다음 모델로 넘어간다.
      }
    }

    // 각 반복은 성공 시 return, 실패 시 throw로 끝나므로 이 줄에는 도달하지
    // 않는다. 분석기가 모든 경로의 반환을 확인할 수 있도록 안전망만 둔다.
    throw ReceiptAnalysisException(_safeErrorMessage(lastError));
  }

  /// 모델을 바꾸면 해결될 가능성이 있는 오류인지 판단한다.
  ///
  /// true를 돌려주면 다음 순위 모델을 호출한다. false면 그 자리에서 바로
  /// 실패로 처리해, 해결되지 않을 오류 때문에 남은 모델을 불필요하게
  /// 반복 호출하지 않는다.
  static bool _isFallbackEligible(Object error) {
    // 잘못된 API 키·지원하지 않는 사용자 위치는 모델을 바꿔도 똑같이
    // 실패하므로 재시도하지 않는다.
    if (error is InvalidApiKey) return false;
    if (error is UnsupportedUserLocation) return false;

    // Gemini 응답 자체가 깨졌거나 기대한 형식이 아닌 경우는 모델 가용성
    // 문제가 아니라 데이터 문제로 보고 재시도하지 않는다.
    if (error is FormatException) return false;

    // 요청이 끝까지 끝나지 않고 시간이 초과된 경우, 해당 모델이 지금
    // 응답하지 못하는 상태일 수 있으므로 다음 모델을 시도해 본다.
    if (error is TimeoutException) return true;

    // 인터넷 연결 자체가 끊긴 경우(소켓 연결 실패)는 모델을 바꿔도
    // 해결되지 않으므로 더 호출하지 않는다.
    if (error is SocketException) return false;

    // SDK가 서버 응답을 바탕으로 던지는 예외(사용량 한도 초과, 모델
    // 사용 불가, 5xx 서버 오류 등)만 메시지 내용을 보고 판단한다.
    if (error is GenerativeAIException) {
      final message = error.message.toLowerCase();

      final isQuotaExceeded = message.contains('quota') ||
          message.contains('exhausted') ||
          message.contains('rate limit') ||
          message.contains('429');

      final isModelUnavailable = message.contains('not found') ||
          message.contains('not supported') ||
          message.contains('404');

      final isTransientServerError = message.contains('server error') ||
          message.contains('internal error') ||
          message.contains('unavailable') ||
          message.contains('503') ||
          message.contains('500');

      return isQuotaExceeded || isModelUnavailable || isTransientServerError;
    }

    // 분류할 수 없는 오류는 안전하게(재시도하지 않는 쪽으로) 처리한다.
    return false;
  }

  /// 오류 원문을 외부에 노출하지 않고 종류만 분류해 한국어 안내문으로
  /// 바꾼다. API 키나 요청 URL이 포함될 수 있는 원본 오류는 그대로
  /// 노출하지 않는다.
  static String _safeErrorMessage(Object error) {
    if (error is InvalidApiKey) {
      return 'API 키 인증에 실패했습니다.';
    }

    if (error is UnsupportedUserLocation) {
      return '현재 위치에서는 Gemini API를 사용할 수 없습니다.';
    }

    if (error is FormatException) {
      return '영수증 데이터 해석에 실패했습니다.';
    }

    if (error is TimeoutException) {
      return 'Gemini 응답 시간이 초과됐습니다.';
    }

    if (error is SocketException) {
      return '네트워크 연결에 실패했습니다.';
    }

    if (error is GenerativeAIException) {
      final message = error.message.toLowerCase();

      if (message.contains('quota') ||
          message.contains('exhausted') ||
          message.contains('rate limit') ||
          message.contains('429')) {
        return '무료 API 사용 한도에 도달했습니다. '
            '추가 호출 없이 직접 입력을 이용해 주세요.';
      }

      if (message.contains('not found') ||
          message.contains('not supported') ||
          message.contains('404')) {
        return '현재 API에서 해당 모델을 사용할 수 없습니다.';
      }

      if (message.contains('server error') ||
          message.contains('internal error') ||
          message.contains('unavailable') ||
          message.contains('503') ||
          message.contains('500')) {
        return 'Gemini 서버 또는 모델에 연결할 수 없습니다.';
      }

      if (message.contains('permission') || message.contains('403')) {
        return 'API 접근 권한이 없습니다.';
      }

      if (message.contains('invalid_argument') || message.contains('400')) {
        return 'Gemini 요청 형식이 올바르지 않습니다.';
      }

      return 'Gemini 요청 처리 중 오류가 발생했습니다.';
    }

    final message = error.toString().toLowerCase();

    if (message.contains('timeout') ||
        message.contains('socketexception') ||
        message.contains('clientexception')) {
      return '네트워크 연결에 실패했습니다.';
    }

    return '영수증 분석 중 오류가 발생했습니다.';
  }

  /// Gemini가 코드 블록으로 응답한 경우 JSON 부분만 추출한다.
  static String _stripMarkdownCodeBlock(String text) {
    final trimmed = text.trim();

    final pattern = RegExp(
      r'^```[a-zA-Z]*\s*([\s\S]*?)\s*```$',
    );

    final match = pattern.firstMatch(trimmed);

    return match != null
        ? match.group(1)!.trim()
        : trimmed;
  }
}
