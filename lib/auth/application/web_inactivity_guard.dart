import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/config/supabase_provider.dart';
import 'auth_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/inline_message.dart';

/// Web-only idle logout. Wall-clock checks also cover suspended browser tabs.
class WebInactivityGuard extends ConsumerStatefulWidget {
  const WebInactivityGuard({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<WebInactivityGuard> createState() => _WebInactivityGuardState();
}

class _WebInactivityGuardState extends ConsumerState<WebInactivityGuard>
    with WidgetsBindingObserver {
  Timer? _timer;
  DateTime _last = DateTime.now(), _persisted = DateTime(2000);
  int _minutes = 30;
  String? _user;
  bool _signingOut = false;
  bool _warning = false;
  SharedPreferences? _prefs;
  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      WidgetsBinding.instance.addObserver(this);
      HardwareKeyboard.instance.addHandler(_key);
      _timer = Timer.periodic(const Duration(seconds: 10), (_) => _check());
    }
  }

  bool _key(KeyEvent event) {
    _activity();
    return false;
  }

  Future<void> _configure(String user) async {
    _user = user;
    _last = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || _user != user) return;
    _prefs = prefs;
    final stamp = prefs.getInt('staff_activity_$user');
    if (stamp != null) {
      _last = DateTime.fromMillisecondsSinceEpoch(stamp);
    } else {
      await prefs.setInt('staff_activity_$user', _last.millisecondsSinceEpoch);
    }
    try {
      final value = await ref
          .read(supabaseClientProvider)
          ?.rpc('get_web_inactivity_minutes');
      if (!mounted || _user != user) return;
      _minutes = value is int && value >= 1 && value <= 1440 ? value : 30;
    } catch (_) {
      _minutes = 30;
    }
    _check();
  }

  void _check() {
    if (_user == null || _signingOut) return;
    final warn =
        DateTime.now().difference(_last) >=
        Duration(minutes: _minutes) - const Duration(minutes: 1);
    if (mounted && warn != _warning) setState(() => _warning = warn);
    if (DateTime.now().difference(_last) >= Duration(minutes: _minutes)) {
      _signingOut = true;
      final user = _user;
      _prefs?.remove('staff_activity_$user');
      ref.read(authControllerProvider.notifier).signOut().whenComplete(() {
        if (mounted) _signingOut = false;
      });
    }
  }

  void _activity() {
    if (!kIsWeb || _user == null) return;
    _check();
    if (_signingOut) return;
    _last = DateTime.now();
    if (_warning && mounted) setState(() => _warning = false);
    if (_last.difference(_persisted).inSeconds >= 10) {
      _persisted = _last;
      _prefs?.setInt('staff_activity_$_user', _last.millisecondsSinceEpoch);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (kIsWeb) {
      HardwareKeyboard.instance.removeHandler(_key);
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return widget.child;
    final access = ref.watch(authControllerProvider);
    String? user;
    if (access.status == AccessStatus.ready && access.profile != null) {
      final token = ref
          .read(supabaseClientProvider)
          ?.auth
          .currentSession
          ?.accessToken;
      try {
        final claims =
            jsonDecode(
                  utf8.decode(
                    base64Url.decode(base64Url.normalize(token!.split('.')[1])),
                  ),
                )
                as Map;
        user = '${access.profile!.id}_${claims['session_id']}';
      } catch (_) {
        user = access.profile!.id;
      }
    }
    if (user != _user) {
      if (user == null) {
        if (_user != null) _prefs?.remove('staff_activity_$_user');
        _user = null;
      } else {
        unawaited(_configure(user));
      }
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _activity(),
      onPointerMove: (_) => _activity(),
      onPointerSignal: (_) => _activity(),
      child: Column(
        children: [
          if (_warning && user != null)
            Material(
              color: AppTheme.surfaceCard,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: AppTheme.screenPadding,
                  child: Row(
                    children: [
                      const Expanded(
                        child: InlineMessage(
                          'You will be signed out in one minute due to inactivity.',
                        ),
                      ),
                      TextButton(
                        onPressed: _activity,
                        child: const Text('Stay signed in'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(child: widget.child),
        ],
      ),
    );
  }
}
