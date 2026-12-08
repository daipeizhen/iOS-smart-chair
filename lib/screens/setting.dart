import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/api_service.dart';
import '../widgets/chair_picker.dart';
import '../state/chair_sync_controller.dart';
import '../state/wellness_controller.dart';

/// 提供個人資料、座椅與帳號管理。
class SettingPage extends StatefulWidget {
  const SettingPage({
    super.key,
    required this.chairSyncController,
    this.isLoggedIn = false,
    this.userEmail,
    this.onLogout,
    this.onAccountDeleted,
    this.onProfileChanged,
    this.wellnessController,
  });

  final ChairSyncController chairSyncController;
  final bool isLoggedIn;
  final String? userEmail;
  final Future<void> Function()? onLogout;
  final Future<void> Function()? onAccountDeleted;
  final Future<void> Function()? onProfileChanged;
  final WellnessController? wellnessController;

  // 建立此頁面的狀態物件。
  @override
  State<SettingPage> createState() => _SettingPageState();
}

// 保存表單控制器和帳號對應的設定。
class _SettingPageState extends State<SettingPage> {
  static const List<IconData> _avatarIcons = [
    Icons.person_rounded,
    Icons.fitness_center_rounded,
    Icons.self_improvement_rounded,
    Icons.sports_esports_rounded,
    Icons.psychology_rounded,
    Icons.waves_rounded,
  ];

  static const List<Color> _avatarColors = [
    Color(0xFF0F766E),
    Color(0xFF2563EB),
    Color(0xFF7C3AED),
    Color(0xFFDB2777),
    Color(0xFFEA580C),
    Color(0xFF0EA5A7),
  ];

  static const List<String> _avatarLabels = [
    '預設',
    '運動',
    '專注',
    '活力',
    '思考',
    '波紋',
  ];

  final TextEditingController heightController = TextEditingController();
  final TextEditingController weightController = TextEditingController();
  final TextEditingController displayNameController = TextEditingController();
  final TextEditingController currentPasswordController =
      TextEditingController();
  final TextEditingController newPasswordController = TextEditingController();
  final TextEditingController confirmPasswordController =
      TextEditingController();

  bool _obscureCurrentPassword = true;
  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;
  int _avatarIndex = 0;
  Uint8List? _avatarBytes;
  String? _savedChairId;
  bool _isSelectingChair = false;
  bool _isCalibrating = false;
  bool _isDeletingAccount = false;
  final TextEditingController _deletePasswordController =
      TextEditingController();

  // 取得目前帳號的本機設定範圍。
  String get _userScope {
    final email = widget.userEmail?.trim().toLowerCase();
    if (widget.isLoggedIn && email != null && email.isNotEmpty) {
      return email;
    }
    return 'guest';
  }

  // 建立帳號專屬的本機設定鍵。
  String _key(String field) => 'settings_${_userScope}_$field';

  int get _defaultAvatarIndex =>
      (_userScope.hashCode & 0x7fffffff) % _avatarIcons.length;

  Color get _avatarColor => _avatarColors[_avatarIndex % _avatarColors.length];

  IconData get _avatarIcon => _avatarIcons[_avatarIndex % _avatarIcons.length];

  String get _avatarLabel => _avatarLabels[_avatarIndex % _avatarLabels.length];

  // 初始化頁面資料與所需的監聽。
  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  // 頁面參數改變時同步相關狀態。
  @override
  void didUpdateWidget(covariant SettingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldScope =
        (oldWidget.isLoggedIn &&
            (oldWidget.userEmail?.trim().isNotEmpty ?? false))
        ? oldWidget.userEmail!.trim().toLowerCase()
        : 'guest';
    if (oldScope != _userScope) {
      _loadSettings();
    }
  }

  // 載入本機設定並合併登入帳號的後端資料。
  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final savedChairId = await ApiService.getSavedChairId();
    debugPrint('[Setting] Loading settings for scope=$_userScope');
    final savedDisplayName = prefs.getString(_key('displayName'));
    final savedAvatarIndex = prefs.getInt(_key('avatarIndex'));

    String? heightText;
    String? weightText;
    String? displayNameText;
    String? avatarUrl;

    if (widget.isLoggedIn) {
      final profile = await ApiService.getMe();
      if (profile != null) {
        final height = profile['height']?.toString();
        final weight = profile['weight']?.toString();
        final email = profile['email']?.toString();
        final username = profile['username']?.toString();
        avatarUrl = profile['avatar_url']?.toString();
        final name =
            profile['display_name']?.toString() ??
            profile['displayName']?.toString() ??
            profile['name']?.toString() ??
            profile['nickname']?.toString();
        if (height != null && height != 'null' && height.isNotEmpty) {
          heightText = height;
        }
        if (weight != null && weight != 'null' && weight.isNotEmpty) {
          weightText = weight;
        }
        if (name != null && name.isNotEmpty && name != 'null') {
          displayNameText = name;
        } else if (username != null &&
            username.isNotEmpty &&
            username != 'null') {
          displayNameText = username;
        } else if (email != null && email.isNotEmpty && email != 'null') {
          displayNameText = email.split('@').first;
        }
        debugPrint(
          '[Setting] Loaded backend profile: height=$heightText, weight=$weightText, displayName=$displayNameText',
        );
      }
    }

    heightText ??= prefs.getString(_key('height'));
    weightText ??= prefs.getString(_key('weight'));
    displayNameText ??= savedDisplayName;
    final avatarIndex = savedAvatarIndex ?? _defaultAvatarIndex;

    if (!mounted) return;
    setState(() {
      heightController.text = heightText ?? '';
      weightController.text = weightText ?? '';
      displayNameController.text = displayNameText ?? '';
      _avatarIndex = avatarIndex;
      _savedChairId = savedChairId;
    });
    if (avatarUrl != null && avatarUrl.isNotEmpty) {
      final bytes = await ApiService.loadAvatarBytes(avatarUrl);
      if (mounted && bytes != null) setState(() => _avatarBytes = bytes);
    }
  }

  // 校準和換椅會改動目前連線的座椅，同一時間只允許一個操作。
  bool get _canUseChairActions =>
      widget.isLoggedIn && !_isSelectingChair && !_isCalibrating;

  // 執行座椅自動校正並呈現結果。
  Future<void> _calibrateAuto() async {
    if (!_canUseChairActions) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isCalibrating = true);

    try {
      final chairId = await ApiService.getSavedChairId();
      if (!mounted) return;
      if (chairId == null || chairId.isEmpty) {
        throw StateError('請先選擇椅子。');
      }
      final checkin = await ApiService.chairCheckin(deviceId: chairId);
      if (!mounted) return;
      if (!checkin.success) throw StateError(checkin.message);
      widget.chairSyncController.startSession();
      final result = await ApiService.calibrateChairAuto();

      if (!mounted) return;

      if (result.success) {
        await widget.chairSyncController.refreshFromServer();
        if (!mounted) return;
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

  // 選擇線上座椅並通知首頁重新連線。
  Future<void> _changeChair() async {
    if (!_canUseChairActions) return;
    setState(() => _isSelectingChair = true);
    try {
      final online = selectableChairs(await ApiService.getChairs());
      if (!mounted) return;
      if (online.isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('目前沒有線上的椅子，請確認椅子已開機。')));
        return;
      }
      final deviceId = await showChairPicker(
        context: context,
        chairs: online,
        currentChairId: _savedChairId,
        cancelLabel: '取消',
      );
      if (deviceId == null || !mounted) return;
      await ApiService.saveChairId(deviceId);
      if (!mounted) return;
      setState(() => _savedChairId = deviceId);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已選擇椅子：$deviceId，正在連線…')));
      await widget.onProfileChanged?.call();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('取得椅子清單失敗：$error')));
      }
    } finally {
      if (mounted) setState(() => _isSelectingChair = false);
    }
  }

  // 確認密碼後送出刪除帳號請求。
  Future<void> _deleteAccount() async {
    _deletePasswordController.clear();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('刪除帳號'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '刪除後無法復原，坐姿紀錄、通知與花園進度都會刪除。',
              style: TextStyle(color: Color(0xFFB91C1C)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _deletePasswordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: '請輸入密碼'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('確認刪除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (_deletePasswordController.text.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('請輸入密碼')));
      return;
    }
    setState(() => _isDeletingAccount = true);
    final error = await ApiService.deleteAccount(
      _deletePasswordController.text,
    );
    if (!mounted) return;
    setState(() => _isDeletingAccount = false);
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    await widget.onAccountDeleted?.call();
  }

  // 選取圖片並上傳為個人頭像。
  Future<void> _uploadAvatarFile() async {
    if (!widget.isLoggedIn) return;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (result == null || result.files.single.bytes == null) return;
    final file = result.files.single;
    final extension = (file.extension ?? '').toLowerCase();
    if (!{'jpg', 'jpeg', 'png'}.contains(extension) ||
        file.bytes!.length > 5 * 1024 * 1024) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('請選擇 5 MB 以下的 PNG 或 JPG 圖片。')),
        );
      }
      return;
    }
    final resultUpload = await ApiService.uploadAvatar(
      bytes: file.bytes!,
      filename: file.name,
    );
    if (!mounted) return;
    if (resultUpload.success) setState(() => _avatarBytes = file.bytes);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(resultUpload.message)));
  }

  // 儲存個人資料與頭像偏好。
  Future<bool> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final heightStr = heightController.text.trim();
    final weightStr = weightController.text.trim();
    final displayNameStr = displayNameController.text.trim();

    await prefs.setString(_key('height'), heightStr);
    await prefs.setString(_key('weight'), weightStr);
    await prefs.setString(_key('displayName'), displayNameStr);
    await prefs.setInt(_key('avatarIndex'), _avatarIndex);
    debugPrint(
      '[Setting] Saved locally for scope=$_userScope: displayName=$displayNameStr, avatarIndex=$_avatarIndex, height=$heightStr, weight=$weightStr',
    );

    if (widget.isLoggedIn) {
      try {
        final height = double.tryParse(heightStr);
        final weight = double.tryParse(weightStr);
        final updates = <String, dynamic>{'display_name': displayNameStr};
        if (height != null) updates['height'] = height;
        if (weight != null) updates['weight'] = weight;

        final ok = await ApiService.updateMe(updates);
        debugPrint('[Setting] updateMe ok=$ok, updates=$updates');
        return ok;
      } catch (e) {
        debugPrint('[Setting] updateMe error: $e');
        return false;
      }
    }

    return true;
  }

  // 開啟頭像選擇介面。
  Future<void> _pickAvatar() async {
    final selected = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '選擇頭像',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              const Text(
                '這個頭像會保存在目前帳號的本地設定中。',
                style: TextStyle(color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 16),
              GridView.builder(
                shrinkWrap: true,
                itemCount: _avatarIcons.length,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 0.92,
                ),
                itemBuilder: (context, index) {
                  final selectedAvatar = index == _avatarIndex;
                  return InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => Navigator.of(sheetContext).pop(index),
                    child: Container(
                      decoration: BoxDecoration(
                        color: selectedAvatar
                            ? _avatarColors[index].withValues(alpha: 0.16)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: selectedAvatar
                              ? _avatarColors[index]
                              : const Color(0xFFE2E8F0),
                          width: selectedAvatar ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CircleAvatar(
                            radius: 28,
                            backgroundColor: _avatarColors[index],
                            child: Icon(
                              _avatarIcons[index],
                              color: Colors.white,
                              size: 30,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _avatarLabels[index],
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );

    if (selected != null && mounted) {
      setState(() => _avatarIndex = selected);
    }
  }

  // 驗證密碼欄位並送出更新。
  Future<void> _changePassword() async {
    final currentPassword = currentPasswordController.text;
    final newPassword = newPasswordController.text;
    final confirmPassword = confirmPasswordController.text;

    if (currentPassword.trim().isEmpty || newPassword.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('請填寫目前密碼與新密碼')));
      return;
    }

    if (newPassword.length < 6) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('新密碼至少需要 6 碼')));
      return;
    }

    if (newPassword != confirmPassword) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('兩次輸入的新密碼不一致')));
      return;
    }

    final result = await ApiService.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );

    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(result.message)));

    if (result.success) {
      currentPasswordController.clear();
      newPasswordController.clear();
      confirmPasswordController.clear();
    }
  }

  // 依頭像資料顯示圖片或預設圖示。
  Widget _buildAvatarPreview() {
    if (_avatarBytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Image.memory(
          _avatarBytes!,
          width: 86,
          height: 86,
          fit: BoxFit.cover,
        ),
      );
    }
    return Container(
      width: 86,
      height: 86,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [_avatarColor, _avatarColor.withValues(alpha: 0.76)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: _avatarColor.withValues(alpha: 0.25),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Icon(_avatarIcon, color: Colors.white, size: 44),
    );
  }

  // 建立可切換密碼可見性的輸入欄位。
  Widget _buildPasswordField({
    required String label,
    required TextEditingController controller,
    required bool obscureText,
    required VoidCallback onToggle,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        suffixIcon: IconButton(
          onPressed: onToggle,
          icon: Icon(obscureText ? Icons.visibility_off : Icons.visibility),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFF0F766E), width: 1.5),
        ),
      ),
    );
  }

  // 釋放元件使用的資源與監聽。
  @override
  void dispose() {
    heightController.dispose();
    weightController.dispose();
    displayNameController.dispose();
    currentPasswordController.dispose();
    newPasswordController.dispose();
    confirmPasswordController.dispose();
    _deletePasswordController.dispose();
    super.dispose();
  }

  /// 建立個人資料表單欄位。
  Widget buildTextField({
    required String label,
    required String unit,
    required TextEditingController controller,
    required IconData icon,
    String? helper,
    TextInputType keyboardType = TextInputType.number,
    bool readOnly = false,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        readOnly: readOnly,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: Color(0xFF0F172A),
        ),
        decoration: InputDecoration(
          prefixIcon: Icon(icon, color: const Color(0xFF0F766E), size: 24),
          labelText: label,
          helperText: helper,
          helperMaxLines: 2,
          suffixText: unit,
          suffixStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Color(0xFF475569),
          ),
          filled: true,
          fillColor: const Color(0xFFF8FAFC),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 18,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: Color(0xFF0F766E), width: 1.5),
          ),
        ),
      ),
    );
  }

  // 將一組設定以帶標題的卡片呈現。
  Widget _sectionPanel({
    required String title,
    required IconData icon,
    required Color accent,
    required List<Widget> children,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: accent, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          ...children,
        ],
      ),
    );
  }

  // 依目前狀態建立畫面。
  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: widget.isLoggedIn
                      ? _avatarColor.withValues(alpha: 0.15)
                      : const Color(0xFF94A3B8).withValues(alpha: 0.18),
                  child: widget.isLoggedIn
                      ? Icon(_avatarIcon, color: _avatarColor)
                      : const Icon(
                          Icons.person_rounded,
                          color: Color(0xFF64748B),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.isLoggedIn ? '帳號已連線' : '尚未登入',
                        style: const TextStyle(
                          fontSize: 16,
                          color: Color(0xFF0F172A),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.userEmail ?? '登入後可自動同步你的偏好設定',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFF64748B)),
                      ),
                      if (displayNameController.text.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          displayNameController.text.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFF0F766E)),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

          LayoutBuilder(
            builder: (context, constraints) {
              final profilePanel = _sectionPanel(
                title: '使用者資料',
                icon: Icons.badge_rounded,
                accent: const Color(0xFF0F766E),
                children: [
                  Row(
                    children: [
                      _buildAvatarPreview(),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '個人頭像',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _avatarLabel,
                              style: const TextStyle(color: Color(0xFF64748B)),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton(
                              onPressed: _pickAvatar,
                              child: const Text('更換頭像'),
                            ),
                            if (widget.isLoggedIn)
                              TextButton.icon(
                                onPressed: _uploadAvatarFile,
                                icon: const Icon(
                                  Icons.upload_file_rounded,
                                  size: 18,
                                ),
                                label: const Text('從裝置上傳'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  buildTextField(
                    label: '顯示名稱',
                    unit: '',
                    controller: displayNameController,
                    icon: Icons.badge_outlined,
                    keyboardType: TextInputType.name,
                    helper: '這個名稱只會儲存在目前帳號的本地設定',
                  ),
                  buildTextField(
                    label: '身高',
                    unit: 'cm',
                    controller: heightController,
                    icon: Icons.height_rounded,
                    helper: '建議填寫實際身高，讓姿勢判斷更準確',
                  ),
                  buildTextField(
                    label: '體重',
                    unit: 'kg',
                    controller: weightController,
                    icon: Icons.monitor_weight_rounded,
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.alternate_email_rounded,
                          color: Color(0xFF0F766E),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            widget.userEmail ?? '尚未登入',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Text(
                          '登入帳號',
                          style: TextStyle(color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                ],
              );

              if (constraints.maxWidth < 820) {
                return Column(children: [profilePanel]);
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Expanded(child: profilePanel)],
              );
            },
          ),

          if (widget.wellnessController != null) ...[
            const SizedBox(height: 14),
            AnimatedBuilder(
              animation: widget.wellnessController!,
              builder: (context, _) => _sectionPanel(
                title: '健康介入偏好',
                icon: Icons.spa_rounded,
                accent: const Color(0xFF16A34A),
                children: [
                  Text(
                    'Lv.${widget.wellnessController!.level} · ${widget.wellnessController!.points} 點 · 連續 ${widget.wellnessController!.streak} 天',
                    style: const TextStyle(
                      color: Color(0xFF166534),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'AI 建議可加入每日任務，完成後的回饋會累積花園能量。',
                    style: TextStyle(color: Color(0xFF64748B)),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 16),
          _sectionPanel(
            // 顯示已儲存的座椅，並提供切換入口。
            title: '座椅設定',
            icon: Icons.event_seat_rounded,
            accent: const Color(0xFF2563EB),
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.event_seat_rounded,
                    color: Color(0xFF2563EB),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _savedChairId == null ? '尚未選擇椅子' : '目前椅子：$_savedChairId',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _canUseChairActions ? _changeChair : null,
                    icon: _isSelectingChair
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.swap_horiz_rounded),
                    label: Text(_savedChairId == null ? '選擇椅子' : '更換椅子'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                '只列出目前線上的椅子；選擇後即用於監測、入座與狀態同步。',
                style: TextStyle(color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _canUseChairActions ? _calibrateAuto : null,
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

          const SizedBox(height: 16),
          _sectionPanel(
            title: '修改密碼',
            icon: Icons.lock_rounded,
            accent: const Color(0xFFEA580C),
            children: [
              _buildPasswordField(
                label: '目前密碼',
                controller: currentPasswordController,
                obscureText: _obscureCurrentPassword,
                onToggle: () => setState(() {
                  _obscureCurrentPassword = !_obscureCurrentPassword;
                }),
              ),
              const SizedBox(height: 12),
              _buildPasswordField(
                label: '新密碼',
                controller: newPasswordController,
                obscureText: _obscureNewPassword,
                onToggle: () => setState(() {
                  _obscureNewPassword = !_obscureNewPassword;
                }),
              ),
              const SizedBox(height: 12),
              _buildPasswordField(
                label: '確認新密碼',
                controller: confirmPasswordController,
                obscureText: _obscureConfirmPassword,
                onToggle: () => setState(() {
                  _obscureConfirmPassword = !_obscureConfirmPassword;
                }),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: widget.isLoggedIn ? _changePassword : null,
                  child: const Text('更新密碼'),
                ),
              ),
            ],
          ),

          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () async {
                final syncedOk = await _saveSettings();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(syncedOk ? '設定已儲存' : '設定已儲存本地，但同步到伺服器失敗'),
                  ),
                );
                if (syncedOk) {
                  await widget.onProfileChanged?.call();
                }
              },
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text('儲存設定', style: TextStyle(fontSize: 16)),
            ),
          ),
          if (widget.isLoggedIn) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _isDeletingAccount ? null : _deleteAccount,
                icon: _isDeletingAccount
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.delete_forever_rounded),
                label: const Text('刪除帳號'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFB91C1C),
                  side: const BorderSide(color: Color(0xFFFCA5A5)),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: TextButton.icon(
                onPressed: widget.onLogout,
                icon: const Icon(Icons.logout_rounded, color: Colors.red),
                label: const Text(
                  '登出帳號',
                  style: TextStyle(color: Colors.red, fontSize: 16),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
