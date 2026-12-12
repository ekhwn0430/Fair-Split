# Fair-Split

참석 시간, 먹고 마신 것, 개인 주문을 반영하는 술자리 정산 앱

인천대학교 정보통신공학과 모바일프로그래밍 팀 프로젝트 (2026-2학기)

## 프로젝트 소개

술자리 정산은 보통 1/n로 끝납니다. 그러면 늦게 온 사람, 술을 안 마신 사람, 혼자 비싼 메뉴를 시킨 사람도 같은 돈을 냅니다. 총무는 영수증을 보며 계산하고, 누가 돈을 보냈는지도 따로 챙겨야 합니다.

Fair-Split은 이 과정을 앱 하나로 처리합니다.

- 참여자는 자기 폰으로 도착·퇴장 시각과 먹고 마신 것을 기록합니다.
- 총무가 영수증을 찍으면 Gemini가 메뉴를 읽어 분류합니다.
- 앱이 사람별 금액과 그 근거를 계산합니다.
- 송금 완료 여부가 모든 참여자 폰에 실시간으로 보입니다.

## 팀원

| 이름 | 역할 |
|---|---|
| 엄기환 (팀장) | 정산 계산, 파트 통합, 테스트, 문서 |
| 고상혁 | 서버 (Firebase 인증, 모임) |
| 채지인 | 입력 (영수증 인식, 입력 화면) |

## 기술 스택

- Flutter (Dart 3.13 이상), Android 대상
- Firebase Authentication (이메일·비밀번호, 이메일 인증)
- Cloud Firestore (서울 리전 asia-northeast3), 실시간 동기화
- Google Gemini API (영수증 인식, 구조화된 JSON 응답)

## 실행 방법

### 준비

- Flutter SDK, Android Studio 또는 VS Code
- Gemini API 키(영수증 인식용). 없으면 영수증 직접 입력만 됩니다.

### 실행

```bash
git clone https://github.com/ekhwn0430/Fair-Split.git
cd Fair-Split
flutter pub get

# 키를 직접 넘기는 방법
flutter run --dart-define=GEMINI_API_KEY=발급받은키

# 또는 프로젝트 폴더에 .env 파일(GEMINI_API_KEY=발급받은키)을 만들고
flutter run --dart-define-from-file=.env
```

- .env는 .gitignore에 들어 있어 저장소에 올라가지 않습니다.
- 키가 들어간 명령어나 빌드 로그는 채팅, 이슈, 커밋에 붙여넣지 않습니다.
- 폰 두 대로 테스트할 때는 기기마다 터미널을 열고 `flutter run -d <기기ID> --dart-define-from-file=.env`로 실행합니다.

### APK 빌드

```bash
flutter build apk --release --dart-define-from-file=.env
```

- 결과물: `build/app/outputs/flutter-apk/app-release.apk`
- 휴대폰으로 옮겨 설치합니다. 출처를 알 수 없는 앱 설치 허용이 필요할 수 있습니다.
- NDK 오류가 나면 Android Studio SDK Manager에서 오류에 나온 NDK 버전을 설치한 뒤 다시 빌드합니다.
- 시연하는 폰은 모두 같은 최신 빌드를 설치합니다. 예전 버전은 새 '음료' 분류가 들어간 영수증을 읽지 못합니다.

### 테스트

```bash
flutter analyze
flutter test
```

### Firebase

- 프로젝트: fair-split-69e97. clone 후 별도 설정 없이 실행됩니다.
- 보안 규칙은 저장소의 `firestore.rules`가 원본입니다. 바꾸면 Firebase 콘솔 > Firestore Database > 규칙 탭에 붙여넣고 게시해야 반영됩니다.

## 사용 흐름

```
[가입]   이메일 회원가입(계좌, 아이디 찾기 질문) → 인증 메일 확인
[총무]   모임 생성 → 6자리 참여 코드 공유 → '술자리 시작'(시작 시각 기록)
[참여자] 코드로 참여(회원 또는 게스트) → '도착했어요'(도착 시각 기록)
         → 음식, 술, 음료수 개수, 개인 주문 체크(술자리 도중에도 수정 가능)
         → 먼저 가면 '먼저 가요'(퇴장 시각 기록)
[총무]   '영수증으로 정산하기'
         STEP1 영수증 촬영 → Gemini 인식 → 항목 확인·수정 (또는 직접 입력)
         STEP2 모임방 기록이 자동으로 채워진 참여자 정보 확인, 결제자·계좌 선택
         → 정산 결과
[모두]   송금 현황에서 송금 완료 체크 → 총무가 '정산 완료'
```

정산을 시작하면 참여자 입력이 잠깁니다. 총무가 정산을 취소하면 다시 열립니다.

## 정산 규칙

| 항목 | 부담하는 사람 | 나누는 방식 |
|---|---|---|
| 음식·안주 | 음식을 먹은 사람 | 참석 시간 비례 |
| 일반 주류 (소주, 병맥주, 막걸리, 청하) | 술을 마신 사람 | 참석 시간 비례 |
| 음료 (콜라, 사이다, 주스, 에이드, 생수, 커피 등) | 음료수를 마신 사람 | 마신 개수 비례 |
| 고가 주류 (생맥주, 하이볼, 와인, 양주 등) | 주문한 사람 | 배정 수량만큼 |
| 개인 주문 | 주문한 사람 | 배정 수량만큼 |

- 참석 시간: max(도착, 시작) ~ min(퇴장, 종료). 종료는 보통 영수증 결제 시각이고, 자정을 넘겨도 처리합니다. 시각 정보가 없으면 시간 가중치 없이 똑같이 나누고, 결과 화면에 어떤 시각이 없었는지 알려줍니다.
- 할인·추가금: 영수증 총액과 항목 합계가 다르면 그 차이를 각자 부담 비율대로 나눕니다.
- 단위 정리: 개인 부담액을 100원 단위로 내리고, 남은 금액은 룰렛으로 뽑힌 1명이 냅니다. 정산 결과로 넘어가기 전에 룰렛 팝업을 직접 돌려 당첨자를 확인합니다.
- 총액 보존: 모든 계산을 정수로 하므로 부담액의 합은 항상 결제 금액과 같습니다.
- 정산 차단: 아래 경우에는 정산 전에 이유를 보여주고 막습니다.
  - 술·음식·음료 항목이 있는데 해당 항목을 먹거나 마신 사람이 없음
  - 음료수를 마셨다고 했는데 개수를 적지 않음
  - 고가 주류·개인 주문의 주문자를 다 지정하지 않음
  - 도착·퇴장 시각이 술자리 시간 밖이거나 순서가 뒤바뀜

## 주요 기능

### 계정

- 이메일 회원가입: 은행·예금주·계좌번호(예금주는 이름으로 자동 채움, 계좌 10~16자리 검사), 아이디 찾기 질문과 답
- 이메일 인증을 마친 계정만 모임 생성·참여 가능
- 아이디 찾기(이름, 질문, 답 → 가린 이메일 표시), 비밀번호 재설정 메일
- 마이페이지: 이름, 계좌, 아이디 찾기 질문 수정
- 게스트 참여: 로그인 없이 이름만 입력. 참여할 때와 로그아웃할 때 "로그아웃 시 모든 정보가 삭제됩니다" 안내. 정산 시작 전에 나가면 명단에서도 지워짐

### 모임

- 모임 생성, 6자리 참여 코드 복사·공유. 모임방 오른쪽 위 '참여 코드' 버튼으로 언제든 다시 확인
- 코드로 참여(소문자 입력 가능). 정산이 시작된 모임에는 새로 참여할 수 없음(기존 멤버 재입장은 가능)
- 모임방: 술자리 시작, 도착·퇴장 기록, 체크 항목·개인 주문 입력. 참여자 현황이 실시간으로 반영됨
- 모임 이력: 내가 참여한 모임 목록, 선택 삭제(내 목록에서만 숨김)
- 모임 취소: 총무만, 정산 시작 전에만

### 영수증

- 촬영 또는 갤러리 선택 → Gemini가 메뉴, 수량, 금액, 결제 시각, 총액을 추출하고 분류
- 이미지 전송 전 외부 전송 동의 안내
- 메뉴명으로 분류 보정: 소주·병맥주는 일반 주류, 생맥주·하이볼은 고가 주류, 콜라·사이다는 음료
- 인식 결과 확인·수정 화면(항목 합계와 총액이 다르면 경고)
- 인식이 안 되면 직접 입력. 빈 칸 오류는 한 번 건드린 칸에만 표시
- 영수증 보관함: 기기 안에 사진과 확인된 항목을 저장, 저장된 영수증으로 다시 정산

### 정산

- 모임방 기록(참여자, 도착·퇴장, 체크 항목, 음료수 개수)이 STEP2에 자동으로 채워짐
- 모임방에 적은 개인 주문 메뉴명을 영수증 항목과 맞춰 자동 배정
- 결제자를 바꾸면 그 사람의 등록 계좌가 자동으로 채워짐
- 정산 중간 저장: 앱을 꺼도 '이어서 하기'로 복원. STEP2에서 STEP1로 돌아가도 값 유지
- 정산 결과: 사람별 금액, 참석 시간, 항목별 몫, 할인, 단위 정리와 룰렛 근거
- 정산 취소 후 재정산: 총무가 STEP2에서 직접 고친 칸은 그대로 두고, 나머지는 참여자들이 새로 고친 값으로 채움
- 영수증만으로 바로 정산(모임 없이)

### 송금

- 참여자는 모임방의 '내 정산 금액'에서 금액과 결제자 계좌를 확인하고 송금
- 송금 완료 체크가 모든 폰에 실시간 반영. 총무는 다른 사람 것도 체크 가능
- 재정산으로 금액이 바뀌면 이미 보낸 사람에게 차액을 표시(더 보낼 돈 / 돌려받을 돈)
- 총무가 '정산 완료'를 누르면 참여자 화면도 정산 완료로 바뀜. 완료 후에도 늦게 보낸 사람은 체크할 수 있고, 미송금으로 되돌리기는 막힘

## 테스트

- 자동 테스트 109개 (`flutter test`)
  - 정산 계산기: 예시 시나리오, 예외 입력 차단, 무작위 입력 500개에서 총액 보존·비음주자 술값 0원·100원 단위 등 성질 확인
  - 파이썬 참조 구현(`docs/calculator_reference.py`)으로 무작위 2만 건 교차 검증
  - 화면: 개인 주문 배정, 시간 입력 검사, 영수증 확인·직접 입력, 재정산 복원, 송금 차액 등
- 전체 흐름 테스트: 웹 빌드를 Firebase 에뮬레이터에 연결하고 총무, 참여자, 게스트 3개 창으로 가입부터 정산 완료까지 자동 진행
- 보안 규칙 테스트: Firestore 에뮬레이터에서 역할별 허용·거부 확인

## 폴더 구조

```
lib/
├── main.dart                          # 앱 시작, 로그인 상태에 따라 화면 분기
├── config.dart                        # GEMINI_API_KEY (--dart-define)
├── firebase_options.dart
├── models/
│   └── settlement_models.dart         # 항목, 참여자, 정산 결과 모델
├── services/
│   ├── auth_service.dart              # 회원가입, 로그인, 프로필
│   ├── account_recovery_service.dart  # 아이디 찾기, 비밀번호 재설정
│   ├── account_validation.dart        # 계좌, 예금주 검사
│   ├── gemini_receipt_service.dart    # 영수증 인식
│   ├── alcohol_category_classifier.dart  # 메뉴명으로 주류·음료 분류 보정
│   ├── receipt_storage_service.dart   # 영수증 보관함 (기기 안)
│   ├── settlement_calculator.dart     # 계산기 인터페이스
│   ├── fair_settlement_calculator.dart   # 정산 계산기
│   ├── settlement_draft_store.dart    # 정산 중간 저장
│   ├── meeting_settlement_service.dart   # 정산 결과 저장, 정산 완료·취소
│   ├── payment_status_store.dart      # 송금 완료 표시
│   └── error_messages.dart            # 오류 문구
├── screens/
│   ├── login_screen.dart / signup_screen.dart / find_id_screen.dart / my_page_screen.dart
│   ├── home_screen.dart / meeting_history_screen.dart
│   ├── create_meeting_screen.dart / join_meeting_screen.dart / guest_join_screen.dart
│   ├── meeting_room_screen.dart       # 모임방
│   ├── receipt_upload_screen.dart     # STEP1 시작: 촬영, 갤러리, 직접 입력, 이어서 하기
│   ├── receipt_edit_screen.dart       # 인식 결과 확인·수정
│   ├── receipt_manual_entry_screen.dart
│   ├── receipt_list_screen.dart / receipt_detail_screen.dart   # 보관함
│   ├── participant_input_screen.dart  # STEP2: 참여자, 시간, 개인 주문 배정
│   ├── settlement_result_screen.dart  # 정산 결과
│   └── payment_screen.dart            # 송금 현황
├── widgets/                           # 참여 코드, 시간 선택, 결제자 계좌, 이메일 인증 안내 등
└── theme/app_theme.dart
test/                                  # 계산기, 모델, 화면 테스트
docs/calculator_reference.py           # 정산 알고리즘 파이썬 참조 구현
firestore.rules                        # Firestore 보안 규칙
```

## Firestore 데이터 구조

```
users/{uid}
  name, email, createdAt
  accountNumber             # "은행|예금주|계좌번호"
  recoveryQuestion          # 아이디 찾기 질문
  hiddenMeetingIds          # 모임 이력에서 숨긴 모임

meetings/{meetingId}
  name, code(6자리), hostId, hostName, createdAt
  status                    # waiting / started / settling / settled
  startedAt, settledAt
  memberIds                 # 참여자 uid·게스트 id (내 모임 조회용)
  members.{id}
    name, isGuest, account, joinedAt, arrivedAt, leftAt
    eatFood, drinkAlcohol, drinkSoftDrink, softDrinkCount
    personalOrders[{name, price}], personalTotal
    isPaid, paidAt, paidAmount   # 송금 완료 표시, 그때의 금액(차액 계산용)
  settlement                # 정산 결과
    total, amounts{id: 금액}, names{id: 이름}
    payerId, payerName, bankName, accountHolder, accountNumber
    roundingUnit, remainder, remainderPayerId, createdAt
  draft                     # 정산 중간 저장 (정산 완료 시 삭제)
    receipt, participantInput

idRecoveryQuestions/{이름 해시}       # { questions: { uid: 질문 } }
idRecovery/{이름·uid·답 해시}         # { maskedEmail, uid }
```

## 알려진 한계

- 게스트가 로그인 없이 참여하기 때문에 모임 문서의 읽기·수정 권한을 넓게 열어 두었습니다. 게스트에 Firebase 익명 로그인을 도입하면 참여자만 수정하도록 좁힐 수 있습니다.
- 계좌 실명 확인은 오픈뱅킹 이용기관만 가능해서, 앱은 형식만 검사합니다.
- Gemini 인식은 영수증 상태에 따라 틀릴 수 있어서, STEP1에서 사람이 확인·수정하게 했습니다.
- 학교 메일(inu.ac.kr)로는 인증 메일이 안 오는 경우가 있습니다(메일 서버 쪽 문제).
- 웹에서는 영수증 보관함 저장이 되지 않습니다(앱은 정상).
- 1차·2차는 술자리를 따로 만들어 정산합니다. 한 술자리 안에서 영수증을 나눠 정산하는 기능은 복잡도에 비해 효과가 작아 넣지 않았습니다.

## 앞으로 할 것

- 회원 탈퇴
- 게스트 익명 로그인과 보안 규칙 강화
- 정산 결과 카카오톡 공유, 송금 앱 연결
