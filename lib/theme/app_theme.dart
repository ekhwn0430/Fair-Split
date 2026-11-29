import 'package:flutter/material.dart';

/// 팀 전체 디자인(초록색 테마)에서 쓰는 색상 값.
///
/// 다른 팀원이 구현한 로그인·회원가입·게스트 참여 화면과 디자인을
/// 맞추기 위한 근사값이며, 팀장이 나중에 쉽게 바꿀 수 있도록 색상 값을
/// 이 파일 한 곳에만 둔다. 토스 스타일의 금액 중심·민트 카드형 디자인을
/// 참고했다.
class AppColors {
  const AppColors._();

  /// 메인 컬러. 주요 버튼·강조 요소에 쓴다.
  static const primary = Color(0xFF1D9B72);

  /// 연한 강조 배경(선택된 칩, 안내 카드 등).
  static const primarySoft = Color(0xFFE8F5EF);

  /// 화면 전체 배경.
  static const screenBackground = Color(0xFFF5F7F8);

  /// 카드 배경(흰색).
  static const cardBackground = Color(0xFFFFFFFF);

  /// 입력창 배경.
  static const inputBackground = Color(0xFFF5F7F8);

  /// 기본 텍스트 색상.
  static const textPrimary = Color(0xFF191F28);

  /// 보조 텍스트(설명·캡션 등) 색상.
  static const textSecondary = Color(0xFF6B7684);

  /// 구분선·연한 테두리.
  static const divider = Color(0xFFE5E8EB);

  /// 오류 색상.
  static const error = Color(0xFFE5484D);

  /// 안내 메시지·보조 강조에 쓰는 보조 컬러(파란색 계열).
  static const accent = Color(0xFF387BF5);
}

/// 공통 레이아웃·타이포그래피 상수.
class AppDimens {
  const AppDimens._();

  /// 화면 좌우 여백.
  static const screenPadding = 20.0;

  /// 카드 모서리 반경.
  static const cardRadius = 18.0;

  /// 버튼·입력창 모서리 반경.
  static const controlRadius = 14.0;

  /// 주요 버튼·입력창 높이.
  static const controlHeight = 54.0;

  /// 화면 제목 글자 크기.
  static const screenTitleSize = 22.0;

  /// 주요 금액 글자 크기.
  static const amountSize = 30.0;
}

/// 여러 화면에서 반복해 쓰는 금액·제목 텍스트 스타일.
class AppTextStyles {
  const AppTextStyles._();

  /// 화면에서 가장 중요한 금액(정산 총액, 1인 부담액, 송금액 등)에 쓴다.
  static const amountLarge = TextStyle(
    fontSize: AppDimens.amountSize,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    height: 1.2,
  );

  /// 화면 제목(앱바 타이틀이 아닌, 본문 상단 제목)에 쓴다.
  static const screenTitle = TextStyle(
    fontSize: AppDimens.screenTitleSize,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
  );

  static const caption = TextStyle(fontSize: 13, color: AppColors.textSecondary);
}

/// 앱 전체에서 쓰는 [ThemeData]. `main.dart`는 이 값을 그대로 가져다 쓰기만
/// 하면 되고, 색상·모양을 바꿀 때는 이 파일([AppColors]/[AppTheme])만
/// 수정하면 된다.
class AppTheme {
  const AppTheme._();

  static final ThemeData themeData = _build();

  static ThemeData _build() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      secondary: AppColors.accent,
      error: AppColors.error,
      surface: AppColors.cardBackground,
    );

    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppDimens.controlRadius),
    );
    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppDimens.cardRadius),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.screenBackground,
      // 요청에 따라 불필요한 테두리·그림자·그라데이션을 쓰지 않도록
      // 전체적으로 elevation을 낮게 둔다.
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.screenBackground,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: AppColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.cardBackground,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: cardShape,
      ),
      textTheme: Typography.material2021(colorScheme: colorScheme).black
          .apply(bodyColor: AppColors.textPrimary, displayColor: AppColors.textPrimary),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.inputBackground,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.controlRadius),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.controlRadius),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.controlRadius),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppDimens.controlRadius),
          borderSide: const BorderSide(color: AppColors.error, width: 1.2),
        ),
        labelStyle: const TextStyle(color: AppColors.textSecondary),
        hintStyle: const TextStyle(color: AppColors.textSecondary),
      ),
      // 메인 버튼: 초록색 배경 + 흰색 글씨.
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.divider,
          disabledForegroundColor: AppColors.textSecondary,
          elevation: 0,
          minimumSize: const Size.fromHeight(AppDimens.controlHeight),
          shape: controlShape,
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      // 보조 버튼: 초록색 테두리 + 흰색 배경.
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: AppColors.cardBackground,
          foregroundColor: AppColors.primary,
          side: const BorderSide(color: AppColors.primary),
          minimumSize: const Size.fromHeight(AppDimens.controlHeight),
          shape: controlShape,
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: AppColors.primary),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: AppColors.primary),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.primary
              : Colors.transparent,
        ),
      ),
      chipTheme: ChipThemeData(
        selectedColor: AppColors.primarySoft,
        backgroundColor: AppColors.inputBackground,
        side: BorderSide.none,
        labelStyle: const TextStyle(color: AppColors.textPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDimens.controlRadius),
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.primary,
        linearTrackColor: AppColors.divider,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.cardBackground,
        elevation: 0,
        shape: cardShape,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.cardBackground,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.textPrimary,
        contentTextStyle: const TextStyle(color: Colors.white),
      ),
      dividerTheme: const DividerThemeData(color: AppColors.divider),
    );
  }
}
