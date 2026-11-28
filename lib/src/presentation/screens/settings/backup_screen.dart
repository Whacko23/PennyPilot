import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pennypilot/src/presentation/providers/backup_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/services/backup_service.dart';

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _isProcessing = false;

  Future<void> _restoreJsonBackup() async {
    if (_isProcessing) return;
    try {
      FilePickerResult? result;
      try {
        result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['json'],
          allowMultiple: false,
        );
      } catch (_) {
        result = await FilePicker.platform.pickFiles(
          type: FileType.any,
          allowMultiple: false,
        );
      }
      final path = result?.files.single.path;
      if (path == null || !mounted) return;

      final choice = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Restore JSON Backup'),
          content: const Text(
            'Merge restored records into your current PennyPilot data, or replace existing local data first?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Merge'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Replace All'),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;

      final file = File(path);
      String? passphrase;
      final content = await file.readAsString();
      if (!mounted) return;
      if (BackupService.isEncryptedBackupContent(content)) {
        passphrase = await showDialog<String>(
          context: context,
          builder: (_) => const _PassphraseDialog(isEncrypting: false),
        );
        if (passphrase == null || !mounted) return;
      }

      setState(() => _isProcessing = true);
      final res = await ref.read(backupServiceProvider).restoreFullBackupJson(
            file,
            clearExisting: choice,
            passphrase: passphrase,
          );

      ref.invalidate(transactionsProvider);
      ref.invalidate(recentTransactionsProvider);
      ref.invalidate(subscriptionsProvider);
      ref.invalidate(subscriptionStatsProvider);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Restored ${res.transactionsRestored} tx, '
            '${res.subscriptionsRestored} subs, '
            '${res.accountsRestored} account(s)',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Restore failed: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Backups'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          Card(
            child: ListTile(
              leading: _isProcessing
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.table_chart),
              title: const Text('Export to CSV'),
              subtitle: const Text('Transactions + itemized receipt items.'),
              enabled: !_isProcessing,
              onTap: _isProcessing
                  ? null
                  : () async {
                      if (!mounted) return;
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
                        debugPrint('Export failed: $e');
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
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.data_object),
              title: const Text('Export Full JSON Backup'),
              subtitle: const Text(
                'Includes itemized items, learned barcodes, budgets, accounts & bank links.',
              ),
              enabled: !_isProcessing,
              onTap: _isProcessing
                  ? null
                  : () async {
                      if (!mounted) return;
                      setState(() => _isProcessing = true);
                      try {
                        await ref
                            .read(backupServiceProvider)
                            .exportFullBackupJson();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Full JSON backup exported'),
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
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.lock_outline),
              title: const Text('Export Passphrase-Encrypted Backup'),
              subtitle: const Text(
                'AES-256-GCM encrypted backup protected by your passphrase.',
              ),
              enabled: !_isProcessing,
              onTap: _isProcessing
                  ? null
                  : () async {
                      final pass = await showDialog<String>(
                        context: context,
                        builder: (_) =>
                            const _PassphraseDialog(isEncrypting: true),
                      );
                      if (pass == null || !mounted) return;
                      setState(() => _isProcessing = true);
                      try {
                        await ref
                            .read(backupServiceProvider)
                            .exportEncryptedBackupJson(passphrase: pass);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Encrypted backup exported'),
                          ),
                        );
                      } catch (e) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Encrypted export failed: $e')),
                        );
                      } finally {
                        if (mounted) {
                          setState(() => _isProcessing = false);
                        }
                      }
                    },
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.restore_page_outlined),
              title: const Text('Restore Backup (JSON or Encrypted)'),
              subtitle: const Text(
                'Import a plain or encrypted PennyPilot backup (merge or replace).',
              ),
              enabled: !_isProcessing,
              onTap: _isProcessing ? null : _restoreJsonBackup,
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
      title: Text(
        widget.isEncrypting ? 'Encrypt Backup' : 'Decrypt Backup',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _passCtrl,
            obscureText: _obscure,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Passphrase',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          if (widget.isEncrypting) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _confirmCtrl,
              obscureText: _obscure,
              decoration: const InputDecoration(
                labelText: 'Confirm Passphrase',
                border: OutlineInputBorder(),
              ),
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
          child: Text(widget.isEncrypting ? 'Encrypt & Export' : 'Unlock'),
        ),
      ],
    );
  }
}
