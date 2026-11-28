import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pennypilot/src/presentation/providers/backup_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';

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

      setState(() => _isProcessing = true);
      final res = await ref
          .read(backupServiceProvider)
          .restoreFullBackupJson(File(path), clearExisting: choice);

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
              leading: const Icon(Icons.restore_page_outlined),
              title: const Text('Restore Full JSON Backup'),
              subtitle: const Text(
                'Import a saved PennyPilot JSON backup (merge or replace).',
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
