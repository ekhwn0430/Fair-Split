// GeminiReceiptService의 "1순위 → 2순위 → 3순위" 모델 순차 폴백과 예외 처리를
// 검증하는 테스트. 실제 Gemini API는 전혀 호출하지 않고, GenerativeModel의
// httpClient를 MockClient로 대체해 성공/실패 응답을 흉내 낸다
// (receipt_flow_test.dart·receipt_upload_screen_test.dart와 같은 방식).
//
// 각 모델은 테스트 전용 생성자 GeminiReceiptService.withModels(...)로
// 주입한다. 실제 apiKey/모델명 없이도 폴백 순서만 독립적으로 검증할 수
// 있다.
import 'dart:convert';
import 'dart:typed_data';

import 'package:fair_split/services/gemini_receipt_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final imageBytes = Uint8List.fromList([0, 1, 2, 3]);

  final successAnalysisJson = jsonEncode({
    'items': [
      {'name': '소주', 'price': 4000, 'quantity': 1, 'category': 'regular_alcohol'},
      {'name': '삼겹살', 'price': 18000, 'quantity': 1, 'category': 'food'},
    ],
    'paidAt': '2026-11-05T20:30:00',
    'totalAmount': 22000,
  });

  /// generateContent 성공 응답(Gemini candidates 형식)을 흉내 낸다.
  http.Response successResponse() => http.Response(
        jsonEncode({
          'candidates': [
            {
              'content': {
                'role': 'model',
                'parts': [
                  {'text': successAnalysisJson},
                ],
              },
              'finishReason': 'STOP',
            },
          ],
        }),
        200,
        headers: const {'content-type': 'application/json'},
      );

  /// 사용량 한도 초과(429 RESOURCE_EXHAUSTED)를 흉내 낸다.
  /// 모델 변경으로 해결될 가능성이 있는 오류다.
  http.Response quotaExceededResponse() => http.Response(
        jsonEncode({
          'error': {
            'code': 429,
            'message': 'Resource has been exhausted (e.g. check quota).',
            'status': 'RESOURCE_EXHAUSTED',
          },
        }),
        429,
      );

  /// 해당 모델을 더 이상 쓸 수 없음(404 NOT_FOUND)을 흉내 낸다.
  /// 모델 변경으로 해결될 가능성이 있는 오류다.
  http.Response modelNotFoundResponse() => http.Response(
        jsonEncode({
          'error': {
            'code': 404,
            'message':
                'models/test-model is not found for API version v1beta, '
                    'or is not supported for generateContent.',
            'status': 'NOT_FOUND',
          },
        }),
        404,
      );

  /// 서버 쪽 일시적 오류(503)를 흉내 낸다. 모델 변경으로 해결될 가능성이
  /// 있는 오류다. 500 이상 상태 코드는 SDK가 JSON을 읽기 전에 바로
  /// GenerativeAIException을 던진다.
  http.Response serverUnavailableResponse() => http.Response(
        jsonEncode({
          'error': {
            'code': 503,
            'message': 'The model is overloaded. Please try again later.',
            'status': 'UNAVAILABLE',
          },
        }),
        503,
      );

  /// 잘못된 API 키(API_KEY_INVALID)를 흉내 낸다. 모델을 바꿔도 해결되지
  /// 않는 오류다.
  http.Response invalidApiKeyResponse() => http.Response(
        jsonEncode({
          'error': {
            'message': 'API key not valid. Please pass a valid API key.',
            'details': [
              {'reason': 'API_KEY_INVALID'},
            ],
          },
        }),
        400,
      );

  /// [responses]를 순서대로 돌려주는 모델을 만든다(보통은 응답 1개).
  /// 호출 횟수를 셀 수 있도록 [onCalled]를 함께 받는다.
  GenerativeModel modelReturning(
    http.Response response, {
    required void Function() onCalled,
  }) {
    final mockClient = MockClient((request) async {
      onCalled();
      return response;
    });
    return GenerativeModel(
      model: 'test-model',
      apiKey: 'test-key',
      httpClient: mockClient,
    );
  }

  test('1순위 모델이 성공하면 2·3순위 모델은 호출하지 않는다', () async {
    var calls1 = 0, calls2 = 0, calls3 = 0;

    final service = GeminiReceiptService.withModels([
      modelReturning(successResponse(), onCalled: () => calls1++),
      modelReturning(successResponse(), onCalled: () => calls2++),
      modelReturning(successResponse(), onCalled: () => calls3++),
    ]);

    final analysis = await service.analyzeReceipt(imageBytes);

    // 기존 영수증 JSON 구조(메뉴 분류·가격·수량·결제 시각·총액)가 그대로
    // 유지되는지 함께 확인한다.
    expect(analysis.items, hasLength(2));
    expect(analysis.items[0].name, '소주');
    expect(analysis.items[0].category, ReceiptItemCategory.regularAlcohol);
    expect(analysis.items[1].category, ReceiptItemCategory.food);
    expect(analysis.totalAmount, 22000);
    expect(analysis.paidAt, DateTime(2026, 11, 5, 20, 30));

    expect(calls1, 1);
    expect(calls2, 0);
    expect(calls3, 0);
  });

  test('1순위가 사용량 한도(429)를 초과하면 2순위로 폴백해 성공한다', () async {
    var calls1 = 0, calls2 = 0, calls3 = 0;

    final service = GeminiReceiptService.withModels([
      modelReturning(quotaExceededResponse(), onCalled: () => calls1++),
      modelReturning(successResponse(), onCalled: () => calls2++),
      modelReturning(successResponse(), onCalled: () => calls3++),
    ]);

    final analysis = await service.analyzeReceipt(imageBytes);

    expect(analysis.items, hasLength(2));
    expect(calls1, 1);
    expect(calls2, 1);
    expect(calls3, 0);
  });

  test('1순위 모델을 사용할 수 없으면(404) 2순위로 폴백해 성공한다', () async {
    var calls1 = 0, calls2 = 0, calls3 = 0;

    final service = GeminiReceiptService.withModels([
      modelReturning(modelNotFoundResponse(), onCalled: () => calls1++),
      modelReturning(successResponse(), onCalled: () => calls2++),
      modelReturning(successResponse(), onCalled: () => calls3++),
    ]);

    final analysis = await service.analyzeReceipt(imageBytes);

    expect(analysis.items, hasLength(2));
    expect(calls1, 1);
    expect(calls2, 1);
    expect(calls3, 0);
  });

  test('1·2순위가 일시적인 서버 오류(503)면 3순위로 폴백해 성공한다', () async {
    var calls1 = 0, calls2 = 0, calls3 = 0;

    final service = GeminiReceiptService.withModels([
      modelReturning(serverUnavailableResponse(), onCalled: () => calls1++),
      modelReturning(serverUnavailableResponse(), onCalled: () => calls2++),
      modelReturning(successResponse(), onCalled: () => calls3++),
    ]);

    final analysis = await service.analyzeReceipt(imageBytes);

    expect(analysis.items, hasLength(2));
    expect(calls1, 1);
    expect(calls2, 1);
    expect(calls3, 1);
  });

  test('모든 모델이 한도를 초과하면 3개를 모두 시도한 뒤, 직접 입력을 안내하며 실패한다', () async {
    var calls1 = 0, calls2 = 0, calls3 = 0;

    final service = GeminiReceiptService.withModels([
      modelReturning(quotaExceededResponse(), onCalled: () => calls1++),
      modelReturning(quotaExceededResponse(), onCalled: () => calls2++),
      modelReturning(quotaExceededResponse(), onCalled: () => calls3++),
    ]);

    await expectLater(
      service.analyzeReceipt(imageBytes),
      throwsA(
        isA<ReceiptAnalysisException>().having(
          (e) => e.message,
          'message',
          contains('직접 입력'),
        ),
      ),
    );

    expect(calls1, 1);
    expect(calls2, 1);
    expect(calls3, 1);
  });

  test('API 키가 잘못되면 즉시 실패하고, 2·3순위 모델은 호출하지 않는다', () async {
    var calls1 = 0, calls2 = 0, calls3 = 0;

    final service = GeminiReceiptService.withModels([
      modelReturning(invalidApiKeyResponse(), onCalled: () => calls1++),
      modelReturning(successResponse(), onCalled: () => calls2++),
      modelReturning(successResponse(), onCalled: () => calls3++),
    ]);

    await expectLater(
      service.analyzeReceipt(imageBytes),
      throwsA(
        isA<ReceiptAnalysisException>().having(
          (e) => e.message,
          'message',
          'API 키 인증에 실패했습니다.',
        ),
      ),
    );

    expect(calls1, 1);
    expect(calls2, 0);
    expect(calls3, 0);
  });

  test('모델을 하나만 주입하는 기존 방식(withModel)은 폴백 없이 그대로 동작한다', () async {
    var calls = 0;
    final mockClient = MockClient((request) async {
      calls++;
      return successResponse();
    });

    final service = GeminiReceiptService.withModel(
      GenerativeModel(
        model: 'test-model',
        apiKey: 'test-key',
        httpClient: mockClient,
      ),
    );

    final analysis = await service.analyzeReceipt(imageBytes);

    expect(analysis.items, hasLength(2));
    expect(calls, 1);
  });
}
