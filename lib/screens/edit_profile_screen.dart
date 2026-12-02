import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/auth_service.dart';

/// Edit the signed-in user's photo, name, short bio and password.
/// Pops with the updated [UserProfile] when something was saved.
class EditProfileScreen extends StatefulWidget {
  final UserProfile user;

  const EditProfileScreen({super.key, required this.user});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  static const Color _bg = Color(0xFF0A0E17);
  static const Color _card = Color(0xFF131B2E);
  static const Color _field = Color(0xFF0D1424);
  static const Color _blue = Color(0xFF2563EB);
  static const Color _cyan = Color(0xFF38BDF8);
  static const Color _rose = Color(0xFFF43F5E);
  static const int _maxPhotoBytes = 4 * 1024 * 1024;

  final AuthService _auth = AuthService();
  final ImagePicker _picker = ImagePicker();

  late UserProfile _user;
  late final TextEditingController _nameController;
  late final TextEditingController _bioController;
  late final TextEditingController _emailController;
  final TextEditingController _currentController = TextEditingController();
  final TextEditingController _newController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();

  File? _pickedPhoto;
  bool _removePhoto = false;
  bool _saving = false;
  bool _savingPassword = false;
  bool _showCurrent = false;
  bool _showNew = false;

  @override
  void initState() {
    super.initState();
    _user = widget.user;
    _nameController = TextEditingController(text: _user.name);
    _bioController = TextEditingController(text: _user.bio);
    _emailController = TextEditingController(text: _user.email);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _bioController.dispose();
    _emailController.dispose();
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _toast(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          backgroundColor: error ? Colors.redAccent : const Color(0xFF16A34A),
          duration: const Duration(seconds: 3),
        ),
      );
  }

  bool get _hasPhoto =>
      _pickedPhoto != null || (!_removePhoto && _user.avatarUrl.isNotEmpty);

  Future<void> _pickPhoto() async {
    try {
      final XFile? file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 900,
        imageQuality: 85,
      );
      if (file == null) return;

      final picked = File(file.path);
      if (await picked.length() > _maxPhotoBytes) {
        _toast('That picture is bigger than 4 MB.', error: true);
        return;
      }

      if (!mounted) return;
      setState(() {
        _pickedPhoto = picked;
        _removePhoto = false;
      });
    } catch (_) {
      _toast('Could not open your gallery.', error: true);
    }
  }

  void _clearPhoto() {
    setState(() {
      _pickedPhoto = null;
      _removePhoto = true;
    });
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _toast('Please enter your name.', error: true);
      return;
    }

    setState(() => _saving = true);
    try {
      // Picture first: if it fails nothing else is saved.
      if (_pickedPhoto != null) {
        await _auth.uploadAvatar(_pickedPhoto!.path);
      } else if (_removePhoto && _user.avatarUrl.isNotEmpty) {
        await _auth.removeAvatar();
      }

      // The answer to this last call carries the full, updated profile (name, bio and picture).
      final latest = await _auth.updateProfile(
        name: name,
        bio: _bioController.text.trim(),
      );

      if (!mounted) return;
      _toast('Profile updated.');
      Navigator.pop(context, latest);
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _savePassword() async {
    final current = _currentController.text;
    final next = _newController.text;
    final confirm = _confirmController.text;

    if (current.isEmpty || next.isEmpty || confirm.isEmpty) {
      _toast('Please fill all three password fields.', error: true);
      return;
    }
    if (next.length < 8) {
      _toast('The new password needs at least 8 characters.', error: true);
      return;
    }
    if (next != confirm) {
      _toast('The new passwords do not match.', error: true);
      return;
    }

    setState(() => _savingPassword = true);
    try {
      await _auth.changePassword(
        currentPassword: current,
        newPassword: next,
        confirmation: confirm,
      );
      if (!mounted) return;
      _currentController.clear();
      _newController.clear();
      _confirmController.clear();
      _toast('Password changed.');
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _savingPassword = false);
    }
  }

  // ───────────────────────────── UI ─────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        leadingWidth: 62,
        leading: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Center(
            child: Material(
              color: _card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: Colors.white10),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.maybePop(context),
                child: const SizedBox(
                  width: 42,
                  height: 42,
                  child: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
        centerTitle: true,
        title: const Text(
          'Edit profile',
          style: TextStyle(
            color: Colors.white,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            _buildDetailsCard(),
            const SizedBox(height: 18),
            _buildPasswordCard(),
          ],
        ),
      ),
    );
  }

  Widget _cardShell({
    required String title,
    required Color barColor,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 4,
                height: 18,
                decoration: BoxDecoration(
                  color: barColor,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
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

  Widget _buildAvatar() {
    final initial =
        _user.name.isNotEmpty ? _user.name[0].toUpperCase() : 'A';

    Widget letter() => Center(
          child: Text(
            initial,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 42,
              fontWeight: FontWeight.w800,
            ),
          ),
        );

    Widget picture;
    if (_pickedPhoto != null) {
      picture = Image.file(_pickedPhoto!, fit: BoxFit.cover);
    } else if (!_removePhoto && _user.avatarUrl.isNotEmpty) {
      picture = CachedNetworkImage(
        imageUrl: _user.avatarUrl,
        fit: BoxFit.cover,
        errorWidget: (_, __, ___) => letter(),
      );
    } else {
      picture = letter();
    }

    return GestureDetector(
      onTap: _saving ? null : _pickPhoto,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 112,
            height: 112,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(34),
              gradient: const LinearGradient(
                colors: [_blue, _cyan],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: _blue.withValues(alpha: 0.45),
                  blurRadius: 26,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: _card,
                borderRadius: BorderRadius.circular(31),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: ColoredBox(color: _blue, child: picture),
              ),
            ),
          ),
          Positioned(
            right: -6,
            bottom: -6,
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _cyan,
                border: Border.all(color: _card, width: 3),
              ),
              child: const Icon(
                Icons.photo_camera_rounded,
                size: 18,
                color: Color(0xFF0A0E17),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailsCard() {
    return _cardShell(
      title: 'Your details',
      barColor: _cyan,
      children: [
        Center(child: _buildAvatar()),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _pill(
              icon: Icons.photo_library_rounded,
              label: _hasPhoto ? 'Change photo' : 'Upload photo',
              onTap: _saving ? null : _pickPhoto,
              filled: true,
            ),
            if (_hasPhoto) ...[
              const SizedBox(width: 10),
              _pill(
                icon: Icons.delete_outline_rounded,
                label: 'Remove',
                onTap: _saving ? null : _clearPhoto,
                danger: true,
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        const Center(
          child: Text(
            'JPG, PNG or WebP, up to 4 MB. Cropped to a square.',
            style: TextStyle(color: Colors.white38, fontSize: 11.5),
          ),
        ),
        const SizedBox(height: 20),
        _label('Name'),
        _input(
          controller: _nameController,
          hint: 'Your name',
          maxLength: 100,
          capitalization: TextCapitalization.words,
        ),
        const SizedBox(height: 14),
        _label('About you'),
        _input(
          controller: _bioController,
          hint: 'Movie lover. Sinhala sub fan. Weekend binge-watcher…',
          maxLength: 160,
          maxLines: 3,
        ),
        const SizedBox(height: 6),
        _label("Email  ·  can't be changed"),
        _input(
          controller: _emailController,
          hint: '',
          readOnly: true,
        ),
        const SizedBox(height: 20),
        _gradientButton(
          label: 'Save changes',
          icon: Icons.check_rounded,
          busy: _saving,
          onTap: _saving ? null : _save,
        ),
      ],
    );
  }

  Widget _buildPasswordCard() {
    return _cardShell(
      title: 'Change password',
      barColor: _rose,
      children: [
        _label('Current password'),
        _input(
          controller: _currentController,
          hint: '',
          obscure: !_showCurrent,
          suffix: _eye(_showCurrent, () => setState(() => _showCurrent = !_showCurrent)),
        ),
        const SizedBox(height: 14),
        _label('New password  ·  at least 8 characters'),
        _input(
          controller: _newController,
          hint: '',
          obscure: !_showNew,
          suffix: _eye(_showNew, () => setState(() => _showNew = !_showNew)),
        ),
        const SizedBox(height: 14),
        _label('Confirm new password'),
        _input(
          controller: _confirmController,
          hint: '',
          obscure: !_showNew,
        ),
        const SizedBox(height: 20),
        _pill(
          icon: Icons.lock_reset_rounded,
          label: _savingPassword ? 'Updating…' : 'Update password',
          onTap: _savingPassword ? null : _savePassword,
          wide: true,
        ),
      ],
    );
  }

  Widget _eye(bool visible, VoidCallback onTap) {
    return IconButton(
      onPressed: onTap,
      icon: Icon(
        visible ? Icons.visibility_off_rounded : Icons.visibility_rounded,
        size: 20,
        color: Colors.white54,
      ),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white70,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _input({
    required TextEditingController controller,
    required String hint,
    int? maxLength,
    int maxLines = 1,
    bool obscure = false,
    bool readOnly = false,
    Widget? suffix,
    TextCapitalization capitalization = TextCapitalization.none,
  }) {
    return TextField(
      controller: controller,
      maxLength: maxLength,
      maxLines: obscure ? 1 : maxLines,
      obscureText: obscure,
      readOnly: readOnly,
      textCapitalization: capitalization,
      style: TextStyle(
        color: readOnly ? Colors.white54 : Colors.white,
        fontSize: 15,
      ),
      cursorColor: _cyan,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white30, fontSize: 14),
        counterStyle: const TextStyle(color: Colors.white38, fontSize: 11),
        filled: true,
        fillColor: _field,
        suffixIcon: suffix,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Colors.white12),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _cyan, width: 1.4),
        ),
      ),
    );
  }

  Widget _pill({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool filled = false,
    bool danger = false,
    bool wide = false,
  }) {
    final Color fg = danger ? const Color(0xFFFCA5A5) : Colors.white;
    final Color bg = filled
        ? _blue
        : (danger
            ? Colors.redAccent.withValues(alpha: 0.10)
            : Colors.white.withValues(alpha: 0.06));
    final Color border = filled
        ? Colors.transparent
        : (danger ? Colors.redAccent.withValues(alpha: 0.40) : Colors.white12);

    final button = Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(30),
        side: BorderSide(color: border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(30),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          child: Row(
            mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: fg),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return wide ? SizedBox(width: double.infinity, child: button) : button;
  }

  Widget _gradientButton({
    required String label,
    required IconData icon,
    required bool busy,
    required VoidCallback? onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(colors: [_blue, _cyan]),
        boxShadow: [
          BoxShadow(
            color: _blue.withValues(alpha: 0.4),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (busy)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                else
                  Icon(icon, size: 19, color: Colors.white),
                const SizedBox(width: 8),
                Text(
                  busy ? 'Saving…' : label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
