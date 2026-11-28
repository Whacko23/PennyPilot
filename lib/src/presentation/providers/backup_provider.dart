import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:pennypilot/src/services/backup_service.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/theme_provider.dart';

part 'backup_provider.g.dart';

@riverpod
BackupService backupService(BackupServiceRef ref) {
  final db = ref.watch(appDatabaseProvider);
  final isar = ref.watch(isarProvider);
  final barcodeService = ref.watch(barcodeProductServiceProvider);
  final reconciliationService = ref.watch(transactionReconciliationServiceProvider);
  final prefs = ref.watch(sharedPreferencesProvider);
  final accountsDebtService = ref.watch(accountsDebtServiceProvider);
  return BackupService(
    db,
    isar,
    barcodeService,
    reconciliationService,
    prefs,
    accountsDebtService,
  );
}
