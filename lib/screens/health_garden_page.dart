import 'dart:async';

import 'package:flutter/material.dart';

import '../models/wellness_models.dart';
import '../state/wellness_controller.dart';

/// 顯示每日健康介入任務、植物成長進度與完成歷史。
class HealthGardenPage extends StatefulWidget {
  const HealthGardenPage({
    super.key,
    required this.controller,
    required this.postureCode,
  });

  final WellnessController controller;
  final String postureCode;

  @override
  State<HealthGardenPage> createState() => _HealthGardenPageState();
}

class _HealthGardenPageState extends State<HealthGardenPage> {
  Timer? _timer;
  int _remainingSeconds = 0;
  bool _isCompleting = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _startTask(WellnessTask task) async {
    if (widget.controller.isCompletedToday(task.id)) {
      _showMessage('這項任務今天已完成，明天再來照顧花園吧！');
      return;
    }
    await widget.controller.acceptTask(task);
    if (!mounted) return;
    setState(() => _remainingSeconds = task.durationSeconds);
    StateSetter? updateDialog;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_remainingSeconds <= 1) {
        timer.cancel();
        setState(() => _remainingSeconds = 0);
      } else {
        setState(() => _remainingSeconds--);
      }
      updateDialog?.call(() {});
    });
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          updateDialog = setDialogState;
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            title: Text(task.title, textAlign: TextAlign.center),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.spa_rounded,
                  color: Color(0xFF0F766E),
                  size: 54,
                ),
                const SizedBox(height: 12),
                Text(task.description, textAlign: TextAlign.center),
                const SizedBox(height: 18),
                Text(
                  '$_remainingSeconds 秒',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            actionsAlignment: MainAxisAlignment.center,
            actions: [
              TextButton(
                onPressed: () {
                  _timer?.cancel();
                  widget.controller.cancelTask();
                  Navigator.pop(dialogContext);
                },
                child: const Text('稍後再做'),
              ),
              FilledButton(
                onPressed: _remainingSeconds == 0
                    ? () => Navigator.pop(dialogContext)
                    : null,
                child: const Text('完成練習'),
              ),
            ],
          );
        },
      ),
    );
    if (mounted && _remainingSeconds == 0) {
      final feedback = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '完成後身體感受如何？',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 6),
                const Text(
                  '你的回饋會幫助 AI 下次調整介入強度。',
                  style: TextStyle(color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 8),
                for (final item in ['更放鬆', '差不多', '仍然緊繃'])
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      item == '更放鬆'
                          ? Icons.sentiment_satisfied_alt_rounded
                          : Icons.self_improvement_rounded,
                    ),
                    title: Text(
                      item,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    onTap: () => Navigator.pop(context, item),
                  ),
              ],
            ),
          ),
        ),
      );
      if (feedback != null && mounted) await _completeTask(task, feedback);
    }
  }

  Future<void> _completeTask(WellnessTask task, String feedback) async {
    if (_isCompleting || widget.controller.isCompletedToday(task.id)) return;
    setState(() => _isCompleting = true);
    final success = await widget.controller.completeTask(
      task,
      feedback: feedback,
    );
    if (!mounted) return;
    setState(() => _isCompleting = false);
    _showMessage(success ? '太棒了！已為花園補充能量 🌱' : '任務回報失敗，請確認網路後重試。');
  }

  void _showMessage(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0F766E), Color(0xFF34A98B)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(26),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '健康花園',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '每天照顧自己一點點，讓健康慢慢長大。',
                    style: TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .18),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Icon(
                          controller.level >= 5
                              ? Icons.park_rounded
                              : controller.points >= 20
                              ? Icons.local_florist_rounded
                              : Icons.eco_rounded,
                          color: Colors.white,
                          size: 48,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '等級 ${controller.level} · ${controller.points} 點',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 17,
                              ),
                            ),
                            const SizedBox(height: 9),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: LinearProgressIndicator(
                                value: controller.growthProgress,
                                minHeight: 9,
                                backgroundColor: Colors.white24,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '距離下一階段還有 ${100 - controller.pointsInLevel} 點',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Icon(
                        Icons.local_fire_department_rounded,
                        color: Color(0xFFFFE08A),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '連續照顧 ${controller.streak} 天',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '今日完成 ${controller.records.where((r) => r.dateKey == _todayKey()).length} 項',
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '今日任務',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                  ),
                ),
                IconButton(
                  tooltip: '更新任務',
                  onPressed: controller.refreshDailyTasks,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            for (final task in controller.tasks) _taskCard(task, controller),
            if (controller.records.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Text(
                '最近完成',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              for (final record in controller.records.take(5))
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFE0F2F1),
                      child: Icon(
                        Icons.check_rounded,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                    title: Text(controller.taskTitleForRecord(record.taskId)),
                    subtitle: Text('${record.dateKey} · ${record.feedback}'),
                    trailing: Text(
                      '+${record.points}',
                      style: const TextStyle(
                        color: Color(0xFF0F766E),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  Widget _taskCard(WellnessTask task, WellnessController controller) {
    final completed = controller.isCompletedToday(task.id);
    final recommended = task.postureCode == widget.postureCode && !completed;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: recommended
              ? const Color(0xFFFFF1D6)
              : const Color(0xFFE0F2F1),
          child: Icon(
            recommended
                ? Icons.recommend_rounded
                : Icons.self_improvement_rounded,
            color: recommended
                ? const Color(0xFFB45309)
                : const Color(0xFF0F766E),
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                task.title,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            if (recommended)
              const Text(
                '推薦',
                style: TextStyle(
                  color: Color(0xFFB45309),
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            '${task.description}\n${task.durationSeconds} 秒 · +${task.points} 點',
            maxLines: 3,
          ),
        ),
        trailing: completed
            ? const Icon(Icons.check_circle_rounded, color: Color(0xFF0F766E))
            : IconButton(
                onPressed: _isCompleting ? null : () => _startTask(task),
                icon: const Icon(
                  Icons.play_circle_fill_rounded,
                  color: Color(0xFF0F766E),
                  size: 34,
                ),
              ),
      ),
    );
  }

  String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }
}
