import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/backup/backup.dart';
import '../../../core/time/clock.dart';
import '../../../domain/backup/backup_entry.dart';
import '../../../domain/backup/backup_settings.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/brand_tokens.dart';
import '../../../theme/pesa_colors.dart';
import '../application/backup_actions.dart';
import '../application/backup_providers.dart';

/// Minimum passphrase length for new backups.
const minPassphraseLength = 8;

/// Where the setup screen writes the recovery key PDF before saving it.
final recoveryKeyScratchDirectoryProvider = Provider<Future<Directory>>(
  (ref) async =>
      Directory(p.join((await getTemporaryDirectory()).path, 'recovery-key'))
          .create(recursive: true),
);

/// Two steps: choose a passphrase, then save the recovery key shown once.
class BackupSetupScreen extends ConsumerStatefulWidget {
  const BackupSetupScreen({super.key});

  @override
  ConsumerState<BackupSetupScreen> createState() => _BackupSetupScreenState();
}

class _BackupSetupScreenState extends ConsumerState<BackupSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passphrase = TextEditingController();
  final _confirm = TextEditingController();
  RecoveryKey? _recoveryKey;
  bool _obscure = true;
  bool _kept = false;
  bool _saving = false;

  @override
  void dispose() {
    _passphrase.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _continue() {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _recoveryKey = RecoveryKey.generate());
  }

  Future<void> _finish() async {
    setState(() => _saving = true);
    await ref
        .read(backupControllerProvider.notifier)
        .completeSetup(
          BackupSecrets(
            passphrase: _passphrase.text,
            recoveryKey: _recoveryKey!,
          ),
        );
    if (!mounted) return;
    context.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final key = _recoveryKey;
    return Scaffold(
      appBar: AppBar(
        title: Text(key == null ? 'Set up backups' : 'Your recovery key'),
      ),
      body: SafeArea(
        child: key == null ? _passphraseStep(context) : _keyStep(context, key),
      ),
    );
  }

  Widget _passphraseStep(BuildContext context) => Form(
    key: _formKey,
    child: LedgerPageList(
      top: 0,
      children: [
        const LedgerSteps(count: 2, at: 0),
        const LedgerNote(
          'Every backup is locked with this passphrase on your phone before '
          'it goes anywhere. Choose one you will remember; you need it to '
          'restore.',
          lead: true,
        ),
        _Gutter(
          LabeledField(
            label: 'Passphrase',
            child: TextFormField(
              controller: _passphrase,
              obscureText: _obscure,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                helperText:
                    'At least $minPassphraseLength characters. '
                    'A short sentence works well.',
                suffixIcon: IconButton(
                  tooltip: _obscure ? 'Show passphrase' : 'Hide passphrase',
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              validator: (value) => (value ?? '').length < minPassphraseLength
                  ? 'Use at least $minPassphraseLength characters.'
                  : null,
            ),
          ),
        ),
        const SizedBox(height: 12),
        _Gutter(
          LabeledField(
            label: 'Type it again',
            child: TextFormField(
              controller: _confirm,
              obscureText: _obscure,
              autocorrect: false,
              enableSuggestions: false,
              validator: (value) => value != _passphrase.text
                  ? 'The two passphrases differ.'
                  : null,
              onFieldSubmitted: (_) => _continue(),
            ),
          ),
        ),
        LedgerActions(
          top: 24,
          children: [
            FilledButton(onPressed: _continue, child: const Text('Continue')),
          ],
        ),
      ],
    ),
  );

  Widget _keyStep(BuildContext context, RecoveryKey key) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final groups = key.toDisplayString().split('-');
    return LedgerPageList(
      top: 0,
      children: [
        const LedgerSteps(count: 2, at: 1),
        const LedgerNote(
          'This key opens your backups if you forget your passphrase. It is '
          'shown only now, so save or print it before you finish.',
          lead: true,
        ),
        _Gutter(
          // The key on its own, ringed by a dashed line, not in a card.
          CustomPaint(
            painter: _DashedRing(colors.border),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
              child: SelectableText(
                [
                  for (var i = 0; i < groups.length; i += 2)
                    groups.skip(i).take(2).join('  '),
                ].join('\n'),
                key: const Key('recovery-key-text'),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium!.copyWith(
                  fontFamily: 'monospace',
                  fontFamilyFallback: const ['Courier', BrandTokens.bodyFont],
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.5,
                  height: 1.7,
                ),
              ),
            ),
          ),
        ),
        LedgerChips(
          children: [
            LedgerChip(
              icon: Icons.file_download_outlined,
              label: 'Save as PDF',
              onPressed: () => _savePdf(key),
            ),
            LedgerChip(
              icon: Icons.print_outlined,
              label: 'Print',
              onPressed: () => _print(key),
            ),
            LedgerChip(
              icon: Icons.ios_share,
              label: 'Share as text',
              onPressed: () => _shareText(key),
            ),
          ],
        ),
        const SizedBox(height: 12),
        CheckboxListTile(
          value: _kept,
          onChanged: (value) => setState(() => _kept = value ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('I have saved my recovery key somewhere safe'),
        ),
        LedgerActions(
          top: 8,
          children: [
            FilledButton(
              onPressed: _kept && !_saving ? _finish : null,
              child: const Text('Finish'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _savePdf(RecoveryKey key) =>
      _guard('The PDF was not saved. Try again.', () async {
        final now = ref.read(clockProvider)();
        final bytes = await recoveryKeyPdfBytes(key, now);
        final dir = await ref.read(recoveryKeyScratchDirectoryProvider);
        final file = File(p.join(dir.path, 'recovery-key.pdf'));
        await file.writeAsBytes(bytes, flush: true);
        try {
          final saved = await ref
              .read(documentStorageProvider)
              .saveAs(
                file,
                'Pesa Clarity recovery key.pdf',
                mimeType: 'application/pdf',
              );
          if (saved) _tell('Recovery key saved.');
        } finally {
          await file.delete();
        }
      });

  Future<void> _print(RecoveryKey key) =>
      _guard('The key was not printed. Try again.', () async {
        final bytes = await recoveryKeyPdfBytes(key, ref.read(clockProvider)());
        await ref
            .read(documentPrinterProvider)
            .printPdf(bytes, name: 'Pesa Clarity recovery key');
      });

  Future<void> _shareText(RecoveryKey key) => _guard(
    'The key was not shared. Try again.',
    () => ref
        .read(fileSharerProvider)
        .shareText(
          recoveryKeyShareText(key, ref.read(clockProvider)()),
          subject: 'Pesa Clarity recovery key',
        ),
  );

  /// Runs [action], saying [failed] if it stops.
  Future<void> _guard(String failed, Future<void> Function() action) async {
    try {
      await action();
    } on BackupLocationException catch (e) {
      // Being offline is no fault: trying again online works.
      _tell(e.message, problem: !e.offline);
    } on Exception {
      _tell(failed, problem: true);
    }
  }

  void _tell(String message, {bool problem = false}) {
    if (mounted) showNote(context, message, problem: problem);
  }
}

/// A field in the gutter.
class _Gutter extends StatelessWidget {
  const _Gutter(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
    child: child,
  );
}

/// A dashed rounded ring around the recovery key.
class _DashedRing extends CustomPainter {
  const _DashedRing(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final ring = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)),
      );
    for (final metric in ring.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRing old) => old.color != color;
}
