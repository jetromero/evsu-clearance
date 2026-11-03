import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Push is optional: permission denial or a Firebase outage must never prevent
/// sign-in, submission, or status checks. Email remains available on the server.
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  bool _ready = false;
  bool _signingOut = false;
  Future<String?>? _tokenRequest;
  String? _token;
  SupabaseClient? _client;
  String? _studentId, _birthdate;
  String? _savedStudentRegistration;
  final _messages = StreamController<String>.broadcast();
  final _opens = StreamController<String>.broadcast();
  Stream<String> get messages => _messages.stream;
  Stream<String> get opens => _opens.stream;
  String? initialKind;

  Future<void> initialize(SupabaseClient? client) async {
    _client = client;
    if (kIsWeb ||
        ![
          TargetPlatform.android,
          TargetPlatform.iOS,
        ].contains(defaultTargetPlatform)) {
      return;
    }
    try {
      // Native google-services.json / GoogleService-Info.plist come from the
      // school's Firebase project. No service account key belongs in the app.
      await Firebase.initializeApp().timeout(const Duration(seconds: 8));
      _ready = true;
      FirebaseMessaging.instance.onTokenRefresh.listen((token) {
        final old = _token;
        _token = token;
        unawaited(_saveToken(token, oldToken: old));
      }, onError: (Object _) {});
      FirebaseMessaging.onMessage.listen((message) {
        final title = message.notification?.title;
        if (title != null) _messages.add(title);
      });
      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        final kind = message.data['kind'];
        if (kind is String) _opens.add(kind);
      });
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      initialKind = initial?.data['kind'] as String?;
      // Foreground messages use the app's centrally themed floating snackbar.
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
            alert: false,
            badge: false,
            sound: false,
          );
    } catch (_) {
      // Firebase is not configured yet, unsupported, or temporarily unavailable.
    }
  }

  Future<String?> requestToken() {
    // Permission dialogs can resume the app; share the in-flight request.
    return _tokenRequest ??= _requestToken().whenComplete(
      () => _tokenRequest = null,
    );
  }

  Future<String?> _requestToken() async {
    if (!_ready) return null;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        return null;
      }
      // Apple requires its APNs token before an FCM token can be requested.
      if (defaultTargetPlatform == TargetPlatform.iOS &&
          await FirebaseMessaging.instance.getAPNSToken() == null) {
        return null;
      }
      _token = await FirebaseMessaging.instance.getToken().timeout(
        const Duration(seconds: 8),
      );
      return _token;
    } catch (_) {
      return null;
    }
  }

  Future<void> registerStaff({bool newLogin = false}) async {
    if (newLogin) _signingOut = false;
    if (_signingOut) return;
    clearStudentCredentials();
    if (_client?.auth.currentUser == null) return;
    final token = await requestToken();
    if (token != null) await _saveToken(token);
  }

  /// Remember lookup credentials only in memory, to refresh this device's token.
  Future<void> rememberStudent(String studentId, String birthdate) async {
    _signingOut = false;
    _studentId = studentId;
    _birthdate = birthdate;
    final token = await requestToken();
    if (token != null) await _saveToken(token);
  }

  /// Closing a student screen on a shared phone must clear lookup credentials.
  /// The saved device token still receives updates; no credentials are persisted.
  void clearStudentCredentials() {
    _studentId = null;
    _birthdate = null;
    _savedStudentRegistration = null;
  }

  Future<void> _saveToken(String token, {String? oldToken}) async {
    final client = _client;
    if (client == null || _signingOut) return;
    try {
      if (_studentId != null && _birthdate != null) {
        final registration = '$_studentId:$_birthdate:$token';
        if (_savedStudentRegistration == registration) return;
        await client
            .rpc(
              'update_student_push_token',
              params: {
                'p_student_id': _studentId,
                'p_birthdate': _birthdate,
                'p_token': token,
              },
            )
            .timeout(const Duration(seconds: 8));
        if (registration == '$_studentId:$_birthdate:$token') {
          // Repeated status checks need no extra token RPC. This also avoids
          // spending the student's lookup allowance on an unchanged token.
          _savedStudentRegistration = registration;
        }
      } else if (client.auth.currentUser != null) {
        await client
            .rpc(
              'register_staff_push_token',
              params: {'p_token': token, 'p_old_token': oldToken},
            )
            .timeout(const Duration(seconds: 8));
      }
    } catch (_) {
      // Retry on the next login/app resume/status check. Never log tokens or IDs.
    }
  }

  Future<void> refreshRegistration() async {
    if (_studentId != null && _birthdate != null) {
      await rememberStudent(_studentId!, _birthdate!);
    } else if (_client?.auth.currentUser != null) {
      await registerStaff();
    }
  }

  /// Unregister while the staff JWT is still valid, before Supabase sign-out.
  Future<void> unregisterStaff() async {
    _signingOut = true;
    final token = _token;
    clearStudentCredentials();
    try {
      if (token != null) {
        await _client
            ?.rpc('unregister_staff_push_token', params: {'p_token': token})
            .timeout(const Duration(seconds: 5));
      }
    } catch (_) {
      // Invalidate the FCM token too, including if server unregister failed.
    }
    try {
      if (_ready) {
        await FirebaseMessaging.instance.deleteToken().timeout(
          const Duration(seconds: 5),
        );
      }
    } catch (_) {
      // An offline device may need to reconnect before FCM removes its token.
    }
    _token = null;
  }
}
