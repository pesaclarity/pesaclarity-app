import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../../domain/plan/plan_payment.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../application/document_providers.dart';

/// What the proof controls say (mockups 09 D, 22).
abstract final class ProofText {
  static const takePhoto = 'Take photo';
  static const choose = 'Choose PDF or image';
  static const view = 'View';
  static const remove = 'Remove';
  static const onePerPayment =
      'One file per payment: a new file replaces this one after you confirm.';
  static const kept =
      'Kept on this phone only, encrypted with your money data. Goes into '
      'backups only when you turn backup on.';
  static const removeTitle = 'Remove this proof?';
  static const removeBody =
      'The file is deleted from this phone. The payment stays marked paid; '
      'you can attach another.';
  static const removeConfirm = 'Remove proof';
  static const keep = 'Keep';
  static const noCamera = 'The camera could not open.';
  static String size(int bytes) => bytes < 1024 * 1024
      ? '${(bytes / 1024).ceil()} KB'
      : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  static String kindOf(String mime) => mime == 'application/pdf'
      ? 'PDF'
      : mime.startsWith('image/')
      ? 'Photo'
      : 'Text';
}

/// Picks one photo or PDF as proof, or null when backed out.
Future<ProofFile?> pickProof(
  BuildContext context,
  WidgetRef ref, {
  required bool photo,
}) async {
  final picker = ref.read(documentPickerProvider);
  try {
    final picked = photo
        ? await picker.takePhoto()
        : (await picker.pickDocuments()).firstOrNull;
    if (picked == null) return null;
    return (name: picked.name, mimeType: picked.mimeType, bytes: picked.bytes);
  } on PlatformException {
    if (context.mounted) showNote(context, ProofText.noCamera, problem: true);
    return null;
  }
}

/// "Take photo" and "Choose PDF or image" while nothing is attached; the
/// attached file with View and Remove after (mockup 22 A, B).
class ProofFileField extends ConsumerWidget {
  const ProofFileField({
    required this.file,
    required this.onChanged,
    this.keyPrefix = 'proof',
    super.key,
  });

  final ProofFile? file;
  final ValueChanged<ProofFile?> onChanged;
  final String keyPrefix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PesaColors.of(context);
    final f = file;
    if (f == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton(
            key: Key('$keyPrefix-photo'),
            onPressed: () async {
              final p = await pickProof(context, ref, photo: true);
              if (p != null) onChanged(p);
            },
            child: const Text(ProofText.takePhoto),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: Key('$keyPrefix-choose'),
            onPressed: () async {
              final p = await pickProof(context, ref, photo: false);
              if (p != null) onChanged(p);
            },
            child: const Text(ProofText.choose),
          ),
        ],
      );
    }
    return Column(
      key: Key('$keyPrefix-attached'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.field,
              borderRadius: BorderRadius.circular(8),
            ),
            child: ExcludeSemantics(child: Text(ProofText.kindOf(f.mimeType))),
          ),
          title: Text(f.name),
          subtitle: Text(
            '${ProofText.kindOf(f.mimeType)} · ${ProofText.size(f.bytes.length)}',
          ),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              key: Key('$keyPrefix-view'),
              onPressed: () => showProofViewer(context, f),
              child: Semantics(
                label: '${ProofText.view} ${f.name}',
                excludeSemantics: true,
                child: const Text(ProofText.view),
              ),
            ),
            TextButton(
              key: Key('$keyPrefix-remove'),
              onPressed: () => onChanged(null),
              child: Semantics(
                label: '${ProofText.remove} ${f.name}',
                excludeSemantics: true,
                child: const Text(ProofText.remove),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          ProofText.onePerPayment,
          style: TextStyle(color: colors.textMuted),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.lock_outline, size: 18, color: colors.textMuted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                ProofText.kept,
                style: TextStyle(color: colors.textMuted),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Shows [file] full screen: a photo, a PDF, or a pasted message.
Future<void> showProofViewer(BuildContext context, ProofFile file) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(file.name)),
          body: switch (file.mimeType) {
            'application/pdf' => PdfPreview(
              build: (_) async => file.bytes,
              allowPrinting: false,
              allowSharing: false,
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
            ),
            final m when m.startsWith('image/') => InteractiveViewer(
              child: Center(
                child: Image.memory(
                  file.bytes,
                  semanticLabel: file.name,
                  fit: BoxFit.contain,
                  errorBuilder: (context, _, _) => Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('${file.name} could not be shown.'),
                  ),
                ),
              ),
            ),
            _ => SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SelectableText(
                utf8.decode(file.bytes, allowMalformed: true),
              ),
            ),
          },
        ),
      ),
    );

/// "Remove this proof?" with Remove proof / Keep (mockup 22 C).
Future<bool> confirmRemoveProof(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(ProofText.removeTitle),
        content: const SingleChildScrollView(child: Text(ProofText.removeBody)),
        actions: [
          TextButton(
            key: const Key('proof-keep'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text(ProofText.keep),
          ),
          FilledButton(
            key: const Key('proof-remove-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text(ProofText.removeConfirm),
          ),
        ],
      ),
    ) ??
    false;
