import 'package:app_links/app_links.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/supabase_provider.dart';

abstract class RecoveryLinkSource {
  Stream<Uri> get links;
  Future<Uri?> initialLink();
}

final recoveryLinkSourceProvider = Provider<RecoveryLinkSource>(
  (ref) => ref.watch(supabaseClientProvider) == null
      ? const NoRecoveryLinks()
      : MobileRecoveryLinks(),
);

class MobileRecoveryLinks implements RecoveryLinkSource {
  final _appLinks = AppLinks();
  @override
  Stream<Uri> get links => _appLinks.uriLinkStream;
  @override
  Future<Uri?> initialLink() => _appLinks.getInitialLink();
}

/// Browser callbacks are captured before the splash changes the address bar.
class BrowserRecoveryLinks implements RecoveryLinkSource {
  const BrowserRecoveryLinks(this.uri);
  final Uri uri;
  @override
  Stream<Uri> get links => const Stream.empty();
  @override
  Future<Uri?> initialLink() async => uri;
}

class NoRecoveryLinks implements RecoveryLinkSource {
  const NoRecoveryLinks();
  @override
  Stream<Uri> get links => const Stream.empty();
  @override
  Future<Uri?> initialLink() async => null;
}
