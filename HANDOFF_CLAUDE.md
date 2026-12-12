# Fair-Split 작업 인수인계 (Claude → Claude Code)

작성일: 2026-12-08 새벽. 갱신: 2026-12-08 오후(7·8·9·10장 갱신, 11장 추가), 2026-12-10(0·8·10장 갱신, 12장 추가). 이 문서만 읽고 바로 이어서 작업할 수 있도록 지금까지의 맥락, 결정 사항, 코드 구조, 남은 일을 모두 적었다. 사용자와는 항상 한국어로 대화한다.

---

## 0. 지금 바로 할 일 (최우선)

1. (완료) 마이페이지 저장 오류 수정 + 미커밋 파일 정리 → 커밋 350daa1, 사용자가 push 완료 (7·8장)
2. (완료) Firestore 보안 규칙 에뮬레이터 테스트: 30개 중 29개 의도대로, 실패 1개는 11-3 약점 (11-2장)
3. (12/8 수정, 커밋 전) 아이디 찾기 규칙 약점: 사용자가 2안(질문+답 모두) 선택. 규칙·saveRecovery·findMaskedEmail 수정, 에뮬레이터 50/50 통과. 콘솔 재게시 필요 (11-3장)
4. 폰 2대 3차 테스트 체크리스트(9장) 진행 지원. APK 대신 `flutter run`으로 바로 설치 가능 (11-4장)
5. (12/10) 12장의 실기기 남은 테스트 진행 지원. 보안 규칙(모임 문서 수정 범위)은 발표 후로 보류(10장)

발표는 12/15, 발표 자료 제출은 12/14. 큰 리팩터링 금지. 버그 수정과 안정성 우선.

---

## 1. 프로젝트 개요

- 과목: 인천대 정보통신공학과 '모바일프로그래밍' 한 학기 팀 프로젝트
- 앱: Fair-Split. 술자리(회식·모임) N빵 정산 앱. 참석 시간, 음주 여부, 개인 주문을 반영해 공정하게 나눈다.
- 플랫폼: Flutter (Android 대상), Firebase Auth + Cloud Firestore, Google Gemini API(영수증 인식)
- GitHub: https://github.com/ekhwn0430/Fair-Split (기본 브랜치 main)
- 코드 위치(유일한 작업 폴더): `C:\Users\ekhwn\AndroidStudioProjects\Fair-Split`
  - `C:\Users\ekhwn\StudioCodeProjects\Fair-Split`는 더 이상 쓰지 않는다. 건드리지 말 것.
- 팀: 기환(사용자, 팀장) / 상혁(원래 서버·Firebase 담당) / 지인(원래 입력·영수증 UI 담당). 12/5부터 사용자가 전체 코드를 혼자 담당한다고 함.
- Firebase 프로젝트: `fair-split-69e97` (사용자 계정으로 콘솔 접근 가능 확인됨). `fair-split-8c377`이라는 동명 프로젝트가 따로 있는데 앱과 무관하니 건드리지 말 것.
- 최종 발표: 이번 주(12/8 주간), 약 10분, 발표 자료에 인터랙티브 요소 필요(별도 작업). 교수님과 학생들이 단점을 강하게 지적하는 분위기라 "단점 0"이 목표.

---

## 2. 사용자 작업 규칙 / 선호 (반드시 지킬 것)

- 답변은 항상 한국어. 짧고 직접적으로. 영어로 답하면 사용자가 불쾌해함(여러 번 지적받음).
- GitHub push는 사용자가 직접 한다. Claude는 파일 수정 + 커밋 메시지 제안까지만. (사용자가 원하면 로컬 커밋은 해도 되는지 먼저 물어볼 것)
- 의도가 불명확하거나 사용자가 틀린 방향이면 바로 정정하거나 확인 질문.
- 사용자 기분보다 프로젝트/코드 완성도 우선. 개선점이 보이면 주저 없이 말할 것.
- 문서는 요청할 때만 만든다. 보고서는 Word만. 문서에는 굵게/이모지 등 AI 티 나는 서식 금지.
- 피드백을 여러 메시지로 나눠 보낼 때는 "피드백 끝"(또는 동등한 신호) 전까지 코드 수정하지 말고 받아서 정리만 한다.
- 수정은 묶음 단위로 진행하고, 묶음마다 analyze/test 결과 확인 후 다음으로 넘어간다. 중간중간 보고.
- Gemini API 키는 절대 출력/저장/커밋하지 않는다. 사용자가 로그를 붙여넣을 때 키가 섞이지 않게 주의 안내.

---

## 3. 환경 / 빌드

- Flutter: `DropdownButtonFormField(initialValue:)`, `RadioGroup` 등을 쓰므로 3.35 이상 가정. Dart SDK constraint `^3.13.3`.
- 주요 의존성: firebase_core ^5.1.0, firebase_auth ^7.0.1, cloud_firestore ^7.1.0, google_generative_ai ^0.4.7, image_picker, path_provider, confetti, share_plus ^13.3.1, crypto ^3.0.6
- Gemini 키 전달: `lib/config.dart`의 `String.fromEnvironment('GEMINI_API_KEY')`
  - 프로젝트 루트 `.env` 파일에 `GEMINI_API_KEY=키값` (띄어쓰기·따옴표 없이). `.env`는 .gitignore 첫 줄에 있음.
  - 사용자 `.env`의 변수명이 원래 `gemini api`였는데 `GEMINI_API_KEY`로 바꾸라고 안내함. 바꿨는지 확인 필요.
- 빌드:
  ```
  flutter pub get
  flutter analyze
  flutter test
  flutter build apk --release --dart-define-from-file=.env
  ```
  결과: `build\app\outputs\flutter-apk\app-release.apk`
- 과거 이슈: NDK 28.2.13676358 설치 문제 → Android Studio SDK Manager로 설치해서 해결.
- 이 레포는 Windows에서 CRLF(autocrlf)로 체크아웃되어 있다. LF로 써도 git status는 깨끗하게 나온다.
- 린트 주의: `firebase_auth`가 `FirebaseException`을 re-export하므로 `firebase_core` import가 따로 있으면 unnecessary_import 경고. (error_messages.dart에서 사용자가 직접 지운 적 있음)

---

## 4. 코드 구조 (lib/)

models/
- `settlement_models.dart`: SettlementItem(id, name, price=라인 합계, quantity, category, assignments), ItemCategory(food/soju·beer 일반주류/premium 고가주류/personalOrder 개인주문/discount 등), Participant, BankAccount, ReceiptWorkingSet(items, totalAmount, paidAt), MeetingContext(meetingId, startedAt, payerId, payerAccount, memberAccounts 등)

services/
- `fair_settlement_calculator.dart`: 정산 핵심 로직.
  - 음식: 먹은 사람끼리, 참석 시간 가중치로 분배
  - 소주·맥주: 마신 사람끼리, 참석 시간 가중치로 분배
  - 고가 주류·개인 주문: 배정된 사람이 수량만큼 부담
  - 할인: 비율대로 분배
  - 100원 단위 절사, 나머지는 시드 고정 룰렛으로 한 명에게
  - 잘못된 입력(주류 항목이 있는데 마신 사람 0명 등)은 막음
  - 참석 구간은 [startedAt, endedAt]로 clamp해서 계산
  - 12/7 추가: `resolveTimeOfDayAfter`, `SessionPosition`, `sessionPositionOf`(자정 넘김 포함 구간 안/시작 전/종료 후 판정), `minutesFromSessionStart`
- `settlement_calculator.dart`: 구형/보조 계산기
- `gemini_receipt_service.dart`: Gemini 영수증 분석(3개 모델 폴백)
- `alcohol_category_classifier.dart`: 주류 분류 보조
- `receipt_storage_service.dart`: 영수증 보관함(로컬 저장, save → id 반환, delete)
- `meeting_settlement_service.dart`: settlementFlowRouteName, parseStoredAccount("은행|예금주|계좌번호" 파싱), saveMeetingSettlement, completeMeetingSettlement, cancelMeetingSettlement, FirestorePaymentStatusStore, paymentStatusUpdate, paymentDifference
- `payment_status_store.dart`: 송금 상태 저장소 인터페이스(메모리 구현 포함)
- `settlement_draft_store.dart`: 정산 중 입력값 임시 저장. ReceiptDraft(STEP1), ParticipantInputDraft(STEP2: workingSet, participants, payerId, startTime, endTime). FirestoreSettlementDraftStore(모임 정산, meetings/{id}.draft.*, 800ms 디바운스), LocalSettlementDraftStore(바로 정산, settlement_draft.json)
- `error_messages.dart`: friendlyErrorMessage — FirebaseAuth/Firestore 오류 코드를 한국어로
- `auth_service.dart`: signUp(Auth 생성 후 users/{uid} set), signIn, signOut, getUserProfile
- `account_validation.dart` (12/7): majorBanks/otherBanks 목록, accountNumberError(숫자·하이픈만, 10~16자리), accountHolderError, normalizeAccountNumber, encodeStoredAccount
- `account_recovery_service.dart` (12/7): 아이디 찾기·비밀번호 재설정 (8장 참고)

screens/
- login / signup / home / my_page / find_id(12/7)
- create_meeting / join_meeting(코드 참여) / guest_join(게스트 참여, 로그인 없음, id=guest_타임스탬프)
- meeting_room: 모임방. 상태 배너, 참여자 체크(음식/일반주류/음료/개인주문), 총무 버튼(술자리 시작/정산하기/정산 취소/모임 취소)
- meeting_history: 모임 이력(+ 선택 삭제)
- receipt_upload(정산 시작 화면, 이어서 하기 카드) → receipt_edit(STEP1 스캔 결과 수정) / receipt_manual_entry(STEP1 직접 입력) → participant_input(STEP2 참여자·시간·결제자·개인주문 배정) → settlement_result(STEP3 결과, 정산 완료 버튼) → payment(송금 현황)
- receipt_list / receipt_detail: 영수증 보관함

widgets/
- payer_account_section(결제자 계좌 입력, 은행 드롭다운), session_time_picker(12/7, 시간 선택 창 + 시작/종료 시각 바로 입력 버튼), email_verification_gate(12/7), transfer_dialog, settlement_step_indicator, bouncy_button

test/ (17개, 전부 통과 상태였음): 계산기, 분류기, Gemini 폴백, 화면 위젯 테스트, 저장소, 12/7 추가분(session_time_test, payment_difference_test, account_validation_test, account_recovery_test)

---

## 5. Firestore 데이터 구조

- `users/{uid}`: name, email, accountNumber("은행|예금주|숫자계좌"), createdAt, hiddenMeetingIds[](이력 숨김), recoveryQuestion, recoveryNameHash, recoveryAnswerHash
- `meetings/{id}`:
  - name, code(6자리 대문자+숫자), hostId, hostName, createdAt, status(waiting/started/settling/settled), startedAt, settlingAt, settledAt, memberIds[]
  - members.{id}: name, joinedAt, arrivedAt, leftAt, eatFood, drinkAlcohol, drinkSoftDrink, softDrinkCount, personalOrders, personalTotal, isGuest, isPaid, paidAt, paidAmount(12/5 추가), account(12/7 추가, 회원가입 계좌)
  - settlement{ amounts{memberId: 금액}, ... }
  - draft.receipt / draft.participantInput (정산 중 임시 저장, 정산 완료 시 삭제)
- `idRecoveryQuestions/{sha256(이름)}`: { questions: { uid: 질문 } }
- `idRecovery/{sha256(이름·uid·답)}`: { maskedEmail }

---

## 6. 지금까지의 작업 이력

### 6-1. 1차 실기기 피드백 (12/1, 커밋 a1d9512)
1. 오류 알림 한글화 (error_messages.dart)
2. 코드 공유 버튼 '공유' + OS 공유 시트(share_plus)
3/4. 참여자는 도착 후에도 체크 변경 가능, 총무가 정산 시작하면 잠금
5. 정산 중 참여자 입력 화면 진입 차단
6. 총무 정산 결과 화면 하단 '정산 완료' 버튼 → 참여자 화면도 완료 표시, 정산 취소(진행 중으로 롤백) 기능
7. 정산 중 입력값 유지(앱 재시작 포함), 정산 완료 시 삭제, '이어서 하기' 카드

### 6-2. 2차 실기기 피드백 15개 (12/5~12/7)

묶음 A (커밋 0531b90)
- Gemini 안내 문구 두 줄 + 가운데 정렬(geminiNoticeText 상수)
- 공유 메시지는 참여 코드만 (제목·설명 제거, 카톡에서 복사 편하게)
- 모임 생성 시 총무 일반주류 기본값 true (총무는 모임방에 체크 칸이 없음)
- 시간 선택 창 문구 '시간 선택/취소/확인' (AM/PM은 사용자 요청으로 영어 유지 → 앱 locale은 바꾸지 않음)
- 정산 취소·재정산 시 송금 완료 표시 유지(사용자 결정: 이미 보낸 사람 혼란 방지, 3차 테스트 후 재검토). 대신 송금 시 paidAmount 저장, 금액 변경 시 송금 현황에 차액 안내("○원 더 보내야 해요/돌려받아야 해요"), '차액 송금 정보'/'차액 정리 완료' 버튼. 'N명 송금 완료' 집계는 차액 0인 사람만.

묶음 B~E (커밋 384360a)
- B 시간 처리
  - 결제 시각 없는 영수증이면 '술자리 시간' 카드에 종료 시각 입력 버튼(_endTime, draft에도 저장)
  - 퇴장이 종료 이후면 '퇴장 (끝까지)'로 맞추고 안내, 시작 전 도착은 '도착 (시작부터)'로. 퇴장≤도착 등 모순은 입력 차단 + 기존 값이면 빨간 안내로 정산 차단(_timeProblems)
  - 시간 선택 창 아래 '술자리 시작 시각 (…)' / '술자리 종료 시각 (…)' 버튼 → null(시작부터/끝까지). Flutter TimePickerDialog는 취소·확인 옆에 버튼 추가가 불가능해서 창 바로 아래에 둠(사용자에게 설명함)
  - 이어서 하기 후 STEP2에서 뒤로 가면 STEP1이 작성하던 값으로 열림. receipt_upload_screen의 `_runSettlementSteps` 루프 + `_RecordingDraftStore`로 STEP2 값 유지, `carryOverAssignments`로 개인주문 배정 이어 붙임, 보관함은 재확정 시 이전 저장본 삭제 후 재저장. 수정 이전에 시작된 draft는 STEP1 값이 없어 예전처럼 시작 화면으로 돌아감(알려진 한계)
- C 계좌
  - 모임 생성/참여 시 members.{id}.account 저장, 모임방 진입 시 _syncMyAccount로 최신화 → STEP2에서 결제자 바꾸면 그 사람 계좌 자동 채움(memberAccounts)
  - 계좌 입력 검증: 숫자만, 10~16자리(은행별 자릿수는 같은 은행도 여러 형식이라 정상 계좌를 막을 위험 때문에 범위 검사로 결정, 사용자에게 설명함). 회원가입 예금주는 이름 따라 자동 채움. '계좌 인증'이 아니라 '계좌 입력 검증'이라고 표현(실제 예금주 확인은 오픈뱅킹 이용기관만 가능 → 송금 시 은행 앱이 받는 사람 이름 보여줌, 향후 과제)
  - 이미 참여한 모임에 코드 재입력 시 기존 기록 덮어쓰던 버그 수정
- D 모임
  - 총무 '모임 취소'(대기/진행 중만, 문서 삭제). 참여자 화면은 '총무가 모임을 취소했어요' + 나가기. payment_screen도 문서 없을 때 방어
  - 모임 이력: 휴지통 → 정산 완료 모임에만 체크박스(진행 중은 자물쇠) → 하단 취소/빨간 삭제(N). 내 계정 users.hiddenMeetingIds에만 추가(다른 사람 이력엔 남음). 이력 카드에 상태 표시
- E 계정
  - 비밀번호 재설정 메일(한국어, 미가입 이메일도 같은 안내)
  - 아이디 찾기: 사용자가 직접 만든 질문 + 답(사용자 결정. 전화번호/정해진 질문 목록은 안 씀). 이름 입력 → 그 이름 계정들의 질문 선택 → 답 맞으면 가린 이메일(ek*******@gmail.com). 답은 sha256 해시로만 저장, 띄어쓰기·대소문자 무시. 마이페이지에서 설정/변경(이름이나 질문 바꾸면 답 재입력 필요)
  - 이메일 인증: 가입 시 인증 메일, 인증 전 모임 생성·참여 차단(로그인·바로 정산·게스트 참여는 허용). 마이페이지에 인증 상태/인증하기 버튼

### 6-3. 12/7 오후: Firestore 규칙 만료 사건
- 증상: 이메일 인증 후에도 모임 생성 시 "권한이 없어 처리하지 못했습니다"
- 원인: 콘솔 규칙이 테스트 모드 `allow read, write: if request.time < timestamp.date(2026, 12, 5);` → 12/5 이후 모든 요청 거부
- 조치: 레포 루트에 `firestore.rules` 작성, 사용자가 콘솔(fair-split-69e97 > Firestore > 규칙)에 붙여넣고 게시 완료
- 규칙 요약
  - users/{uid}: 본인만 read/write
  - meetings: get 누구나(게스트 때문), list는 `request.query.limit <= 1` 또는 `auth.uid in resource.data.memberIds`, create는 email_verified 회원 + hostId==본인, update 누구나(게스트 때문, 향후 익명 로그인으로 개선 과제), delete는 총무 + status waiting/started
  - idRecoveryQuestions / idRecovery: get 누구나, list 금지, write 로그인 사용자
- 같이 고친 코드(아직 커밋 안 됨, 8장)
  - join/guest_join 코드 조회에 `.limit(1)` (규칙 list 조건과 맞춤)
  - email_verification_gate: 인증 확인 시 `getIdToken(true)`로 토큰 갱신(안 하면 최대 1시간 동안 서버가 미인증으로 봄 → create 거부)

---

## 7. 마이페이지 저장 버그 (12/8 해결, 커밋 350daa1)

증상: 마이페이지에서 저장 누르면 "저장하지 못했습니다. 모임 정보를 찾을 수 없습니다."
화면 단서: 아바타가 '?', 이메일 줄이 비어 있음 → `getUserProfile()`이 null → `users/{uid}` 문서가 없음.

원인 추정: 이 계정은 규칙이 만료된 기간(12/5~12/7)에 가입해서, `createUserWithEmailAndPassword`(Auth)는 성공했지만 바로 다음 `users/{uid}.set()`이 permission-denied로 실패 → Auth 계정만 있고 프로필 문서가 없는 반쪽 계정. 마이페이지 `_saveProfile`은 `update()`를 써서 문서가 없으면 not-found.

수정 방향
1. `my_page_screen._saveProfile`: `update()` → `set({...name, email, accountNumber}, SetOptions(merge: true))`. 프로필이 없어도 저장되면서 복구됨.
2. 프로필 null 방어
   - `create_meeting_screen`, `join_meeting_screen`의 `profile!` → null이면 "마이페이지에서 이름과 계좌를 먼저 저장해 주세요" 안내(가능하면 마이페이지로 이동)
   - `home_screen`의 `_profile!` 사용부(이름 첫 글자, 인사말, 이메일, 계좌) null 안전하게
3. `auth_service.signUp`: users 문서 저장 실패 시 방금 만든 Auth 계정을 `delete()`하고 예외를 다시 던져 반쪽 계정 방지
4. `error_messages.dart` 'not-found' 문구를 '요청한 정보를 찾을 수 없습니다.'처럼 일반화(지금은 '모임 정보를…'이라 마이페이지에서 오해 유발)
5. (선택) 로그인 직후 프로필 문서가 없으면 마이페이지로 유도

주의: 규칙상 users/{uid}는 본인 쓰기 허용이라 set merge는 통과한다.

실제 반영 내용 (1~5 모두 반영)
- `lib/widgets/profile_required.dart` 신규: `isProfileMissing`(문서 없음 또는 이름 빈 값), `promptProfileSetup`(안내 SnackBar + 마이페이지 이동), 안내 문구 상수
- 마이페이지: `set(merge)`로 저장하고 email도 저장, 문서가 없던 계정이면 createdAt도 넣음. 이름 빈 값이면 저장 차단. 프로필이 없으면 처음부터 수정 모드로 열림. 아바타 '?'·이메일은 Auth 값으로 대체
- 모임 생성·참여: 프로필이 없으면 안내 후 마이페이지로 이동 (`profile!` 제거)
- 홈: 프로필이 없으면 프로필 카드 자리에 주황색 안내 카드. 처음 한 번만 마이페이지로 자동 이동하고, 홈이 맨 위 화면일 때만 이동함(회원가입 중에는 main.dart가 회원가입 화면 아래에 홈을 먼저 그려서, users 저장 전에 프로필을 읽고 마이페이지가 튀어나오는 경합이 있었음). 프로필 조회가 네트워크 오류로 실패하면 "프로필 없음"으로 판단하지 않음
- signUp: users 저장 실패 시 `user.delete()` 후 rethrow. 삭제도 실패하면 signOut
- 회원가입 완료 시 `pushReplacement` → `pushAndRemoveUntil(HomeScreen, (_) => false)`. 원래 홈이 스택에 두 개 쌓여 뒤로가기 시 홈이 한 번 더 나오던 기존 버그 수정
- not-found 문구: '요청한 정보를 찾을 수 없습니다.' (payment_screen의 '모임 정보를 찾을 수 없어요.'는 화면 자체 문구라 유지)
- meeting_room_screen의 프로필 사용부는 원래 null 안전해서 손대지 않음

반쪽 계정 복구 방법: 그 계정으로 로그인 → 마이페이지 자동으로 열림 → 이름·계좌 저장. 아이디 찾기 질문은 없으니 같은 화면에서 함께 설정.

---

## 8. 커밋 상태

- 커밋 350daa1 (origin/main 384360a 다음), 사용자가 push 완료. 로컬과 origin/main 일치.
- 포함: firestore.rules, profile_required.dart(신규), email_verification_gate, guest_join, join_meeting, create_meeting, home, my_page, signup, auth_service, error_messages
- pubspec.lock은 origin과 차이 없었음.
- 12/8 아이디 찾기 규칙 수정은 커밋 de76ed2로 main에 push됨(클라우드 세션, 사용자 요청).
- 이 문서(HANDOFF_CLAUDE.md)는 팀원 이름 등 내부 맥락이 있어, 사용자가 레포를 Private으로 바꾼 뒤(12/8) 사용자 요청으로 main에 커밋했다. 레포를 다시 Public으로 바꾸면 이 문서를 먼저 빼야 한다.
- 로컬 커밋은 사용자가 "커밋해줘"라고 할 때만 한다.
- 12/9~12/10 커밋(모두 main에 push): cd00704(3~7번 수정), ccacfbc(화면 표시 정리), 47ee502(PRESENTATION_NOTES.md), 941d44c(음료 개수 경고). 이 문서 갱신은 그다음.
- push도 사용자가 요청할 때만 한다. 별도 브랜치 만들지 말고 main에 바로 push(사용자 지시).

---

## 9. 3차 테스트 체크리스트 (폰 2대: A 총무, B 참여자, 게스트 1)

규칙 관련
- 인증된 계정으로 모임 생성 / 미인증 계정은 인증 안내 창
- 회원 코드 참여, 게스트 코드 참여
- 모임 이력 표시, 이력 선택 삭제
- 정산 시작 → 정산 완료, 송금 완료 표시
- 총무가 정산 전 모임 취소 → B 화면 취소 안내
- 로그아웃 상태에서 아이디 찾기, 비밀번호 재설정 메일
2차 피드백 확인
- 시간 선택 창 버튼/문구, 종료 시각 입력, 범위 밖 시각 자동 조정 안내
- STEP2 → 뒤로 → STEP1 값 유지 → 다시 STEP2 값 유지
- 결제자 바꾸면 계좌 자동 채움, 계좌번호 자릿수 검증
- 정산 취소 후 재정산 시 송금 차액 표시(사용자가 이걸 보고 송금 표시 유지 정책 재결정 예정)
- 공유 메시지가 코드만 오는지, Gemini 안내 줄바꿈/정렬
- 총무 일반주류 기본 true(새 모임에서)
12/8 수정분 확인
- 반쪽 계정 로그인 → 마이페이지 자동 이동 → 저장 → 홈에 프로필 카드 표시
- 정상 신규 가입 시 마이페이지가 튀어나오지 않는지, 가입 직후 뒤로가기 시 홈이 다시 나오지 않고 앱이 닫히는지
- 프로필 저장 전 모임 생성·참여 누르면 안내 후 마이페이지로 이동

"권한이 없어" 오류가 나면 어떤 동작인지 받아서 firestore.rules 해당 부분 수정 → 사용자가 콘솔에 다시 게시.

---

## 10. 알려진 한계 / 발표 대비 답변

- 게스트가 로그인 없이 참여 → meetings 문서 update를 열어둠. 향후 Firebase 익명 로그인 도입으로 개선.
  - 12/10 사용자 결정: 발표는 앱 기능만 다루므로 보안 규칙은 지금 고치지 않는다. 수업 우수작으로 뽑혀 특허·사업으로 발전하면 그때 수정. 먼저 꺼내서 고치자고 하지 말 것.
  - 실제 범위(12/10 확인): 로그인 없이도 문서 id만 알면 모임 문서의 모든 칸을 읽고 바꿀 수 있음(정산 금액, isPaid, status, members/memberIds, hostId). hostId를 자기로 바꾸면 로그인 사용자는 삭제까지 가능. list가 limit 1이면 조건 없이 허용이라 1건씩 넘기며 모든 모임 id를 알아낼 수 있음. members.{id}.account와 settlement에 계좌가 있음.
  - 나중에 고칠 때: 게스트 익명 로그인 → update는 memberIds 안의 사람만, 참여 시에는 본인 자리만 추가. list 열거 문제는 참여 코드를 문서 id로 쓰는 등 구조 변경 필요. users, 모임 생성, 아이디 찾기 규칙은 이미 본인 한정.
- 계좌 실명 확인 불가(오픈뱅킹 이용기관만 가능). 앱은 형식 검증, 실제 확인은 송금 시 은행 앱.
- 보안 질문은 업계에서 약한 인증으로 봄. 대신 가린 이메일만 보여주고 비밀번호는 메일로만 재설정 → 질문이 뚫려도 계정 탈취 불가. 향후 소셜 로그인(Google)으로 계정 찾기 문제 자체 제거.
- 은행별 정확한 자릿수 검사 대신 10~16자리 범위(정상 계좌 차단 방지).
- 시간 바로 입력 버튼이 취소 옆이 아니라 창 아래(Flutter 기본 위젯 제약).
- 12/7 이전에 시작된 '이어서 하기' 정산은 STEP1 값이 없어 STEP2에서 뒤로 가면 시작 화면으로.
- 아이디 찾기 질문은 기존 계정에 없음 → 마이페이지에서 설정해야 함.
- 기존 계정은 이메일 미인증 상태 → 시연 계정은 실제 메일 받는 주소여야 함.
- 모임 문서는 문서 id를 알면 누구나 읽을 수 있고(게스트 때문에 get 허용) 안에 참여자 계좌번호가 있다. id가 무작위라 실제 위험은 낮음. 게스트 update 개방과 같은 이유이며 같은 개선(익명 로그인)으로 해결.

---

## 11. 남은 일 상세 (12/8 오후 기준)

### 11-1. Firestore 호출 정적 점검 결과 (완료)
앱 코드의 모든 Firestore 호출을 firestore.rules와 대조함. 정상 흐름에서 "권한이 없어"가 날 곳은 없음. 코드만 읽은 점검이고 실제 요청으로는 아직 검증하지 않음(11-2에서 검증).
- 코드로 모임 찾기(회원·게스트): where code + limit(1) → list 1건 허용으로 통과
- 모임 이력: where memberIds arrayContains 내 uid → 내가 참여한 모임 조회로 통과
- 모임 생성: hostId=본인, email_verified 계정 → 통과
- 참여·체크 변경·정산·송금 표시·draft 저장: meetings update(누구나) → 통과
- 모임 취소: 앱이 status 확인 후 delete → 총무 + waiting/started 조건 통과
- users/{uid}(프로필, hiddenMeetingIds, 마이페이지, 아이디 찾기 필드): 본인만 → 통과
- 아이디 찾기 조회: 문서 id(해시)로 get만 → 통과

### 11-2. 규칙 에뮬레이터 테스트 (12/8 완료, 클라우드 세션)
결과: 30개 중 29개 의도대로. 실패 1개는 '로그인 사용자가 남의 idRecoveryQuestions 문서 덮어쓰기'가 허용되는 11-3 약점(예상대로).
실행 환경: 클라우드 컨테이너, firebase-tools + @firebase/rules-unit-testing, 프로젝트 id demo-fair-split, 에뮬레이터 v1.22.0. 테스트 스크립트는 레포에 넣지 않음(클라우드 임시 폴더에만 있음).
아래는 원래 계획(노트북 기준) 기록.
목적: 실제 서버와 실제 계정을 건드리지 않고 규칙의 허용·거부를 역할별로 자동 검사.
- 준비 상태(노트북 기준): Firebase CLI 15.34.1, Node 설치됨. Java는 PATH에 없지만 Android Studio 내장 JBR 사용 가능(`C:\Program Files\Android\Android Studio\jbr`, JAVA_HOME으로 지정). 연구실 컴퓨터는 다시 확인할 것.
- Firestore 에뮬레이터 jar는 첫 실행 때 Google 저장소에서 내려받음(수십 MB). 사용자가 내려받기를 승인함.
- 방법: 프로젝트 밖 임시 폴더에 firebase.json(firestore rules 경로, 포트 지정, UI 끔) + firestore.rules 복사본을 두고, 프로젝트 id는 `demo-` 접두어(예: demo-fairsplit)로 해서 실제 프로젝트에 절대 연결되지 않게 함. `firebase emulators:exec --only firestore --project demo-fairsplit "node 테스트스크립트"`.
- 테스트 스크립트: npm 패키지 없이 Node fetch로 에뮬레이터 REST API 호출. 사용자 토큰은 서명 없는 JWT(sub, user_id, email, email_verified, aud=프로젝트 id, iss=https://securetoken.google.com/프로젝트 id), 초기 데이터 세팅은 `Authorization: Bearer owner`(규칙 우회).
- 검사할 경우
  - users: 본인 get/set merge 허용, 남의 문서 get 거부, 비로그인 거부
  - meetings create: 인증 계정 + hostId 본인 허용, 미인증 거부, hostId 남 거부, 비로그인 거부
  - meetings get: 비로그인 허용
  - meetings list: code + limit 1은 비로그인도 허용, limit 없거나 2 이상은 거부, memberIds arrayContains 본인 uid 허용, 남의 uid 거부, 조건 없는 전체 조회 거부
  - meetings update: 게스트(비로그인)·참여자 허용
  - meetings delete: 총무 + waiting/started 허용, settling/settled 거부, 참여자 거부
  - idRecoveryQuestions/idRecovery: id로 get 허용, list 거부, 비로그인 write 거부
  - 11-3 약점 재현: 남의 질문·답 문서 덮어쓰기/삭제가 지금은 허용됨을 확인 → 규칙 수정 후 거부되는지 확인
- 테스트 파일을 레포에 넣을지는 사용자에게 물어볼 것(기본은 넣지 않음).
- Claude는 실제 Firebase(fair-split-69e97)에 사용자 계정 비밀번호로 로그인하지 않는다. 사용자가 임시 계정 비밀번호를 줘도 마찬가지. 실제 서버 테스트는 사용자가 직접 하고 결과를 받는다.

### 11-3. 아이디 찾기 규칙 약점 (12/8 2안으로 수정, 커밋 전)
반영 내용
- firestore.rules: idRecoveryQuestions는 questions 안 본인 uid 항목만 생성·수정·삭제, 다른 필드 추가 금지, 문서 삭제 금지. idRecovery는 {maskedEmail, uid}만 허용, create는 uid==본인, update/delete는 기존 문서 uid==본인. uid 없는 예전 문서는 읽기만 가능.
- account_recovery_service.saveRecovery: 답 문서에 uid 저장. 예전 답 삭제는 배치 밖에서 따로 하고 실패해도 무시(예전 형식 문서 대비). 같은 답 재저장인데 기존 문서가 uid 없는 예전 문서면 답 문서는 건드리지 않음.
- findMaskedEmail: 문서 uid가 선택한 계정 uid와 다르면 무시(남이 심은 가짜 문서 방어). uid 없는 예전 문서는 그대로 사용.
- 에뮬레이터 테스트 50개 통과(앱 저장 배치 흐름 포함).
- 남은 것: 사용자가 콘솔에 규칙 재게시. 예전 형식 idRecovery 문서는 콘솔에서 지우고 마이페이지에서 다시 저장하면 새 형식이 됨(선택).
원래 기록:
- 현재 `idRecoveryQuestions`, `idRecovery`는 `allow write: if signedIn()` → 로그인한 사람이면 누구나 남의 질문을 지우거나 덮어쓰고, 남의 답 문서를 지우거나 가짜 maskedEmail을 심을 수 있음.
- 수정안
  - idRecoveryQuestions: 바뀌는 키가 본인 uid뿐일 때만 허용. 예: `request.resource.data.questions.diff(resource == null ? {} : resource.data.questions).affectedKeys().hasOnly([request.auth.uid])`, 문서 삭제는 금지
  - idRecovery: 문서에 uid 필드를 함께 저장(`{maskedEmail, uid}`), create는 `request.resource.data.uid == request.auth.uid`, update/delete는 `resource.data.uid == request.auth.uid`. 이미 저장된 예전 문서는 uid 필드가 없으므로 삭제 시 거부될 수 있음 → saveRecovery의 예전 답 삭제가 실패해도 저장이 되도록 처리 필요(batch 분리 등)
  - 앱 코드: account_recovery_service.saveRecovery만 수정
- 규칙을 바꾸면 사용자가 콘솔에 다시 게시해야 반영됨. 11-2 테스트로 먼저 검증할 것.

### 11-4. 빠른 실기기 테스트 방법 (사용자에게 안내함)
- APK를 만들어 옮기지 않고 USB 디버깅으로 바로 실행: `flutter run --dart-define-from-file=.env` (r: hot reload, R: hot restart, q: 종료). 최종 확인은 `flutter run --release --dart-define-from-file=.env`
- 폰 두 대: 기기마다 터미널을 따로 열어 `flutter run -d <기기ID> --dart-define-from-file=.env`. 폰이 하나면 에뮬레이터를 두 번째 기기로 사용
- 노트북 에뮬레이터: AVD `Pixel_10_Pro` (`flutter emulators --launch Pixel_10_Pro`, 기기 id emulator-5554). 첫 debug 빌드 약 2분 30초
- 노트북에서 에뮬레이터 창이 화면 밖(y=-942)에 떠서 안 보인 적 있음. 원인은 창 위치였고 성능 문제 아니었음. Win32 SetWindowPos로 화면 안으로 옮겨 해결. 다시 생기면 작업표시줄 아이콘 클릭 후 Win+←
- 사용자가 에뮬레이터 화면을 띄우지 말라고 할 때는 `emulator -avd Pixel_10_Pro -no-window`로 화면 없이 실행 가능
- adb는 PATH에 없음: `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`

---

## 12. 12/9~12/12 작업 (클라우드 세션)

### 12-1. 서버 E2E 테스트 (12/9)
- Flutter 웹 빌드 + Firebase Auth/Firestore 에뮬레이터 + Playwright로 총무·참여자·게스트 3개 창 자동 진행. 실제 서버와 노트북은 건드리지 않음.
- 빌드 때만 lib/main.dart에 에뮬레이터 연결 코드를 넣고 끝나면 되돌림. gstatic.com이 막혀 firebase JS는 로컬 npm 파일로 대체, `--no-web-resources-cdn`.
- 가입·인증·복구, 모임 생성·참여, 정산 입력·계산(손 검산 일치), 송금·정산 완료, 모임 취소·이력 삭제, 아이디 찾기 등 주요 흐름 정상.

### 12-2. 고친 것
- 정산 시작(settling/settled)된 모임에 새 회원·게스트 참여 차단(기존 멤버 재입장은 허용)
- 시작 직후(1분 안) 퇴장 기록 시 STEP2가 막히던 문제
- 정산 완료 후에도 본인·총무가 송금 완료 체크 가능, 완료 후 미송금으로 되돌리기는 막음
- 음료 분류(ItemCategory.beverage, Gemini 'beverage') 추가. 콜라·사이다·주스·커피 등. 이름 키워드로도 보정(isBeverageName). 음료는 마신 사람끼리 개수 비례(시간 무관). 커피·라떼·아이스티도 음료로 두기로 사용자 확정.
- 음료수 개수: 모임방·STEP2 모두 0에서 시작, 0이면 빨간 안내, 정산 차단(사용자 요청)
- 모임방 우상단 '참여 코드' 버튼(MeetingCodePanel), 모임 생성 confetti 제거(pubspec에는 패키지 남아 있음)
- 재정산: 정산 취소 시 draft.participantInput을 지우지 않음. 다시 열면 mergeRoomIntoDraft로 총무가 고친 칸(editedFields)만 유지, 나머지는 모임방 최신값. 결제자·계좌·종료 시각·개인 주문 배정·총무가 추가/삭제한 참여자 유지, 방에서 나간 사람 제외, 새로 온 사람 추가.
- 게스트: 참여 시·로그아웃 시 "로그아웃 시 모든 정보가 삭제됩니다" 팝업. 정산 전 로그아웃이면 명단에서 삭제, 정산 중/후면 기록 남기고 기기에서만 나감.
- 표시 정리: 게스트 배지 화면에서 이름 끝 "(게스트)" 제거, 송금 화면 총액은 총무 몫 뺀 합, 직접 입력은 건드린 칸에만 오류(구글폼 방식), 마이페이지 예금주가 이름 따라감, 결과 화면에 실제로 없는 시각 안내.
- flutter test 109개 통과.

### 12-3. 실기기 남은 테스트
- 위 12-2 항목 전부 실제 폰·실제 Firebase에서 확인 필요(서버에서는 위젯·단위 테스트만).
- 서버에서 못 보는 것: Gemini 영수증 인식(음료 분류 포함), 공유 시트, 시간 선택 창, 영수증 보관함 저장, 실제 규칙 동작.
- 시연 폰은 모두 최신 APK. 예전 버전은 '음료' 분류 영수증을 못 읽음(알 수 없는 메뉴 분류).

### 12-4. 나중에 할 것
- 회원 탈퇴(재인증, 삭제 범위, 진행 중 모임 총무면 차단 여부 결정 필요)
- 학교 메일(inu.ac.kr) 인증 메일 미수신(코드 문제 아님)
- 보안 규칙(10장, 발표 후 보류)
- 발표 자료용 기록: PRESENTATION_NOTES.md

### 12-5. 12/11~12/12 작업
- 게스트 로그인 유지: 앱을 꺼도 유지, 게스트가 로그아웃을 눌러야만 삭제(shared_preferences, GuestSessionStore, AppRoot). pull 후 flutter pub get 필요.
- STEP2 참여자 이름에서 "(게스트)" 제거.
- 룰렛 팝업: STEP2 '정산 결과 확인하기' → 남는 금액이 있고 후보가 2명 이상이면 룰렛을 돌린 뒤 결과 화면. 당첨자는 계산기가 미리 정하고 화면당 시드 고정이라 다시 들어가도 같은 사람.
- 영수증 시작 화면(모임방·홈에서 들어온 경우)에 뒤로 가기 버튼 추가.
- 1차·2차 분리 정산은 넣지 않기로 결정(사용자). 술자리를 따로 만들어 정산.
- 최종 서버 E2E(에뮬레이터, 12/12): 가입·인증, 모임 생성·회원·게스트 참여, 도착·체크·음료·개인 주문, 직접 입력 분류 자동 지정, STEP2 자동 채움·하이볼 자동 배정, 룰렛, 금액 손 검산 일치(15,300/15,300/22,400), 송금 체크 동기화, 정산 완료 후 취소 버튼 사라짐, 모임 이력, 게스트 로그아웃, 정산 취소 후 재정산(총무 수정 유지 + 참여자 변경 반영) 모두 정상.
- 실기기 남은 확인: 룰렛 팝업, 영수증 화면 뒤로 가기 버튼, 게스트 로그인 유지(앱 종료 후 재실행).
