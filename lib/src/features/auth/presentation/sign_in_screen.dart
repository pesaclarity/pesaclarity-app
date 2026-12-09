import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routing/app_routes.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import 'sign_in_panel.dart';

/// Sign in later, from Profile.
class SignInScreen extends StatelessWidget {
  const SignInScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Sign in')),
      body: ListView(
        padding: Layout.screenList(context),
        children: [
          Text(
            'An account lets you back up to the Pesa Clarity vault and '
            'restore on a new phone. Your money data stays on this phone.',
            style: theme.textTheme.bodyLarge!.copyWith(color: colors.textMuted),
          ),
          const SizedBox(height: 24),
          SignInPanel(
            onSignedIn: () {
              showNote(context, 'Signed in.');
              context.go(AppRoutes.profile);
            },
          ),
        ],
      ),
    );
  }
}
