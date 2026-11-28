import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/data/models/subscription_model.dart';
import 'package:pennypilot/src/data/models/transaction_model.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/accounts_debt_service.dart';
import 'package:pennypilot/src/services/bank_statement_service.dart';
import 'package:pennypilot/src/services/subscription_intelligence_service.dart';

class BankStatementImportScreen extends ConsumerStatefulWidget {
  const BankStatementImportScreen({super.key});

  @override
  ConsumerState<BankStatementImportScreen> createState() =>
      _BankStatementImportScreenState();
}

class _BankStatementImportScreenState
    extends ConsumerState<BankStatementImportScreen> {
  BankStatementParseResult? _parsed;
  bool _isAnalyzing = false;
  bool _isImporting = false;
  String? _statusMessage;
  String? _errorMessage;
  String _entryFilter = 'all'; // 'all', 'expenses', 'subscriptions', 'income'

  bool _syncAccountOnImport = false;
  String? _selectedAccountId; // null = create new account if _syncAccountOnImport
  final TextEditingController _ownerCtrl = TextEditingController(text: 'Me');
  final TextEditingController _acctNameCtrl = TextEditingController();
  final TextEditingController _acctBalCtrl = TextEditingController();
  final TextEditingController _acctAprCtrl = TextEditingController();
  FinancialAccountType _acctType = FinancialAccountType.checking;

  @override
  void dispose() {
    _ownerCtrl.dispose();
    _acctNameCtrl.dispose();
    _acctBalCtrl.dispose();
    _acctAprCtrl.dispose();
    super.dispose();
  }

  void _prefillAccountLinkFromParsed(BankStatementParseResult res) {
    final meta = res.statementMetadata;
    final accountsService = ref.read(accountsDebtServiceProvider);
    final label = meta?.accountLabel ??
        res.sourceName.replaceAll(RegExp(r'\.[^.]+$'), '');
    final matched = accountsService.findBestMatch(query: label);

    _selectedAccountId = matched?.id;
    if (matched != null) {
      _ownerCtrl.text = matched.ownerName;
      _acctNameCtrl.text = matched.accountName;
      _acctType = matched.type;
    } else {
      _ownerCtrl.text = 'Me';
      _acctNameCtrl.text = label;
      _acctType = meta?.suggestedAccountType ?? FinancialAccountType.checking;
    }

    if (meta?.endingBalance != null) {
      _acctBalCtrl.text = meta!.endingBalance!.toStringAsFixed(2);
    } else if (matched != null) {
      _acctBalCtrl.text = matched.balance.toStringAsFixed(2);
    } else {
      _acctBalCtrl.clear();
    }

    if (meta?.aprPercent != null) {
      _acctAprCtrl.text = meta!.aprPercent!.toStringAsFixed(2);
    } else if (matched != null && matched.aprPercent > 0) {
      _acctAprCtrl.text = matched.aprPercent.toStringAsFixed(2);
    } else {
      _acctAprCtrl.clear();
    }

    _syncAccountOnImport =
        meta?.endingBalance != null || meta?.aprPercent != null;
  }

  Future<void> _pickStatementFile() async {
    try {
      FilePickerResult? result;
      try {
        result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['csv', 'tsv', 'txt', 'pdf', 'png', 'jpg', 'jpeg'],
          allowMultiple: false,
        );
      } catch (_) {
        result = await FilePicker.platform.pickFiles(
          type: FileType.any,
          allowMultiple: false,
        );
      }

      final path = result?.files.single.path;
      if (path == null) return;

      await _analyzeFile(File(path));
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Failed to select file: $e');
      }
    }
  }

  Future<void> _pickStatementImage() async {
    try {
      final picker = ImagePicker();
      final image = await picker.pickImage(source: ImageSource.gallery);
      if (image == null) return;
      await _analyzeFile(File(image.path));
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Failed to pick statement image: $e');
      }
    }
  }

  Future<void> _pasteStatementText() async {
    final submitted = await AdaptiveDialog.show<String>(
      context: context,
      builder: (_) => const _PasteStatementDialog(),
    );

    if (submitted == null || submitted.trim().isEmpty) return;

    setState(() {
      _isAnalyzing = true;
      _errorMessage = null;
      _statusMessage = 'Analyzing statement text...';
    });

    try {
      final service = ref.read(bankStatementServiceProvider);
      final currency = ref.read(appStateProvider).currencyCode;
      final isDelimited = submitted.contains(',') ||
          submitted.contains(';') ||
          submitted.contains('\t');
      final res = isDelimited
          ? await service.parseCsvText(
              submitted,
              sourceName: 'Pasted Statement',
              defaultCurrency: currency,
            )
          : await service.parseStatementText(
              submitted,
              sourceName: 'Pasted Statement',
              defaultCurrency: currency,
            );
      if (mounted) {
        setState(() {
          _parsed = res;
          _prefillAccountLinkFromParsed(res);
          if (res.warnings.isNotEmpty) {
            _errorMessage = res.warnings.first;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Failed to parse statement text: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isAnalyzing = false;
          _statusMessage = null;
        });
      }
    }
  }

  Future<void> _analyzeFile(File file) async {
    setState(() {
      _isAnalyzing = true;
      _errorMessage = null;
      _statusMessage = file.path.toLowerCase().endsWith('.pdf')
          ? 'Reading PDF statement pages via ML Kit OCR...'
          : 'Analyzing bank statement & detecting subscriptions...';
    });

    try {
      final service = ref.read(bankStatementServiceProvider);
      final currency = ref.read(appStateProvider).currencyCode;
      final result = await service.importFile(
        file,
        defaultCurrency: currency,
      );
      if (mounted) {
        setState(() {
          _parsed = result;
          _entryFilter = 'all';
          _prefillAccountLinkFromParsed(result);
          if (result.warnings.isNotEmpty) {
            _errorMessage = result.warnings.first;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Could not analyze statement: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isAnalyzing = false;
          _statusMessage = null;
        });
      }
    }
  }

  Future<void> _recomputeSummary() async {
    final parsed = _parsed;
    if (parsed == null) return;
    final updated =
        await ref.read(bankStatementServiceProvider).recomputePreview(parsed);
    if (mounted) {
      setState(() => _parsed = updated);
    }
  }

  Future<void> _commitImport() async {
    final parsed = _parsed;
    if (parsed == null || _isImporting) return;

    final selectedCount = parsed.entries.where((e) => e.selected).length;
    final selectedSubs =
        parsed.detectedSubscriptions.where((s) => s.selected).length;
    if (selectedCount == 0 && selectedSubs == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one row to import.')),
      );
      return;
    }

    setState(() => _isImporting = true);
    try {
      final summary =
          await ref.read(bankStatementServiceProvider).commitImport(parsed);

      var accountUpdatedText = '';
      if (_syncAccountOnImport) {
        final bal =
            double.tryParse(_acctBalCtrl.text.trim().replaceAll(',', ''));
        final apr =
            double.tryParse(_acctAprCtrl.text.trim().replaceAll(',', '')) ?? 0.0;
        if (bal != null && bal >= 0) {
          final acctService = ref.read(accountsDebtServiceProvider);
          final saved = await acctService.upsertAccount(
            id: _selectedAccountId,
            ownerName:
                _ownerCtrl.text.trim().isEmpty ? 'Me' : _ownerCtrl.text.trim(),
            accountName: _acctNameCtrl.text.trim().isEmpty
                ? _acctType.label
                : _acctNameCtrl.text.trim(),
            type: _acctType,
            balance: bal,
            aprPercent: _acctType.isDebt ? apr : 0.0,
            minMonthlyPayment: parsed.statementMetadata?.minimumPayment,
            creditLimit: parsed.statementMetadata?.creditLimit,
          );
          accountUpdatedText = ' • Updated ${saved.displayLabel}';
        }
      }

      ref.invalidate(subscriptionsProvider);
      ref.invalidate(subscriptionStatsProvider);

      if (!mounted) return;
      final symbol =
          CurrencyInfo.getSymbol(ref.read(appStateProvider).currencyCode);
      final linkedText = summary.linkedTransactions > 0
          ? ', linked ${summary.linkedTransactions} to existing receipts'
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${summary.importedTransactions} transaction(s)$linkedText '
            '(${summary.savedSubscriptions} subscription(s) • '
            '$symbol${summary.monthlySubscriptionTotal.toStringAsFixed(2)}/mo)'
            '$accountUpdatedText',
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currencyCode = ref.watch(appStateProvider).currencyCode;
    final symbol = CurrencyInfo.getSymbol(currencyCode);
    final format = NumberFormat.currency(symbol: symbol, decimalDigits: 2);
    final parsed = _parsed;

    final selectedTxCount =
        parsed?.entries.where((e) => e.selected).length ?? 0;
    final selectedSubCount =
        parsed?.detectedSubscriptions.where((s) => s.selected).length ?? 0;

    return AdaptiveScaffold(
      appBar: const AdaptiveAppBar(
        title: 'Import Bank Statement',
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildSourcePickerCard(theme),
                if (_isAnalyzing) ...[
                  const SizedBox(height: 20),
                  SurfaceCard(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: [
                        const CircularProgressIndicator.adaptive(strokeWidth: 3),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            _statusMessage ?? 'Analyzing statement...',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_errorMessage != null && !_isAnalyzing) ...[
                  const SizedBox(height: 16),
                  SurfaceCard(
                    backgroundColor:
                        theme.colorScheme.errorContainer.withValues(alpha: 0.4),
                    borderColor: theme.colorScheme.error.withValues(alpha: 0.25),
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline,
                            color: theme.colorScheme.error),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (parsed == null && !_isAnalyzing) ...[
                  const SizedBox(height: 16),
                  _buildSavedOverviewSection(theme, format),
                ],
                if (parsed != null && parsed.entries.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _buildSourceBanner(theme, parsed),
                  const SizedBox(height: 16),
                  _buildAccountLinkCard(theme, parsed, symbol),
                  const SizedBox(height: 16),
                  _buildKpiSummary(theme, parsed, format),
                  const SizedBox(height: 20),
                  _buildMonthlyExpenditureSection(theme, parsed, format),
                  const SizedBox(height: 20),
                  _buildSubscriptionsSection(theme, parsed, format),
                  const SizedBox(height: 20),
                  _buildTransactionsSection(theme, parsed, format),
                  const SizedBox(height: 24),
                ],
              ],
            ),
          ),
          if (parsed != null && parsed.entries.isNotEmpty)
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  border: Border(
                    top: BorderSide(
                      color:
                          theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _isImporting ? null : _commitImport,
                    icon: _isImporting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_circle_outline),
                    label: Text(
                      _isImporting
                          ? 'Importing...'
                          : 'Import $selectedTxCount Transaction(s) & $selectedSubCount Sub(s)',
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSourcePickerCard(ThemeData theme) {
    return ShadcnCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Icon(
                  Icons.account_balance,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Import Bank or Card Statement',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Analyze monthly expenditure and detect recurring monthly subscriptions locally.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: _isAnalyzing ? null : _pickStatementFile,
                icon: const Icon(Icons.upload_file),
                label: const Text('Select CSV / PDF File'),
              ),
              OutlinedButton.icon(
                onPressed: _isAnalyzing ? null : _pickStatementImage,
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Screenshot / Photo'),
              ),
              TextButton.icon(
                onPressed: _isAnalyzing ? null : _pasteStatementText,
                icon: const Icon(Icons.content_paste),
                label: const Text('Paste Text / CSV'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Shows current saved monthly expenditure & subscriptions in PennyPilot before importing a new file.
  Widget _buildSavedOverviewSection(ThemeData theme, NumberFormat format) {
    final txAsync = ref.watch(transactionsProvider);
    final subsAsync = ref.watch(subscriptionsProvider);

    final transactions = txAsync.valueOrNull ?? [];
    final subs = subsAsync.valueOrNull ?? [];

    if (transactions.isEmpty && subs.isEmpty) {
      return ShadcnCard(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(Icons.analytics_outlined,
                size: 40, color: theme.colorScheme.primary),
            const SizedBox(height: 12),
            Text(
              'Supported Statements',
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              '• Bank / credit-card CSV exports (Chase, Amex, Capital One, Revolut, N26, etc.)\n'
              '• PDF bank statements (scanned on-device with ML Kit OCR)\n'
              '• Banking app screenshots or pasted CSV text',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
        ),
      );
    }

    final monthlyBuckets = <DateTime, double>{};
    for (final t in transactions) {
      if (t.kind != TransactionKind.expense) continue;
      final m = DateTime(t.date.year, t.date.month, 1);
      monthlyBuckets[m] = (monthlyBuckets[m] ?? 0.0) + t.amount;
    }
    final sortedMonths = monthlyBuckets.keys.toList()
      ..sort((a, b) => b.compareTo(a));

    final monthlySubsTotal = subs
        .where((s) => s.lifecycleState == SubscriptionLifecycleState.active)
        .fold<double>(
            0.0,
            (sum, s) =>
                sum +
                SubscriptionIntelligenceService.convertToMonthly(
                    s.amount, s.frequency));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Current Saved Summary',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: ShadcnCard(
                title: 'Monthly Subs',
                subtitle: '${subs.length} tracked',
                child: Text(
                  '${format.format(monthlySubsTotal)}/mo',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ShadcnCard(
                title: 'Saved Months',
                subtitle: '${transactions.length} entries',
                child: Text(
                  sortedMonths.isNotEmpty
                      ? format.format(monthlyBuckets[sortedMonths.first] ?? 0.0)
                      : format.format(0.0),
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
        if (sortedMonths.isNotEmpty) ...[
          const SizedBox(height: 12),
          ShadcnCard(
            title: 'Monthly Expenditure',
            child: Column(
              children: sortedMonths.take(6).map((m) {
                final val = monthlyBuckets[m] ?? 0.0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(DateFormat.yMMM().format(m)),
                      Text(
                        format.format(val),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              context.go('/subscriptions');
            },
            icon: const Icon(Icons.subscriptions_outlined),
            label: const Text('Open Subscriptions Tab'),
          ),
        ),
      ],
    );
  }

  Widget _buildSourceBanner(ThemeData theme, BankStatementParseResult parsed) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Chip(
          avatar: const Icon(Icons.description_outlined, size: 16),
          label: Text(parsed.sourceFormat),
          visualDensity: VisualDensity.compact,
        ),
        Chip(
          avatar: const Icon(Icons.receipt_long, size: 16),
          label: Text('${parsed.entries.length} rows'),
          visualDensity: VisualDensity.compact,
        ),
        if (parsed.duplicateCount > 0)
          Chip(
            avatar: const Icon(Icons.filter_none, size: 16),
            label: Text('${parsed.duplicateCount} duplicates skipped'),
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }

  Widget _buildAccountLinkCard(
    ThemeData theme,
    BankStatementParseResult parsed,
    String symbol,
  ) {
    final accounts = ref.watch(accountsDebtServiceProvider).getAccounts();
    final meta = parsed.statementMetadata;

    return ShadcnCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AdaptiveSwitchTile(
            contentPadding: EdgeInsets.zero,
            title: 'Link & Update Account / Debt Profile',
            subtitle: meta?.endingBalance != null
                ? 'Detected balance $symbol${meta!.endingBalance!.toStringAsFixed(2)}'
                    '${meta.aprPercent != null ? ' • ${meta.aprPercent!.toStringAsFixed(2)}% APR' : ''}'
                : 'Assign statement to a person & account balance',
            value: _syncAccountOnImport,
            onChanged: (v) => setState(() => _syncAccountOnImport = v),
          ),
          if (_syncAccountOnImport) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              initialValue: _selectedAccountId != null &&
                      accounts.any((a) => a.id == _selectedAccountId)
                  ? _selectedAccountId
                  : null,
              decoration: const InputDecoration(
                labelText: 'Target Account',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('+ Create new account'),
                ),
                ...accounts.map((a) => DropdownMenuItem<String?>(
                      value: a.id,
                      child: Text('${a.displayLabel} (${a.type.label})'),
                    )),
              ],
              onChanged: (id) {
                setState(() {
                  _selectedAccountId = id;
                  if (id != null) {
                    final acct = accounts.firstWhere((a) => a.id == id);
                    _ownerCtrl.text = acct.ownerName;
                    _acctNameCtrl.text = acct.accountName;
                    _acctType = acct.type;
                    if (meta?.endingBalance == null) {
                      _acctBalCtrl.text = acct.balance.toStringAsFixed(2);
                    }
                    if (meta?.aprPercent == null && acct.aprPercent > 0) {
                      _acctAprCtrl.text = acct.aprPercent.toStringAsFixed(2);
                    }
                  }
                });
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ownerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Person',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _acctNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Account Name',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<FinancialAccountType>(
                    initialValue: _acctType,
                    decoration: const InputDecoration(
                      labelText: 'Type',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: FinancialAccountType.values
                        .map((t) => DropdownMenuItem(
                              value: t,
                              child: Text(t.label),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _acctType = v);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _acctBalCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Balance',
                      prefixText: '$symbol ',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                if (_acctType.isDebt) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 1,
                    child: TextField(
                      controller: _acctAprCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'APR%',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildKpiSummary(
    ThemeData theme,
    BankStatementParseResult parsed,
    NumberFormat format,
  ) {
    final fin = FinancialColors.of(context);
    final avgMonthly = parsed.monthlySummaries.isEmpty
        ? 0.0
        : parsed.totalExpenditure / parsed.monthlySummaries.length;

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.55,
      children: [
        ShadcnCard(
          title: 'Total Expenditure',
          subtitle: '${parsed.monthlySummaries.length} month(s)',
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              format.format(parsed.totalExpenditure),
              style: AppTheme.tabularStyle(theme.textTheme.titleLarge).copyWith(
                fontWeight: FontWeight.bold,
                color: fin.negative,
              ),
            ),
          ),
        ),
        ShadcnCard(
          title: 'Monthly Subs',
          subtitle: '${parsed.detectedSubscriptions.length} detected',
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '${format.format(parsed.totalMonthlySubscriptions)}/mo',
              style: AppTheme.tabularStyle(theme.textTheme.titleLarge).copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        ),
        ShadcnCard(
          title: 'Avg / Month',
          subtitle: 'Expenditure',
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              format.format(avgMonthly),
              style: AppTheme.tabularStyle(theme.textTheme.titleLarge).copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        ShadcnCard(
          title: 'Income / Credits',
          subtitle: 'Statement inflow',
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              format.format(parsed.totalIncome),
              style: AppTheme.tabularStyle(theme.textTheme.titleLarge).copyWith(
                fontWeight: FontWeight.bold,
                color: fin.positive,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMonthlyExpenditureSection(
    ThemeData theme,
    BankStatementParseResult parsed,
    NumberFormat format,
  ) {
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final months = parsed.monthlySummaries;
    final maxExp = months.isEmpty
        ? 1.0
        : months
            .map((m) => m.expenditure)
            .reduce((a, b) => a > b ? a : b)
            .clamp(1.0, double.infinity);

    return ShadcnCard(
      title: 'Monthly Expenditure',
      subtitle: 'Spend & recurring subscriptions by statement month',
      padding: const EdgeInsets.all(16),
      child: months.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No monthly expenditure rows selected.'),
            )
          : Column(
              children: months.map((m) {
                final ratio = (m.expenditure / maxExp).clamp(0.0, 1.0);
                final topCats = m.categoryBreakdown.entries.toList()
                  ..sort((a, b) => b.value.compareTo(a.value));

                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              m.label,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Text(
                            format.format(m.expenditure),
                            style: AppTheme.tabularStyle(
                              theme.textTheme.titleSmall,
                            ).copyWith(
                              fontWeight: FontWeight.bold,
                              color: fin.negative,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(tokens.radiusSm),
                        child: LinearProgressIndicator(
                          value: ratio,
                          minHeight: 8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          Text(
                            '${m.transactionCount} tx',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          if (m.subscriptionExpenditure > 0)
                            Text(
                              'Subs: ${format.format(m.subscriptionExpenditure)}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          if (m.income > 0)
                            Text(
                              'Income: ${format.format(m.income)}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: fin.positive,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ...topCats.take(2).map(
                                (c) => Text(
                                  '${c.key}: ${format.format(c.value)}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                        ],
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _buildSubscriptionsSection(
    ThemeData theme,
    BankStatementParseResult parsed,
    NumberFormat format,
  ) {
    final subs = parsed.detectedSubscriptions;

    return ShadcnCard(
      title: 'Detected Monthly Subscriptions',
      subtitle: subs.isEmpty
          ? 'No recurring charges detected in selected rows'
          : 'Estimated ${format.format(parsed.totalMonthlySubscriptions)}/month '
              '(${format.format(parsed.totalMonthlySubscriptions * 12)}/year)',
      padding: const EdgeInsets.all(16),
      child: subs.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Upload 2+ months of statements to automatically spot custom recurring bills, or include known subscription services.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          : Column(
              children: subs.map((sub) {
                final sourceLabel =
                    sub.detectionSource == SubscriptionDetectionSource.pattern
                        ? 'Recurring (${sub.occurrences}x)'
                        : 'Known service';
                return CheckboxListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: sub.selected,
                  onChanged: (val) async {
                    setState(() => sub.selected = val ?? false);
                    await _recomputeSummary();
                  },
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          sub.serviceName,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        '${format.format(sub.monthlyEquivalent)}/mo',
                        style: AppTheme.tabularStyle(theme.textTheme.titleSmall)
                            .copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    '${_formatFrequency(sub.frequency)} • '
                    'Charge ${format.format(sub.chargeAmount)} • '
                    '$sourceLabel • '
                    'Next ${DateFormat.MMMd().format(sub.nextRenewalDate)}',
                    style: theme.textTheme.bodySmall,
                  ),
                );
              }).toList(),
            ),
    );
  }

  Widget _buildTransactionsSection(
    ThemeData theme,
    BankStatementParseResult parsed,
    NumberFormat format,
  ) {
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final visible = parsed.entries.where((e) {
      switch (_entryFilter) {
        case 'expenses':
          return e.kind == TransactionKind.expense;
        case 'subscriptions':
          return e.isSubscription;
        case 'income':
          return e.kind == TransactionKind.income;
        default:
          return true;
      }
    }).toList();

    return ShadcnCard(
      title: 'Transactions (${visible.length})',
      subtitle: 'Tap type pill to switch Expense / Income before importing',
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _filterChip('All (${parsed.entries.length})', 'all'),
                const SizedBox(width: 8),
                _filterChip(
                  'Expenses (${parsed.entries.where((e) => e.kind == TransactionKind.expense).length})',
                  'expenses',
                ),
                const SizedBox(width: 8),
                _filterChip(
                  'Subscriptions (${parsed.entries.where((e) => e.isSubscription).length})',
                  'subscriptions',
                ),
                const SizedBox(width: 8),
                _filterChip(
                  'Income (${parsed.entries.where((e) => e.kind == TransactionKind.income).length})',
                  'income',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: visible.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final entry = visible[index];
              final isIncome = entry.kind == TransactionKind.income;
              return CheckboxListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: entry.selected,
                onChanged: (val) async {
                  setState(() => entry.selected = val ?? false);
                  await _recomputeSummary();
                },
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        entry.merchantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      '${isIncome ? '+' : '-'}${format.format(entry.amount)}',
                      style: AppTheme.tabularStyle(theme.textTheme.bodyMedium)
                          .copyWith(
                        fontWeight: FontWeight.bold,
                        color: isIncome
                            ? fin.positive
                            : theme.colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
                subtitle: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${DateFormat.yMMMd().format(entry.date)} • ${entry.categoryName}',
                      style: theme.textTheme.bodySmall,
                    ),
                    ActionChip(
                      label: Text(
                        isIncome ? 'Income' : 'Expense',
                        style: theme.textTheme.labelSmall,
                      ),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      onPressed: () async {
                        setState(() {
                          entry.kind = isIncome
                              ? TransactionKind.expense
                              : TransactionKind.income;
                        });
                        await _recomputeSummary();
                      },
                    ),
                    if (entry.isSubscription)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(tokens.radiusSm),
                        ),
                        child: Text(
                          'SUB',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    if (entry.matchType == BankEntryMatchType.linksToReceipt)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: fin.positiveContainer,
                          borderRadius: BorderRadius.circular(tokens.radiusSm),
                        ),
                        child: Text(
                          'LINKS TO RECEIPT',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: fin.onPositiveContainer,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    if (entry.isDuplicate)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(tokens.radiusSm),
                        ),
                        child: Text(
                          'DUP',
                          style: theme.textTheme.labelSmall,
                        ),
                      ),
                    if (entry.matchReason != null &&
                        entry.matchType == BankEntryMatchType.linksToReceipt)
                      Text(
                        entry.matchReason!,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: fin.positive,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, String value) {
    return ChoiceChip(
      label: Text(label),
      selected: _entryFilter == value,
      onSelected: (_) => setState(() => _entryFilter = value),
    );
  }

  String _formatFrequency(SubscriptionFrequency freq) {
    switch (freq) {
      case SubscriptionFrequency.weekly:
        return 'Weekly';
      case SubscriptionFrequency.biweekly:
        return 'Biweekly';
      case SubscriptionFrequency.monthly:
        return 'Monthly';
      case SubscriptionFrequency.quarterly:
        return 'Quarterly';
      case SubscriptionFrequency.semiannual:
        return 'Every 6 mos';
      case SubscriptionFrequency.yearly:
        return 'Yearly';
      case SubscriptionFrequency.unknown:
        return 'Recurring';
    }
  }
}

class _PasteStatementDialog extends StatefulWidget {
  const _PasteStatementDialog();

  @override
  State<_PasteStatementDialog> createState() => _PasteStatementDialogState();
}

class _PasteStatementDialogState extends State<_PasteStatementDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Paste Statement CSV or Text'),
      content: TextField(
        controller: _controller,
        maxLines: 8,
        decoration: const InputDecoration(
          hintText:
              'Date,Description,Amount\n2026-10-15,Netflix,-15.99\n2026-11-15,Netflix,-15.99',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Analyze'),
        ),
      ],
    );
  }
}
