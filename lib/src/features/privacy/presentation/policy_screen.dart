import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/privacy/privacy_policy.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/brand_tokens.dart';
import '../../../theme/pesa_colors.dart';
import '../application/policy_providers.dart';
import 'privacy_widgets.dart';

/// The full privacy policy bundled with the app, with its version and date.
class PolicyScreen extends ConsumerWidget {
  const PolicyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final policy = ref.watch(privacyPolicyProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy policy')),
      body: switch (policy) {
        AsyncData(:final value) => PolicyText(
          policy: value,
          footer: FilledButton.icon(
            onPressed: () => emailPolicyCopy(context, ref),
            icon: const Icon(Icons.mail_outline),
            label: const Text('Email me a copy'),
          ),
        ),
        AsyncError() => ErrorView(
          'The privacy policy could not load.',
          onRetry: () => ref.invalidate(privacyPolicyProvider),
        ),
        _ => const LoadingView(),
      },
    );
  }
}

/// The terms bundled with the app, laid out like the privacy policy.
class TermsScreen extends ConsumerWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final terms = ref.watch(termsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Terms')),
      body: switch (terms) {
        AsyncData(:final value) => PolicyText(policy: value),
        AsyncError() => ErrorView(
          'The terms could not load.',
          onRetry: () => ref.invalidate(termsProvider),
        ),
        _ => const LoadingView(),
      },
    );
  }
}

/// The policy's blocks laid out for reading.
class PolicyText extends StatelessWidget {
  const PolicyText({required this.policy, this.footer, super.key});

  final PrivacyPolicy policy;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = PesaColors.of(context).textMuted;
    final body = theme.textTheme.bodyLarge!.copyWith(height: 1.5);

    Widget block(PolicyBlock block) => switch (block.type) {
      PolicyBlockType.heading => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 4),
        child: Semantics(
          header: true,
          child: Text(
            block.text,
            style: theme.textTheme.titleMedium!.copyWith(
              fontFamily: BrandTokens.displayFont,
              fontWeight: FontWeight.w600,
              fontSize: 18,
            ),
          ),
        ),
      ),
      PolicyBlockType.paragraph => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          _breakable(block.text),
          semanticsLabel: block.text,
          style: body,
        ),
      ),
      PolicyBlockType.term => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(
          block.text,
          style: body.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      PolicyBlockType.bullet => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(
                top: 10,
                end: 10,
                start: 4,
              ),
              child: Icon(Icons.circle, size: 6, color: muted),
            ),
            Expanded(
              child: Text(
                _breakable(block.text),
                semanticsLabel: block.text,
                style: body,
              ),
            ),
          ],
        ),
      ),
    };

    return ListView(
      padding: ledgerList(context, top: 0),
      children: [
        // The app bar names the document (its title is the same); its
        // version and date lead.
        Padding(
          padding: const EdgeInsets.fromLTRB(ledgerGutter, 16, ledgerGutter, 4),
          child: Text(
            policy.versionLine,
            style: theme.textTheme.bodyMedium!.copyWith(color: muted),
          ),
        ),
        const SizedBox(height: 8),
        const LedgerHair(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (final b in policy.blocks) block(b)],
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ledgerGutter,
              24,
              ledgerGutter,
              0,
            ),
            child: footer,
          ),
      ],
    );
  }
}

/// [text] with a line break allowed after each e-mail address's "@" and
/// before its dots, so an address too long for a line at large text breaks
/// there and not inside a word.
String _breakable(String text) => text.replaceAllMapped(
  RegExp(r'[\w.+-]+@[\w-]+(\.[\w-]+)+'),
  (m) => m[0]!.replaceAll('@', '@\u200B').replaceAll('.', '\u200B.'),
);

/// Shows the full policy over the current screen.
Future<void> showPolicy(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push<void>(MaterialPageRoute(builder: (_) => const PolicyScreen()));
