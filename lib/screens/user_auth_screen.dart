import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../services/watch_history_service.dart';
import '../services/watchlist_service.dart';
import 'edit_profile_screen.dart';

class UserAuthScreen extends StatefulWidget {
  const UserAuthScreen({super.key});

  @override
  State<UserAuthScreen> createState() => _UserAuthScreenState();
}

class _UserAuthScreenState extends State<UserAuthScreen> {
  static const Color _heartRose = Color(0xFFF43F5E);

  final AuthService _authService = AuthService();
  final WatchHistoryService _historyService = WatchHistoryService();
  final WatchlistService _watchlistService = WatchlistService();

  bool _isLogin = true;
  bool _isLoading = false;
  bool _isDataLoading = false;
  bool _obscurePassword = true;
  int _profileTab = 0; // 0 = Watchlist, 1 = Watch History

  UserProfile? _loggedInUser;
  List<WatchHistoryItem> _historyItems = [];
  List<WatchlistItem> _watchlistItems = [];

  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _checkCurrentUser();
  }

  Future<void> _checkCurrentUser() async {
    final user = await _authService.getCurrentUser();
    final isLoggedIn = await _authService.isUserLoggedIn();
    if (!mounted) return;
    if (isLoggedIn && user != null) {
      setState(() {
        _loggedInUser = user;
        _isDataLoading = true;
      });
      // Pick up the latest name / picture from the server without blocking the lists.
      _authService.refreshProfile().then((fresh) {
        if (fresh != null && mounted) setState(() => _loggedInUser = fresh);
      });
      await _loadProfileLists();
    }
  }

  Future<void> _loadProfileLists() async {
    final results = await Future.wait([
      _watchlistService.fetchWatchlist(),
      _historyService.fetchHistory(),
    ]);
    if (!mounted) return;
    setState(() {
      _watchlistItems = results[0] as List<WatchlistItem>;
      _historyItems = results[1] as List<WatchHistoryItem>;
      _isDataLoading = false;
    });
  }

  Future<void> _openEditProfile() async {
    final user = _loggedInUser;
    if (user == null) return;
    final updated = await Navigator.push<UserProfile>(
      context,
      MaterialPageRoute(builder: (_) => EditProfileScreen(user: user)),
    );
    if (updated != null && mounted) {
      setState(() => _loggedInUser = updated);
    }
  }

  Future<void> _removeWatchlistItem(WatchlistItem item) async {
    final removed = await _watchlistService.removeFromWatchlist(item.movieId);
    if (!mounted) return;
    if (removed) {
      setState(() {
        _watchlistItems.removeWhere((e) => e.movieId == item.movieId);
      });
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not remove it. Please try again.'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Future<void> _removeHistoryItem(int id) async {
    final ok = await _historyService.removeHistoryItem(id);
    if (ok && mounted) {
      setState(() {
        _historyItems.removeWhere((e) => e.id == id);
      });
    }
  }

  String _formatSeconds(int totalSeconds) {
    if (totalSeconds <= 0) return '00:00';
    final hours = totalSeconds ~/ 3600;
    final minutes = ((totalSeconds % 3600) ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$minutes:$seconds';
    return '$minutes:$seconds';
  }

  Future<void> _handleSubmit() async {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if ((!_isLogin && name.isEmpty) || email.isEmpty || password.isEmpty) {
      _showMessage('කරුණාකර සියලුම විස්තර ඇතුළත් කරන්න.', isError: true);
      return;
    }

    setState(() => _isLoading = true);

    try {
      if (_isLogin) {
        await _authService.loginUser(email: email, password: password);
      } else {
        await _authService.registerUser(
          name: name,
          email: email,
          password: password,
        );
      }

      if (!mounted) return;
      _showMessage(
        _isLogin ? 'සාර්ථකව Log වුණා!' : 'Account එක සාර්ථකව නිර්මාණය වුණා!',
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      _showMessage(
        e.toString().replaceFirst('Exception: ', ''),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleLogout() async {
    setState(() => _isLoading = true);
    await _authService.logoutUser();
    if (!mounted) return;
    setState(() {
      _loggedInUser = null;
      _historyItems = [];
      _watchlistItems = [];
      _isLoading = false;
    });
    _showMessage('Account එකෙන් Logout වුණා.');
    Navigator.pop(context, true);
  }

  void _showMessage(String text, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: isError ? Colors.redAccent : const Color(0xFF16A34A),
      ),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0E17),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0E17),
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        leadingWidth: 62,
        leading: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Center(
            child: _roundIconButton(
              icon: Icons.arrow_back_ios_new_rounded,
              tooltip: 'Back',
              onTap: () => Navigator.maybePop(context),
            ),
          ),
        ),
        centerTitle: true,
        title: Text(
          _loggedInUser != null
              ? 'My Profile'
              : (_isLogin ? 'Sign In' : 'Create Account'),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          if (_loggedInUser != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: _roundIconButton(
                  icon: Icons.logout_rounded,
                  tooltip: 'Logout',
                  color: Colors.redAccent,
                  onTap: _isLoading ? null : _handleLogout,
                ),
              ),
            ),
        ],
      ),
      body: _loggedInUser != null ? _buildProfileView() : _buildAuthForm(),
    );
  }

  // ───────────────────────── Profile (redesigned) ─────────────────────────

  static const Color _bg = Color(0xFF0A0E17);
  static const Color _card = Color(0xFF131B2E);
  static const Color _blue = Color(0xFF2563EB);
  static const Color _cyan = Color(0xFF38BDF8);

  Widget _roundIconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onTap,
    Color color = Colors.white,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: _card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Colors.white10),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(icon, size: 19, color: color),
          ),
        ),
      ),
    );
  }

  Widget _buildProfileView() {
    final isWatchlist = _profileTab == 0;
    final count = isWatchlist ? _watchlistItems.length : _historyItems.length;

    return RefreshIndicator(
      color: _cyan,
      backgroundColor: _card,
      onRefresh: _loadProfileLists,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _buildProfileHeader()),
          SliverToBoxAdapter(child: _buildStatsRow()),
          SliverToBoxAdapter(child: _buildActionButtons()),
          SliverToBoxAdapter(child: _buildSectionHeader(isWatchlist, count)),
          if (_isDataLoading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(top: 50),
                child: Center(child: CircularProgressIndicator(color: _cyan)),
              ),
            )
          else if (count == 0)
            SliverToBoxAdapter(child: _buildEmptyState(isWatchlist))
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => isWatchlist
                      ? _watchlistCard(_watchlistItems[index])
                      : _historyCard(_historyItems[index]),
                  childCount: count,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// "Premium: unlimited downloads" or "Free: 1 of 2 downloads left this month".
  Widget _buildPlanChip() {
    final user = _loggedInUser;
    final premium = user?.isPremium == true || user?.downloads?.unlimited == true;
    final text = premium
        ? 'Premium: unlimited downloads'
        : (user?.downloads?.summaryText ?? 'Free plan');
    const gold = Color(0xFFFBBF24);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: (premium ? gold : Colors.white).withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: (premium ? gold : Colors.white).withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            premium ? Icons.workspace_premium_rounded : Icons.download_rounded,
            size: 14,
            color: premium ? gold : Colors.white70,
          ),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              color: premium ? gold : Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderAvatar(String name) {
    final url = _loggedInUser?.avatarUrl ?? '';
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'A';

    final letter = Center(
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 36,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    );

    return GestureDetector(
      onTap: _openEditProfile,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SizedBox(
            width: 88,
            height: 88,
            child: ClipOval(
              child: ColoredBox(
                color: _blue,
                child: url.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: url,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => letter,
                      )
                    : letter,
              ),
            ),
          ),
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _cyan,
                border: Border.all(color: _bg, width: 3),
              ),
              child: const Icon(
                Icons.edit_rounded,
                size: 14,
                color: Color(0xFF0A0E17),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileHeader() {
    final name = _loggedInUser?.name ?? 'AuraCinema User';
    final email = _loggedInUser?.email ?? '';

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.55),
          radius: 0.95,
          colors: [_blue.withValues(alpha: 0.20), Colors.transparent],
        ),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [_blue, _cyan],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: _blue.withValues(alpha: 0.45),
                  blurRadius: 28,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: _bg,
              ),
              child: _buildHeaderAvatar(name),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Welcome back,',
            style: TextStyle(color: Colors.white54, fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            email,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white54, fontSize: 13),
          ),
          if ((_loggedInUser?.bio ?? '').isNotEmpty) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                _loggedInUser!.bio,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 13.5,
                  height: 1.35,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          _buildPlanChip(),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: _cyan.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _cyan.withValues(alpha: 0.25)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.auto_awesome_rounded, size: 13, color: _cyan),
                SizedBox(width: 6),
                Text(
                  "Ready for tonight's movie?",
                  style: TextStyle(
                    color: _cyan,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsRow() {
    final totalSeconds =
        _historyItems.fold<int>(0, (sum, e) => sum + e.positionSeconds);
    final hours = totalSeconds / 3600;
    final hoursLabel =
        hours >= 10 ? hours.toStringAsFixed(0) : hours.toStringAsFixed(1);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Row(
        children: [
          Expanded(
            child: _statTile(
              icon: Icons.favorite_rounded,
              value: '${_watchlistItems.length}',
              label: 'Watchlist',
              active: _profileTab == 0,
              iconColor: _heartRose,
              onTap: () => setState(() => _profileTab = 0),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _statTile(
              icon: Icons.history_rounded,
              value: '${_historyItems.length}',
              label: 'Watched',
              active: _profileTab == 1,
              iconColor: _cyan,
              onTap: () => setState(() => _profileTab = 1),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _statTile(
              icon: Icons.timer_outlined,
              value: hoursLabel,
              label: 'Hours',
              active: false,
              iconColor: const Color(0xFFA78BFA),
              onTap: null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _statTile({
    required IconData icon,
    required String value,
    required String label,
    required bool active,
    required Color iconColor,
    required VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: active ? _blue : _card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: active ? Colors.transparent : Colors.white10),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: _blue.withValues(alpha: 0.45),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ]
              : const [],
        ),
        child: Column(
          children: [
            Icon(icon, size: 18, color: active ? Colors.white : iconColor),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w800,
                height: 1.1,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: active ? Colors.white : Colors.white54,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
      child: Column(
        children: [
          _buildEditLogoutRow(),
          const SizedBox(height: 10),
          Material(
            color: Colors.white.withValues(alpha: 0.05),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Colors.white12),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.pop(context, true),
              child: const SizedBox(
                width: double.infinity,
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 13),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.home_rounded, size: 19, color: Colors.white70),
                      SizedBox(width: 8),
                      Text(
                        'Browse movies',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditLogoutRow() {
    return Row(
        children: [
          Expanded(
            flex: 3,
            child: Container(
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
                  onTap: _openEditProfile,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.edit_rounded, size: 18, color: Colors.white),
                        SizedBox(width: 8),
                        Text(
                          'Edit profile',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: Material(
              color: Colors.redAccent.withValues(alpha: 0.10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: Colors.redAccent.withValues(alpha: 0.40),
                ),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: _isLoading ? null : _handleLogout,
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.logout_rounded,
                        size: 18,
                        color: Color(0xFFFCA5A5),
                      ),
                      SizedBox(width: 7),
                      Text(
                        'Logout',
                        style: TextStyle(
                          color: Color(0xFFFCA5A5),
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
  }

  Widget _buildSectionHeader(bool isWatchlist, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 18,
            decoration: BoxDecoration(
              color: isWatchlist ? _heartRose : _cyan,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            isWatchlist ? 'My Watchlist' : 'Continue watching',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: _cyan.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$count',
              style: const TextStyle(
                color: _cyan,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(bool isWatchlist) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
        decoration: BoxDecoration(
          color: _card.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          children: [
            Icon(
              isWatchlist
                  ? Icons.favorite_border_rounded
                  : Icons.history_toggle_off_rounded,
              size: 44,
              color: Colors.white.withValues(alpha: 0.35),
            ),
            const SizedBox(height: 12),
            Text(
              isWatchlist
                  ? 'ඔයා තවම Watchlist එකට movies එකතු කරලා නැහැ.'
                  : 'ඔයා තවම movies කිසිවක් බලලා නැහැ.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _typeChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: _cyan.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: _cyan,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _playPill(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [_blue, _cyan]),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.play_arrow_rounded, size: 15, color: Colors.white),
          const SizedBox(width: 3),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _mediaCard({
    required String posterUrl,
    required String title,
    required String meta,
    required VoidCallback onTap,
    required Widget trailing,
    required String pillLabel,
    Widget? extra,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white10),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: posterUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: posterUrl,
                        width: 64,
                        height: 92,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => _posterPlaceholder(),
                      )
                    : _posterPlaceholder(),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _typeChip(meta),
                    if (extra != null) ...[
                      const SizedBox(height: 8),
                      extra,
                    ],
                    const SizedBox(height: 8),
                    _playPill(pillLabel),
                  ],
                ),
              ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }

  Widget _watchlistCard(WatchlistItem item) {
    return _mediaCard(
      posterUrl: item.posterUrl,
      title: item.title,
      meta: item.year.isNotEmpty
          ? '${item.type.toUpperCase()} • ${item.year}'
          : item.type.toUpperCase(),
      pillLabel: 'Watch now',
      onTap: () => Navigator.pop(context, item),
      trailing: IconButton(
        tooltip: 'Remove',
        style: IconButton.styleFrom(
          backgroundColor: _heartRose.withValues(alpha: 0.14),
        ),
        icon: const Icon(Icons.favorite_rounded, color: _heartRose, size: 20),
        onPressed: () => _removeWatchlistItem(item),
      ),
    );
  }

  Widget _historyCard(WatchHistoryItem item) {
    final progress = (item.durationSeconds > 0)
        ? (item.positionSeconds / item.durationSeconds)
            .clamp(0.04, 1.0)
            .toDouble()
        : 0.0;

    return _mediaCard(
      posterUrl: item.posterUrl,
      title: item.title,
      meta: item.episodeId > 0
          ? '${item.type.toUpperCase()} • EP ${item.episodeId}'
          : item.type.toUpperCase(),
      pillLabel: item.positionSeconds > 0 ? 'Resume' : 'Play',
      onTap: () => Navigator.pop(context, item),
      extra: item.positionSeconds > 0
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.durationSeconds > 0
                      ? '${_formatSeconds(item.positionSeconds)} / ${_formatSeconds(item.durationSeconds)}'
                      : 'Stopped at ${_formatSeconds(item.positionSeconds)}',
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    backgroundColor: Colors.white12,
                    valueColor: const AlwaysStoppedAnimation<Color>(_cyan),
                  ),
                ),
              ],
            )
          : null,
      trailing: IconButton(
        tooltip: 'Remove',
        style: IconButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: 0.06),
        ),
        icon: const Icon(
          Icons.delete_outline_rounded,
          color: Colors.white54,
          size: 20,
        ),
        onPressed: () => _removeHistoryItem(item.id),
      ),
    );
  }

  Widget _posterPlaceholder() {
    return Container(
      width: 64,
      height: 92,
      color: _bg,
      child: const Icon(Icons.movie, color: Colors.white38),
    );
  }

  Widget _buildAuthForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          const Text(
            'AuraCinema',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF38BDF8),
              fontSize: 30,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _isLogin
                ? 'ඔයා බලපු movies සහ Watchlist එක save කරගන්න log වෙන්න.'
                : 'නොමිලේ account එකක් හදලා ඔයාගේ Watchlist සහ History save කරගන්න.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 30),
          if (!_isLogin) ...[
            TextField(
              controller: _nameController,
              style: const TextStyle(color: Colors.white),
              decoration: _inputDecoration('ඔයාගේ නම (Name)', Icons.person),
            ),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            style: const TextStyle(color: Colors.white),
            decoration: _inputDecoration('Email ලිපිනය', Icons.email),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            style: const TextStyle(color: Colors.white),
            decoration: _inputDecoration('Password (අකුරු 6කට වැඩි)', Icons.lock)
                .copyWith(
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword ? Icons.visibility_off : Icons.visibility,
                  color: Colors.white54,
                ),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _isLoading ? null : _handleSubmit,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2563EB),
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: _isLoading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    _isLogin ? 'Sign In' : 'Create Account',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () => setState(() => _isLogin = !_isLogin),
            child: Text(
              _isLogin
                  ? 'Account එකක් නැද්ද? අලුතින් හදන්න (Register)'
                  : 'දැනටමත් account එකක් තියෙනවද? Sign In වෙන්න',
              style: const TextStyle(color: Color(0xFF38BDF8)),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Colors.white60),
      prefixIcon: Icon(icon, color: const Color(0xFF38BDF8)),
      filled: true,
      fillColor: const Color(0xFF131B2E),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
    );
  }
}