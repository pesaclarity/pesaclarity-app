// Settings › App pages in the Ledger design (approved in the Ledger
// artifact): Privacy and its documents, Appearance and Connect messages, for the accessibility check and
// docs/audit/screenshots.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/privacy/privacy_policy.dart';
import 'package:pesaclarity/src/features/look/presentation/look_sheet.dart';
import 'package:pesaclarity/src/features/privacy/application/policy_providers.dart';
import 'package:pesaclarity/src/features/privacy/presentation/policy_screen.dart';
import 'package:pesaclarity/src/features/privacy/presentation/privacy_screen.dart';
import 'package:pesaclarity/src/features/security/data/secure_store.dart';
import 'package:pesaclarity/src/features/sms/presentation/connect_messages_screen.dart';

import '../helpers/fake_app_lock.dart';
import '../helpers/test_app.dart';
import 'harness.dart';

/// The bundled terms, read straight from disk, as bundledPolicy does.
PrivacyPolicy _terms() => PrivacyPolicy.fromAssets(
  metadata: jsonDecode(
    File('assets/policy/terms.json').readAsStringSync(),
  ) as Map<String, Object?>,
  markdown: File('assets/policy/terms.md').readAsStringSync(),
);

Future<void> _page(WidgetTester tester, Widget screen) async {
  final db = openTestDatabase();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        ...appLockOverrides(store: MemorySecureStore()),
        privacyPolicyProvider.overrideWithValue(AsyncData(bundledPolicy())),
        termsProvider.overrideWithValue(AsyncData(_terms())),
      ],
      child: shotApp(screen),
    ),
  );
  await settleFrames(tester);
  await snap(tester);
}

/// An empty page that opens a sheet once it is drawn.
class _Opens extends StatefulWidget {
  const _Opens(this.open);

  final void Function(BuildContext context) open;

  @override
  State<_Opens> createState() => _OpensState();
}

class _OpensState extends State<_Opens> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.open(context));
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

void main() {
  for (final (name, screen) in [
    ('settings-privacy', const PrivacyScreen()),
    ('settings-policy', const PolicyScreen()),
    ('settings-terms', const TermsScreen()),
    ('settings-appearance', const _Opens(showLookSheet)),
    ('settings-connect-messages', const ConnectMessagesScreen()),
    (
      'onboarding-connect-messages',
      const ConnectMessagesScreen(onboarding: true),
    ),
  ]) {
    screenshot(name, (tester) => _page(tester, screen));
  }
}
