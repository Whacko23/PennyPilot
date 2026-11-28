import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/backup_provider.dart';
import 'package:pennypilot/src/presentation/providers/budget_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/privacy_provider.dart';
import 'package:pennypilot/src/presentation/providers/theme_provider.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/backup_service.dart';
import 'package:share_plus/share_plus.dart';

enum _ExportDestination { saveToDevice, shareSheet }

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _isProcessing = false;

  Future<void> _exportBackup({required bool encrypted}) async {
    if (_isProcessing) return;

    String? passphrase;
    if (encrypted) {
      passphrase = await AdaptiveDialog.show<String>(
        context: context,
        builder: (_) => const _PassphraseDialog(isEncrypting: true),
      );
      if (passphrase == null || !mounted) return;
    }

    final dest = await AdaptiveSheet.showActions<_ExportDestination>(
      context: context,
      title: encrypted ? 'Export Encrypted Backup' : 'Export Full Backup',
      message:
          'Includes all transactions, receipt photos, categories, budgets, subscriptions, debt planner, and settings.',
      options: const [
        AdaptiveActionSheetOption<_ExportDestination>(
          value: _ExportDestination.saveToDevice,
          icon: Icons.save_alt_outlined,
          label: 'Save to Device Storage (Files / Downloads)',
          subtitle: 'Pick a local folder directly on this phone—zero cloud',
        ),
        AdaptiveActionSheetOption<_ExportDestination>(
          value: _ExportDestination.shareSheet,
          icon: Icons.share_outlined,
          label: 'Share via System Sheet',
          subtitle: 'Send to external drive, AirDrop, Nearby Share, or Files',
        ),
      ],
    );
    if (dest == null || !mounted) return;

    setState(() => _isProcessing = true);
    try {
      final service = ref.read(backupServiceProvider);
      final bundle = await service.buildBackupFileBytes(passphrase: passphrase);

      if (dest == _ExportDestination.saveToDevice) {
        final savedPath = await FilePicker.platform.saveFile(
          dialogTitle: encrypted
              ? 'Save Encrypted PennyPilot Backup'
              : 'Save PennyPilot Backup',
          fileName: bundle.fileName,
          type: FileType.any,
          bytes: bundle.bytes,
        );
        if (savedPath == null) {
          return;
        }
        if (!(Platform.isAndroid || Platform.isIOS)) {
          await File(savedPath).writeAsBytes(bundle.bytes, flush: true);
        }
        await service.recordLastBackup(
          bundle.preview,
          encrypted: encrypted,
          locationLabel: 'Saved to Files (${bundle.fileName})',
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Saved ${bundle.fileName} (${bundle.preview.summaryLine()})',
              ),
            ),
          );
      } else {
        final tempDir = await getTemporaryDirectory();
        final outFile = File('${tempDir.path}/${bundle.fileName}');
        await outFile.writeAsBytes(bundle.bytes, flush: true);
        await Share.shareXFiles(
          [XFile(outFile.path)],
          text: encrypted
              ? 'PennyPilot Encrypted Backup'
              : 'PennyPilot Full Backup JSON',
        );
        await service.recordLastBackup(
          bundle.preview,
          encrypted: encrypted,
          locationLabel: 'Shared (${bundle.fileName})',
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Exported ${bundle.fileName} (${bundle.preview.summaryLine()})',
              ),
            ),
          );
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Export failed: $e')));
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<({String raw, String? passphrase, BackupPreview preview})?>
  _pickAndInspectBackup() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: true,
      allowMultiple: false,
    );
    if (result == null || result.files.isEmpty || !mounted) return null;
    final picked = result.files.single;

    final List<int> fileBytes;
    if (picked.bytes != null && picked.bytes!.isNotEmpty) {
      fileBytes = picked.bytes!;
    } else if (picked.path != null && picked.path!.isNotEmpty) {
      fileBytes = await File(picked.path!).readAsBytes();
    } else {
      throw const FormatException('Could not read the selected backup file.');
    }

    final raw = utf8.decode(fileBytes);
    String? passphrase;
    if (BackupService.isEncryptedBackupContent(raw)) {
      if (!mounted) return null;
      passphrase = await AdaptiveDialog.show<String>(
        context: context,
        builder: (_) => const _PassphraseDialog(isEncrypting: false),
      );
      if (passphrase == null || !mounted) return null;
    }

    final service = ref.read(backupServiceProvider);
    final preview = await service.inspectBackupContent(
      raw,
      passphrase: passphrase,
    );
    return (raw: raw, passphrase: passphrase, preview: preview);
  }

  Future<void> _verifyBackupFile() async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    try {
      final inspected = await _pickAndInspectBackup();
      if (inspected == null || !mounted) return;
      final p = inspected.preview;
      final dateStr = p.exportedAt != null
          ? DateFormat.yMMMd().add_jm().format(p.exportedAt!.toLocal())
          : 'Unknown date';
      await AdaptiveDialog.show<void>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          title: const Text('Backup Verified'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p.isEncrypted
                    ? 'Decrypted cleanly with your passphrase.'
                    : 'Readable valid PennyPilot backup (v${p.version}).',
              ),
              const SizedBox(height: 10),
              Text('Exported: $dateStr'),
              Text('Transactions: ${p.transactionCount}'),
              Text('Receipt Photos: ${p.receiptPhotoCount}'),
              Text('Subscriptions: ${p.subscriptionCount}'),
              Text('Budgets: ${p.budgetCount}'),
              Text('Accounts & Debts: ${p.accountCount}'),
              Text('Income & Gains: ${p.incomeEntryCount}'),
              Text('Savings Goals: ${p.savingsGoalCount}'),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Verification failed: $e')));
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _restoreJsonBackup() async {
    if (_isProcessing) return;
    try {
      final inspected = await _pickAndInspectBackup();
      if (inspected == null || !mounted) return;

      final p = inspected.preview;
      final dateLabel = p.exportedAt != null
          ? DateFormat.yMMMd().format(p.exportedAt!.toLocal())
          : 'Backup';
      final choice = await AdaptiveSheet.showActions<bool>(
        context: context,
        title: 'Restore Backup ($dateLabel)',
        message:
            'Verified: ${p.summaryLine()}. Merge with existing records or replace all local records?',
        options: const [
          AdaptiveActionSheetOption<bool>(
            value: false,
            icon: Icons.merge_outlined,
            label: 'Merge into Current Data',
            subtitle:
                'Keeps existing entries and adds restored records & photos',
          ),
          AdaptiveActionSheetOption<bool>(
            value: true,
            icon: Icons.delete_sweep_outlined,
            label: 'Replace All Local Data',
            subtitle: 'Clears current entries before restoring backup',
            destructive: true,
          ),
        ],
      );
      if (choice == null || !mounted) return;

      setState(() => _isProcessing = true);
      final res = await ref
          .read(backupServiceProvider)
          .restoreFromString(
            inspected.raw,
            clearExisting: choice,
            passphrase: inspected.passphrase,
          );

      ref.read(productGroupingServiceProvider).reload();
      ref.invalidate(transactionsProvider);
      ref.invalidate(recentTransactionsProvider);
      ref.invalidate(subscriptionsProvider);
      ref.invalidate(subscriptionStatsProvider);
      ref.invalidate(categoriesProvider);
      ref.invalidate(budgetsStreamProvider);
      ref.invalidate(splitsStreamProvider);
      ref.invalidate(safeToSpendProvider);
      ref.invalidate(budgetStatusesProvider);
      ref.invalidate(appStateProvider);
      ref.invalidate(themeModeProvider);
      ref.invalidate(isLocalOnlyModeProvider);
      ref.invalidate(isSensitiveDataMaskedProvider);

      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Restored ${res.transactionsRestored} tx, '
              '${res.receiptPhotosRestored} photo(s), '
              '${res.subscriptionsRestored} subs, '
              '${res.accountsRestored} account(s)',
            ),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Restore failed: $e')));
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fin = FinancialColors.of(context);
    final tokens = AppTokens.of(context);
    final lastInfo = ref.read(backupServiceProvider).getLastBackupInfo();

    return Scaffold(
      appBar: const AdaptiveAppBar(title: 'Backups & Export'),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          if (_isProcessing) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
          ],
          SurfaceCard(
            padding: EdgeInsets.all(tokens.spaceMd),
            borderColor: lastInfo != null ? fin.positive.withAlpha(90) : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  lastInfo != null
                      ? Icons.verified_user_outlined
                      : Icons.info_outline,
                  color: lastInfo != null
                      ? fin.positive
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        lastInfo != null
                            ? 'Last Local Backup'
                            : '100% On-Device Backups',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        lastInfo != null
                            ? '${DateFormat.yMMMd().add_jm().format(lastInfo.exportedAt.toLocal())}'
                                  ' (${lastInfo.encrypted ? "Encrypted" : "JSON"})'
                            : 'Save portable backups (with receipt photos) directly to Files or Downloads on your device. Nothing is uploaded anywhere.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (lastInfo != null && lastInfo.summary.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          '${lastInfo.summary} • ${lastInfo.locationLabel}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: fin.positive,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('Export Passphrase-Encrypted Backup'),
                  subtitle: const Text(
                    'AES-256-GCM encrypted file with receipt photos, budgets, debt planner & categories.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  enabled: !_isProcessing,
                  onTap: _isProcessing
                      ? null
                      : () => _exportBackup(encrypted: true),
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: const Icon(Icons.data_object_outlined),
                  title: const Text('Export Full JSON Backup'),
                  subtitle: const Text(
                    'Portable unencrypted backup including receipt photos & itemized items.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  enabled: !_isProcessing,
                  onTap: _isProcessing
                      ? null
                      : () => _exportBackup(encrypted: false),
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: const Icon(Icons.table_chart_outlined),
                  title: const Text('Export to CSV'),
                  subtitle: const Text('Transactions and itemized line items.'),
                  trailing: const Icon(Icons.chevron_right),
                  enabled: !_isProcessing,
                  onTap: _isProcessing
                      ? null
                      : () async {
                          setState(() => _isProcessing = true);
                          try {
                            await ref.read(backupServiceProvider).exportToCsv();
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('CSV exported successfully'),
                              ),
                            );
                          } catch (e) {
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Export failed: $e')),
                            );
                          } finally {
                            if (mounted) {
                              setState(() => _isProcessing = false);
                            }
                          }
                        },
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: const Icon(Icons.restore_page_outlined),
                  title: const Text('Restore Backup (JSON or Encrypted)'),
                  subtitle: const Text(
                    'Pick a backup file from Files / Downloads to preview and restore.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  enabled: !_isProcessing,
                  onTap: _isProcessing ? null : _restoreJsonBackup,
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: const Icon(Icons.fact_check_outlined),
                  title: const Text('Verify Saved Backup File'),
                  subtitle: const Text(
                    'Test decryption & inspect contents without changing current data.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  enabled: !_isProcessing,
                  onTap: _isProcessing ? null : _verifyBackupFile,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PassphraseDialog extends StatefulWidget {
  final bool isEncrypting;
  const _PassphraseDialog({required this.isEncrypting});

  @override
  State<_PassphraseDialog> createState() => _PassphraseDialogState();
}

class _PassphraseDialogState extends State<_PassphraseDialog> {
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final p = _passCtrl.text.trim();
    if (p.length < 4) {
      setState(() => _error = 'Enter at least 4 characters');
      return;
    }
    if (widget.isEncrypting && p != _confirmCtrl.text.trim()) {
      setState(() => _error = 'Passphrases do not match');
      return;
    }
    Navigator.pop(context, p);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.isEncrypting ? 'Encrypt Backup' : 'Decrypt Backup'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AdaptiveTextField(
            controller: _passCtrl,
            obscureText: _obscure,
            autofocus: true,
            label: 'Passphrase',
            textInputAction: widget.isEncrypting
                ? TextInputAction.next
                : TextInputAction.done,
            onSubmitted: (_) {
              if (!widget.isEncrypting) _submit();
            },
            suffixIcon: IconButton(
              icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
          if (widget.isEncrypting) ...[
            const SizedBox(height: 12),
            AdaptiveTextField(
              controller: _confirmCtrl,
              obscureText: _obscure,
              label: 'Confirm Passphrase',
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.isEncrypting ? 'Continue' : 'Unlock'),
        ),
      ],
    );
  }
}
