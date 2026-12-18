import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../state/chair_sync_controller.dart';
import '../services/api_service.dart';

/// 顯示座椅即時狀態與摘要。
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, required this.controller});

  final ChairSyncController controller;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

// 保存畫面目前顯示的姿勢與操作狀態。
class _DashboardPageState extends State<DashboardPage> {
  late final VoidCallback _controllerListener;
  final Set<String> _promptedAutoCheckoutIds = {};
  bool _hasSeededNotifications = false;
  Timer? _pageTimer;

  String _postureDisplay = '無人就坐';
  String _postureCode = '';

  Color _color = const Color(0xFF64748B);

  // 將目前使用時間格式化供畫面顯示。
  String get _pageElapsedText {
    final sessionOpenedAt = widget.controller.sessionOpenedAt;
    if (sessionOpenedAt == null) return '0秒';

    final elapsed = DateTime.now().difference(sessionOpenedAt);
    final hours = elapsed.inHours;
    final minutes = elapsed.inMinutes.remainder(60);
    final seconds = elapsed.inSeconds.remainder(60);
    if (hours > 0) {
      return '$hours時${minutes.toString().padLeft(2, '0')}分${seconds.toString().padLeft(2, '0')}秒';
    }
    if (minutes > 0) {
      return '$minutes分${seconds.toString().padLeft(2, '0')}秒';
    }
    return '$seconds秒';
  }

  // 座椅資料由控制器更新，畫面計時器每秒刷新一次。
  @override
  void initState() {
    super.initState();
    _controllerListener = () {
      if (mounted) _syncFromController();
    };
    widget.controller.addListener(_controllerListener);
    _pageTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _syncFromController();
  }

  // 更換控制器時先解除舊監聽，避免收到過期資料。
  @override
  void didUpdateWidget(DashboardPage old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_controllerListener);
      widget.controller.addListener(_controllerListener);
      _syncFromController();
      unawaited(widget.controller.refreshFromServer());
    }
  }

  @override
  void dispose() {
    _pageTimer?.cancel();
    widget.controller.removeListener(_controllerListener);
    super.dispose();
  }

  // 讀取最新座椅狀態並更新儀表板。
  void _syncFromController() {
    setState(() {
      _postureDisplay = widget.controller.offline
          ? '座椅離線'
          : widget.controller.syncFailed
          ? '同步失敗'
          : widget.controller.postureLabel.isNotEmpty
          ? widget.controller.postureLabel
          : '無人就坐';
      _postureCode = widget.controller.postureCode;

      _color = widget.controller.postureCode.isNotEmpty
          ? ApiService.postureColor(widget.controller.postureCode)
          : const Color(0xFF64748B);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!widget.controller.notificationsLoaded) return;
      if (!_hasSeededNotifications) {
        for (final item in widget.controller.notifications) {
          if (item['kind']?.toString() != 'auto_checkout') continue;
          final id = item['id']?.toString();
          if (id != null && id.isNotEmpty) _promptedAutoCheckoutIds.add(id);
        }
        _hasSeededNotifications = true;
        return;
      }
      var hasNewAutoCheckout = false;
      for (final item in widget.controller.notifications.reversed) {
        if (item['kind']?.toString() != 'auto_checkout') continue;
        final id = item['id']?.toString();
        if (id != null && id.isNotEmpty && _promptedAutoCheckoutIds.add(id)) {
          hasNewAutoCheckout = true;
        }
      }
      if (hasNewAutoCheckout &&
          widget.controller.tryAcquireAutoCheckoutPrompt()) {
        _promptRecheckIn();
      }
    });
  }

  // 在座椅狀態改變時提示重新入座。
  Future<void> _promptRecheckIn() async {
    final shouldCheckin = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('椅子已自動離座'),
        content: const Text('要重新入座並繼續監測嗎？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('稍後'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('重新入座'),
          ),
        ],
      ),
    );
    if (shouldCheckin != true || !mounted) return;
    final chairId = await ApiService.getSavedChairId();
    if (!mounted) return;
    if (chairId == null || chairId.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('請先到設定選擇椅子。')));
      return;
    }
    final result = await ApiService.chairCheckin(deviceId: chairId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(result.success ? '已重新入座' : result.message)),
    );
    if (result.success) {
      widget.controller.startSession();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasData = _postureCode.isNotEmpty;
    final isGood = _postureCode == 'normal';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 姿勢狀態主卡片
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  _color.withValues(alpha: 0.92),
                  _color.withValues(alpha: 0.68),
                ],
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: _color.withValues(alpha: 0.25),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.airline_seat_recline_normal_rounded,
                        color: Colors.white,
                        size: 30,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '目前姿勢狀態',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _postureDisplay,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.18),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text(
                            '你已就座時長',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _pageElapsedText,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                (!hasData || _postureCode == 'empty')
                    ? const SizedBox.shrink()
                    : Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          isGood ? '目前良好，請維持這個姿勢' : '建議立即調整肩頸與背部角度',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          LayoutBuilder(
            builder: (context, constraints) {
              final cards = [
                _InfoCard(
                  title: '姿勢評分',
                  value: widget.controller.postureScoreText,
                  icon: Icons.speed_rounded,
                  accent: _color,
                ),
                _InfoCard(
                  title: '風險等級',
                  value: widget.controller.dailyRisk,
                  icon: Icons.warning_amber_rounded,
                  accent: _color,
                ),
                _InfoCard(
                  title: '今日提醒',
                  value: widget.controller.todayReminderText,
                  icon: Icons.notifications_active_rounded,
                  accent: const Color(0xFF7C3AED),
                ),
                _InfoCard(
                  title: '座椅電量',
                  value:
                      widget.controller.chairBattery?.label(
                        online: widget.controller.chairOnline,
                      ) ??
                      '尚無資料',
                  icon: Icons.battery_std_rounded,
                  accent: widget.controller.chairBattery?.isLow == true
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF2563EB),
                ),
              ];
              final columns = constraints.maxWidth < 520 ? 2 : 4;
              final cardWidth =
                  (constraints.maxWidth - (columns - 1) * 10) / columns;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: cards
                    .map((card) => SizedBox(width: cardWidth, child: card))
                    .toList(),
              );
            },
          ),

          const SizedBox(height: 12),
          _buildReportSnapshot(),
        ],
      ),
    );
  }

  // 彙整目前的坐姿報告摘要。
  Widget _buildReportSnapshot() {
    final c = widget.controller;
    final entries = c.todayPostures
        .map((row) => MapEntry(row['posture'] as String, row))
        .toList();
    String count(String field) {
      if (entries.isEmpty) return '尚無資料';
      var sum = 0;
      for (final entry in entries) {
        final n = entry.value[field];
        if (n is! int || n < 0) return '尚無資料';
        sum += n;
      }
      return '$sum';
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '坐姿與報表總覽',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _ReportMetric(label: '紀錄筆數', value: count('records')),
              _ReportMetric(label: '今日評分', value: c.postureScoreText),
              _ReportMetric(label: '就坐段數', value: count('episodes')),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            '今日坐姿時間占比',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (entries.isEmpty)
            Container(
              height: 150,
              alignment: Alignment.center,
              child: const Text(
                '目前尚無姿勢資料',
                style: TextStyle(color: Color(0xFF64748B)),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final chart = PieChart(
                  PieChartData(
                    centerSpaceRadius: 38,
                    sectionsSpace: 2,
                    sections: entries
                        .map(
                          (entry) => PieChartSectionData(
                            value: entry.value['ratio'],
                            title: entry.value['ratio'] >= .08
                                ? '${(entry.value['ratio'] * 100).round()}%'
                                : '',
                            color: ApiService.postureColor(entry.key),
                            radius: 54,
                            titleStyle: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                );
                final legends = entries
                    .map(
                      (entry) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Icon(
                              _postureIcon(entry.key),
                              color: ApiService.postureColor(entry.key),
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                ApiService.toDisplayName(entry.key),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              ChairSyncController.durationText(
                                entry.value,
                                c.sittingMinutes,
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList();
                if (constraints.maxWidth < 480) {
                  return Column(
                    children: [
                      SizedBox(height: 190, child: chart),
                      ...legends,
                    ],
                  );
                }
                return SizedBox(
                  height: 220,
                  child: Row(
                    children: [
                      Expanded(child: chart),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: legends,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  // 依姿勢代碼選擇圖示。
  IconData _postureIcon(String code) => switch (code) {
    'normal' => Icons.check_circle_rounded,
    'forward' => Icons.accessibility_new_rounded,
    'left' || 'right' => Icons.swap_horiz_rounded,
    'recline' => Icons.airline_seat_recline_extra_rounded,
    'sedentary' => Icons.hourglass_bottom_rounded,
    _ => Icons.info_outline_rounded,
  };
}

// 呈現摘要中的單一統計值。
class _ReportMetric extends StatelessWidget {
  const _ReportMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}

// 呈現帶圖示的狀態卡片。
class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.accent,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    color: Color(0xFF64748B),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }
}
