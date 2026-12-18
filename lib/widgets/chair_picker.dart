import 'package:flutter/material.dart';

/// 只保留在線且具有座椅編號的裝置。
List<Map<String, dynamic>> selectableChairs(List<Map<String, dynamic>> chairs) {
  // 同一編號只顯示第一筆在線資料，避免多個選項共用同一個值。
  final seen = <String>{};
  final result = <Map<String, dynamic>>[];
  for (final chair in chairs) {
    final id = chair['device_id']?.toString().trim() ?? '';
    if (chair['online'] == true && id.isNotEmpty && seen.add(id)) {
      result.add({...chair, 'device_id': id});
    }
  }
  return result;
}

/// 顯示可選座椅，優先勾選目前已儲存的編號。
Future<String?> showChairPicker({
  required BuildContext context,
  required List<Map<String, dynamic>> chairs,
  required String? currentChairId,
  required String cancelLabel,
}) {
  if (chairs.isEmpty) return Future.value(null);
  // 尚未儲存座椅或原座椅已離線時，預選清單的第一張。
  currentChairId = currentChairId?.trim();
  var selectedId =
      chairs.any((chair) => chair['device_id']?.toString() == currentChairId)
      ? currentChairId
      : chairs.first['device_id']?.toString();
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const Text('選擇椅子'),
        // 清單超過視窗可用高度時允許捲動。
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: chairs.map((chair) {
              final deviceId = chair['device_id']?.toString() ?? '';
              final inUse = chair['username']?.toString().isNotEmpty ?? false;
              return ListTile(
                onTap: deviceId.isEmpty
                    ? null
                    : () => setDialogState(() => selectedId = deviceId),
                leading: Icon(
                  selectedId == deviceId
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                ),
                title: Text(deviceId),
                subtitle: inUse ? const Text('使用中') : null,
              );
            }).toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(cancelLabel),
          ),
          FilledButton(
            onPressed: selectedId == null
                ? null
                : () => Navigator.pop(dialogContext, selectedId),
            child: const Text('確認'),
          ),
        ],
      ),
    ),
  );
}
