import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../state/chair_sync_controller.dart';
import '../services/api_service.dart';
import '../state/wellness_controller.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({
    super.key,
    required this.controller,
    required this.wellnessController,
    required this.onStartStretch,
    required this.onOpenAi,
  });

  final ChairSyncController controller;
  final WellnessController wellnessController;
  final VoidCallback onStartStretch;
  final VoidCallback onOpenAi;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  bool _isLoading = false;
  bool _isCalibrating = false;
  late final VoidCallback _controllerListener;
  final Set<String> _promptedAutoCheckoutIds = {};
  bool _hasSeededNotifications = false;
  Timer? _pageTimer;

  String _postureDisplay = '無人就坐';
  String _postureCode = '';
  int _score = 0;
  String _risk = '尚無資料';
  Color _color = const Color(0xFF64748B);

  int get _todayReminderCount {
    final now = DateTime.now();
    return widget.controller.notifications.where((item) {
      if (item['kind']?.toString() == 'weekly') return false;
      final occurredAt = item['occurredAt'];
      return occurredAt is DateTime &&
          occurredAt.year == now.year &&
          occurredAt.month == now.month &&
          occurredAt.day == now.day;
    }).length;
  }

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

  @override
  void initState() {
    super.initState();
    _controllerListener = () {
      if (mounted) _syncFromController();
    };
    widget.controller.addListener(_controllerListener);
    widget.wellnessController.addListener(_controllerListener);
    _pageTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _syncFromController();
  }

  @override
  void didUpdateWidget(DashboardPage old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_controllerListener);
      widget.controller.addListener(_controllerListener);
      _syncFromController();
      _fetch();
    }
    if (old.wellnessController != widget.wellnessController) {
      old.wellnessController.removeListener(_controllerListener);
      widget.wellnessController.addListener(_controllerListener);
    }
  }

  @override
  void dispose() {
    _pageTimer?.cancel();
    widget.controller.removeListener(_controllerListener);
    widget.wellnessController.removeListener(_controllerListener);
    super.dispose();
  }

  void _syncFromController() {
    setState(() {
      _postureDisplay = widget.controller.postureLabel.isNotEmpty
          ? widget.controller.postureLabel
          : '無人就坐';
      _postureCode = widget.controller.postureCode;
      _score = widget.controller.postureScore;
      _risk = widget.controller.postureCode.isNotEmpty
          ? ApiService.toRisk(widget.controller.postureCode)
          : '尚無資料';
      _color = widget.controller.postureCode.isNotEmpty
          ? ApiService.postureColor(widget.controller.postureCode)
          : const Color(0xFF64748B);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!widget.controller.notificationHistoryLoaded) return;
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

  Future<void> _fetch() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);

    // 由控制器依後端輪詢同步資料，畫面跟著控制器狀態更新
    await widget.controller.refreshFromServer();
    if (mounted) {
      final message = widget.controller.postureCode.isNotEmpty
          ? '已同步最新姿勢資料'
          : '目前沒有後端資料，顯示無人就坐';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _calibrateAuto() async {
    if (_isCalibrating) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isCalibrating = true);

    try {
      final chairId = await ApiService.getSavedChairId();
      if (chairId == null || chairId.isEmpty) {
        throw StateError('請先到設定選擇椅子。');
      }
      final checkin = await ApiService.chairCheckin(deviceId: chairId);
      if (!checkin.success) throw StateError(checkin.message);
      widget.controller.startSession();
      final result = await ApiService.calibrateChairAuto();

      if (!mounted) return;

      if (result.success) {
        await widget.controller.refreshFromServer();
        final samplesText = result.samples != null
            ? '，樣本數 ${result.samples}'
            : '';
        messenger.showSnackBar(SnackBar(content: Text('校準成功$samplesText')));
      } else {
        messenger.showSnackBar(SnackBar(content: Text(result.message)));
      }
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            error is StateError
                ? error.message.toString()
                : '校準失敗，請檢查連線與感測器資料。',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isCalibrating = false);
      }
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
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (_isLoading)
                          const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          ),
                        if (_isLoading) const SizedBox(height: 8),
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
                  ],
                ),
                const SizedBox(height: 14),
                _postureDisplay == '無人就坐'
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
                  value: hasData ? '$_score 分' : '尚無資料',
                  icon: Icons.speed_rounded,
                  accent: _color,
                ),
                _InfoCard(
                  title: '風險等級',
                  value: _risk,
                  icon: Icons.warning_amber_rounded,
                  accent: _color,
                ),
                _InfoCard(
                  title: '今日提醒',
                  value: '$_todayReminderCount 次',
                  icon: Icons.notifications_active_rounded,
                  accent: const Color(0xFF7C3AED),
                ),
                _InfoCard(
                  title: '座椅連線',
                  value: widget.controller.chairOnline ? '線上' : '離線',
                  icon: widget.controller.chairOnline
                      ? Icons.wifi_rounded
                      : Icons.wifi_off_rounded,
                  accent: widget.controller.chairOnline
                      ? const Color(0xFF16A34A)
                      : const Color(0xFF64748B),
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

          const SizedBox(height: 10),
          AnimatedBuilder(
            animation: widget.wellnessController,
            builder: (context, _) => Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.local_florist_rounded,
                    color: Color(0xFF0F766E),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '健康花園 Lv.${widget.wellnessController.level} · ${widget.wellnessController.points} 點 · 連續 ${widget.wellnessController.streak} 天',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onStartStretch,
                    child: const Text('查看'),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),
          _buildReportSnapshot(),
          const SizedBox(height: 12),
          _buildHealthOverview(),

          const SizedBox(height: 16),

          // 快速操作
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '資料操作',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),

                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _isLoading ? null : _fetch,
                    icon: _isLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                    label: Text(_isLoading ? '取得中...' : '手動更新資料'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isCalibrating ? null : _calibrateAuto,
                    icon: _isCalibrating
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.tune_rounded),
                    label: Text(_isCalibrating ? '校準中...' : '自動校準'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReportSnapshot() {
    final counts = <String, int>{};
    final labels = <String, String>{};
    for (final item in widget.controller.postureHistory) {
      final code = item['code']?.toString() ?? item['label']?.toString() ?? '';
      final label = item['label']?.toString() ?? ApiService.toDisplayName(code);
      counts[code] = (counts[code] ?? 0) + 1;
      labels[code] = label;
    }
    final entries = counts.entries.where((entry) => entry.value > 0).toList();
    final total = entries.fold<int>(0, (sum, entry) => sum + entry.value);
    final goodCount = widget.controller.postureHistory
        .where((item) => item['isGood'] == true)
        .length;
    final averageScore = total == 0
        ? 0
        : (widget.controller.postureHistory.fold<int>(
                    0,
                    (sum, item) =>
                        sum + ((item['score'] as num?)?.toInt() ?? 0),
                  ) /
                  total)
              .round();
    final goodPercent = total == 0 ? 0 : (goodCount * 100 / total).round();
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
              _ReportMetric(label: '紀錄筆數', value: '$total 筆'),
              _ReportMetric(label: '平均分數', value: '$averageScore 分'),
              _ReportMetric(label: '姿勢穩定度', value: '$goodPercent%'),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            '最近坐姿分布',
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
                final total = entries.fold<int>(
                  0,
                  (sum, entry) => sum + entry.value,
                );
                final chart = PieChart(
                  PieChartData(
                    centerSpaceRadius: 38,
                    sectionsSpace: 2,
                    sections: entries
                        .map(
                          (entry) => PieChartSectionData(
                            value: entry.value.toDouble(),
                            title: entry.value / total >= .08
                                ? '${(entry.value * 100 / total).round()}%'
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
                                labels[entry.key] ?? entry.key,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              '${entry.value} 次',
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

  Widget _buildHealthOverview() {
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
            '健康功能捷徑',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                avatar: const Icon(Icons.psychology_alt_rounded),
                label: const Text('AI 建議'),
                onPressed: widget.onOpenAi,
              ),
              ActionChip(
                avatar: const Icon(Icons.local_florist_rounded),
                label: const Text('健康花園'),
                onPressed: widget.onStartStretch,
              ),
            ],
          ),
        ],
      ),
    );
  }

  IconData _postureIcon(String code) => switch (code) {
    'normal' => Icons.check_circle_rounded,
    'forward' => Icons.accessibility_new_rounded,
    'left' || 'right' => Icons.swap_horiz_rounded,
    'recline' => Icons.airline_seat_recline_extra_rounded,
    'sedentary' => Icons.hourglass_bottom_rounded,
    _ => Icons.info_outline_rounded,
  };
}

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
