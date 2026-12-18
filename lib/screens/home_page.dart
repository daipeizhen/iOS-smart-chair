import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import '../services/api_service.dart';
import '../state/chair_sync_controller.dart';
import 'auth_page.dart';
import 'dashboard.dart';
import 'notification.dart';
import 'setting.dart';
import 'ai_advice_page.dart';
import 'health_garden_page.dart';
import '../state/wellness_controller.dart';

/// 銜接帳號入口和登入後的各功能頁。
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.chairSyncController,
    this.wellnessController,
  });

  final ChairSyncController chairSyncController;
  final WellnessController? wellnessController;

  @override
  State<HomePage> createState() => _HomePageState();
}

// 保存登入狀態、分頁與座椅入座資訊。
class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  // iPhone 與主畫面 PWA 恢復前景時，立即更新今日資料與座椅狀態。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isLoggedIn) {
      if (widget.chairSyncController.isAutoSyncing) {
        unawaited(widget.chairSyncController.refreshFromServer());
      }
      unawaited(_wellnessController.refreshForToday());
    }
  }

  int currentIndex = 0;
  int _authRefreshVersion = 0;
  bool _isLoggedIn = false;
  String? _userEmail;
  String? _checkedInChairId;
  String? _checkingIn;
  late final WellnessController _wellnessController =
      widget.wellnessController ?? WellnessController();
  late final bool _ownsWellnessController = widget.wellnessController == null;

  final List<Map<String, dynamic>> navItems = const [
    {'icon': Icons.event_seat, 'label': '健康總覽', 'hint': '坐姿與報表'},
    {'icon': Icons.psychology_alt_rounded, 'label': 'AI 建議', 'hint': '治療師建議'},
    {'icon': Icons.local_florist_rounded, 'label': '健康花園', 'hint': '每日養成'},
    {'icon': Icons.notifications_active_rounded, 'label': '通知', 'hint': '提醒中心'},
  ];

  // 先還原登入狀態，再決定顯示登入入口或主畫面。
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshAuthState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsWellnessController) _wellnessController.dispose();
    super.dispose();
  }

  // 恢復登入狀態並同步帳號及座椅資料。
  Future<void> _refreshAuthState() async {
    final refreshVersion = ++_authRefreshVersion;
    final wasLoggedIn = _isLoggedIn;
    final loggedIn = await ApiService.isLoggedIn();
    final email = await ApiService.getUserEmail();
    final chairId = loggedIn ? await ApiService.getSavedChairId() : null;
    if (mounted && refreshVersion == _authRefreshVersion) {
      setState(() {
        _isLoggedIn = loggedIn;
        _userEmail = email;
        if (!loggedIn) {
          currentIndex = 0;
        }
      });

      if (loggedIn && chairId != null && chairId.isNotEmpty) {
        unawaited(_ensureChairSession(chairId));
      } else if (!loggedIn && wasLoggedIn) {
        _checkedInChairId = null;
        widget.chairSyncController.stopSession();
        widget.chairSyncController.stopAutoSync();
        widget.chairSyncController.clearUserData();
      }
    }
    if (refreshVersion == _authRefreshVersion) {
      await _wellnessController.initialize(loggedIn ? email : null);
    }
  }

  // 為選定的座椅建立或恢復入座流程。
  Future<void> _ensureChairSession(String chairId) async {
    if (_checkingIn == chairId) return;
    final identity = widget.chairSyncController.identity;
    final needsCheckin =
        _checkedInChairId != chairId ||
        widget.chairSyncController.sessionOpenedAt == null;
    if (!needsCheckin && widget.chairSyncController.isAutoSyncing) return;

    _checkingIn = chairId;
    try {
      if (needsCheckin) {
        final checkin = await ApiService.chairCheckin(deviceId: chairId);
        if (!mounted || identity != widget.chairSyncController.identity) return;
        if (!checkin.success) {
          if (!widget.chairSyncController.isAutoSyncing) {
            widget.chairSyncController.startAutoSync();
          }
          if (mounted) _showMsg(checkin.message);
          return;
        }
        _checkedInChairId = chairId;
      }
      widget.chairSyncController.startSession();
      if (!widget.chairSyncController.isAutoSyncing) {
        widget.chairSyncController.startAutoSync();
      }
    } finally {
      if (_checkingIn == chairId) _checkingIn = null;
    }
  }

  // 透過提示列顯示簡短的操作結果。
  void _showMsg(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // 開啟帳號表單並在返回後更新首頁。
  Future<void> _openAuth(AuthMode mode) async {
    final String? email = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => AuthPage(initialMode: mode)),
    );

    if (email != null && mounted) {
      _showMsg(mode == AuthMode.login ? '登入成功' : '註冊成功');
      await _refreshAuthState();
      if (mounted) {
        setState(() => currentIndex = 0);
      }
    }
  }

  // 先嘗試離座，再清除登入狀態。
  Future<void> _logout() async {
    // 在登出前嘗試 checkout（代表使用者離開椅子）
    try {
      await ApiService.chairCheckout();
    } catch (_) {
      // 忽略 checkout 錯誤，仍然繼續登出流程
    }

    await ApiService.logout();
    if (!mounted) return;
    widget.chairSyncController.stopSession();
    widget.chairSyncController.stopAutoSync();
    _checkedInChairId = null;
    widget.chairSyncController.clearUserData();
    _showMsg('已登出');
    await _refreshAuthState();
  }

  // 刪除帳號後清除首頁的使用者狀態。
  Future<void> _accountDeleted() async {
    _checkedInChairId = null;
    widget.chairSyncController.stopSession();
    widget.chairSyncController.stopAutoSync();
    widget.chairSyncController.clearUserData();
    await _refreshAuthState();
    if (mounted) Navigator.of(context).pop();
  }

  // 開啟設定頁並接收設定更新。
  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('設定')),
          body: SettingPage(
            chairSyncController: widget.chairSyncController,
            isLoggedIn: _isLoggedIn,
            userEmail: _userEmail,
            wellnessController: _wellnessController,
            onLogout: () async {
              await _logout();
              if (mounted) Navigator.of(context).pop();
            },
            onAccountDeleted: _accountDeleted,
            onProfileChanged: _refreshAuthState,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isCompact = MediaQuery.sizeOf(context).width < 600;

    if (!_isLoggedIn) {
      return _AuthLandingPage(
        onLogin: () => _openAuth(AuthMode.login),
        onRegister: () => _openAuth(AuthMode.register),
      );
    }

    final pages = [
      DashboardPage(controller: widget.chairSyncController),
      AiAdvicePage(
        controller: widget.chairSyncController,
        isLoggedIn: _isLoggedIn,
        wellnessController: _wellnessController,
      ),
      HealthGardenPage(
        controller: _wellnessController,
        postureCode: widget.chairSyncController.postureCode,
      ),
      NotificationPage(
        controller: widget.chairSyncController,
        wellnessController: _wellnessController,
      ),
    ];

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFE9F7FC), Color(0xFFF5F8FA)],
          ),
        ),
        child: SafeArea(
          bottom: !isCompact,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: _BrandBadge(
                                  colorScheme: colorScheme,
                                  compact: isCompact,
                                ),
                              ),
                            ),
                          ),
                          IconButton.filledTonal(
                            onPressed: _openSettings,
                            tooltip: '個人設定',
                            style: IconButton.styleFrom(
                              backgroundColor: colorScheme.primary.withValues(
                                alpha: 0.10,
                              ),
                              foregroundColor: colorScheme.primary,
                            ),
                            icon: const Icon(CupertinoIcons.gear),
                          ),
                          IconButton(
                            onPressed: _logout,
                            tooltip: '登出',
                            icon: const Icon(Icons.logout_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (!isCompact)
                        Row(
                          children: List.generate(navItems.length, (index) {
                            final bool selected = index == currentIndex;
                            return Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(18),
                                  onTap: () =>
                                      setState(() => currentIndex = index),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 18,
                                      horizontal: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? colorScheme.primary
                                          : const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          navItems[index]['icon'] as IconData,
                                          size: selected ? 26 : 24,
                                          color: selected
                                              ? Colors.white
                                              : const Color(0xFF475569),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          navItems[index]['label'] as String,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: selected ? 16 : 15,
                                            color: selected
                                                ? Colors.white
                                                : const Color(0xFF334155),
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(child: pages[currentIndex]),
            ],
          ),
        ),
      ),
      // 依可用寬度選擇底部導覽的呈現方式。
      bottomNavigationBar: isCompact
          ? SafeArea(
              top: false,
              child: defaultTargetPlatform == TargetPlatform.iOS
                  ? CupertinoTabBar(
                      currentIndex: currentIndex,
                      onTap: (index) => setState(() => currentIndex = index),
                      activeColor: colorScheme.primary,
                      backgroundColor: Colors.white,
                      items: [
                        for (final item in navItems)
                          BottomNavigationBarItem(
                            icon: Icon(item['icon'] as IconData),
                            label: item['label'] as String,
                          ),
                      ],
                    )
                  : NavigationBar(
                      selectedIndex: currentIndex,
                      onDestinationSelected: (index) =>
                          setState(() => currentIndex = index),
                      destinations: [
                        for (final item in navItems)
                          NavigationDestination(
                            icon: Icon(item['icon'] as IconData),
                            label: item['label'] as String,
                          ),
                      ],
                    ),
            )
          : null,
    );
  }
}

// 提供訪客登入與註冊入口。
class _AuthLandingPage extends StatelessWidget {
  const _AuthLandingPage({required this.onLogin, required this.onRegister});

  final VoidCallback onLogin;
  final VoidCallback onRegister;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isCompact = MediaQuery.sizeOf(context).width < 600;

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFE6F7FB), Color(0xFFF7FAFC), Color(0xFFF1F8F6)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _BrandBadge(colorScheme: colorScheme, compact: isCompact),
                    const SizedBox(height: 36),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: onLogin,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 20),
                              textStyle: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                              side: BorderSide(color: colorScheme.primary),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            child: const Text(
                              '登入',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: onRegister,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 20),
                              textStyle: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            child: const Text(
                              '註冊',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// 顯示智慧座椅的品牌圖示。
class _BrandBadge extends StatelessWidget {
  const _BrandBadge({required this.colorScheme, required this.compact});

  final ColorScheme colorScheme;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: compact ? 32 : 40,
          height: compact ? 32 : 40,
          decoration: BoxDecoration(
            color: colorScheme.primary.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.phone_iphone_rounded,
            color: colorScheme.primary,
            size: compact ? 20 : 26,
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '智慧座椅',
          style: TextStyle(
            fontSize: compact ? 30 : 40,
            fontWeight: FontWeight.w900,
            color: Color(0xFF0F172A),
            letterSpacing: 1.2,
          ),
        ),
      ],
    );
  }
}
