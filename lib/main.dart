import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'screens/home_page.dart';
import 'state/chair_sync_controller.dart';
import 'state/wellness_controller.dart';

/// 啟動 Flutter 並掛載智慧座椅應用程式。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SmartChairApp());
}

/// 保存全站共用的狀態控制器。
class SmartChairApp extends StatefulWidget {
  const SmartChairApp({super.key});

  // 建立此頁面的狀態物件。
  @override
  State<SmartChairApp> createState() => _SmartChairAppState();
}

// 管理控制器生命週期與全站主題。
class _SmartChairAppState extends State<SmartChairApp> {
  late final ChairSyncController chairSyncController;
  late final WellnessController wellnessController;
  static const _appFont = 'SmartChairTimes';
  static const _fontFallback = ['SmartChairKai', 'serif'];
  static const _appFontStyle = TextStyle(
    fontFamily: _appFont,
    fontFamilyFallback: _fontFallback,
  );

  // 初始化頁面資料與所需的監聽。
  @override
  void initState() {
    super.initState();
    chairSyncController = ChairSyncController();
    wellnessController = WellnessController();
  }

  // 釋放元件使用的資源與監聽。
  @override
  void dispose() {
    chairSyncController.dispose();
    wellnessController.dispose();
    super.dispose();
  }

  // 依目前狀態建立畫面。
  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0E7490),
      brightness: Brightness.light,
    );
    final textTheme = Typography.material2018().black.apply(
      fontFamily: _appFont,
      fontFamilyFallback: _fontFallback,
    );
    final primaryTextTheme = Typography.material2018().white.apply(
      fontFamily: _appFont,
      fontFamilyFallback: _fontFallback,
    );

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'smart_chair',
      theme: ThemeData(
        useMaterial3: true,
        platform: defaultTargetPlatform,
        fontFamily: _appFont,
        fontFamilyFallback: _fontFallback,
        textTheme: textTheme,
        primaryTextTheme: primaryTextTheme,
        colorScheme: colorScheme,
        scaffoldBackgroundColor: const Color(0xFFF2F7FA),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          foregroundColor: Color(0xFF0F172A),
          elevation: 0,
          titleTextStyle: TextStyle(
            color: Color(0xFF0F172A),
            fontSize: 22,
            fontWeight: FontWeight.w800,
            fontFamily: _appFont,
            fontFamilyFallback: _fontFallback,
          ),
          toolbarTextStyle: _appFontStyle,
        ),
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
            TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          },
        ),
        cupertinoOverrideTheme: const CupertinoThemeData(
          primaryColor: Color(0xFF0E7490),
          scaffoldBackgroundColor: Color(0xFFF2F7FA),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF0F172A),
          contentTextStyle: _appFontStyle.copyWith(color: Colors.white),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          labelStyle: _appFontStyle,
          hintStyle: _appFontStyle.copyWith(color: const Color(0xFF64748B)),
          helperStyle: _appFontStyle,
          errorStyle: _appFontStyle.copyWith(color: Colors.red),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(textStyle: _appFontStyle),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(textStyle: _appFontStyle),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(textStyle: _appFontStyle),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(textStyle: _appFontStyle),
        ),
        tooltipTheme: const TooltipThemeData(textStyle: _appFontStyle),
      ),
      home: HomePage(
        chairSyncController: chairSyncController,
        wellnessController: wellnessController,
      ),
    );
  }
}
