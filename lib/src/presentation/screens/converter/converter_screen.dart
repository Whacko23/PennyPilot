import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/providers/currency_provider.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';

class CurrencyConverterScreen extends ConsumerStatefulWidget {
  const CurrencyConverterScreen({super.key});

  @override
  ConsumerState<CurrencyConverterScreen> createState() =>
      _CurrencyConverterScreenState();
}

class _CurrencyConverterScreenState
    extends ConsumerState<CurrencyConverterScreen> {
  final _amountController = TextEditingController();
  String _fromCurrency = 'USD';
  String _toCurrency = 'EUR';
  double _convertedAmount = 0.0;

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  void _convert(Map<String, dynamic> exchangeRates) {
    try {
      final amount = double.tryParse(_amountController.text.trim());
      if (amount != null && exchangeRates.isNotEmpty) {
        final fromVal = exchangeRates[_fromCurrency];
        final toVal = exchangeRates[_toCurrency];

        final fromRate =
            (fromVal is num && fromVal > 0) ? fromVal.toDouble() : 1.0;
        final toRate = (toVal is num && toVal > 0) ? toVal.toDouble() : 1.0;

        setState(() {
          _convertedAmount = amount * (toRate / fromRate);
        });
      } else if (_amountController.text.trim().isEmpty) {
        setState(() {
          _convertedAmount = 0.0;
        });
      }
    } catch (e) {
      debugPrint('Conversion error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final exchangeRatesState = ref.watch(exchangeRatesProvider);
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);

    return AdaptiveScaffold(
      appBar: const AdaptiveAppBar(
        title: 'Currency Converter',
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(tokens.spaceMd),
          child: exchangeRatesState.when(
            data: (exchangeRates) {
              final numericRates = <String, double>{
                for (final entry in exchangeRates.entries)
                  if (entry.value is num && (entry.value as num) > 0)
                    entry.key: (entry.value as num).toDouble(),
              };
              if (numericRates.isEmpty) {
                return const Center(child: Text('No exchange rates available.'));
              }
              if (!numericRates.keys.contains(_fromCurrency)) {
                _fromCurrency = numericRates.keys.first;
              }
              if (!numericRates.keys.contains(_toCurrency) ||
                  _fromCurrency == _toCurrency) {
                _toCurrency = numericRates.keys.firstWhere(
                  (k) => k != _fromCurrency,
                  orElse: () => numericRates.keys.first,
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AdaptiveTextField(
                    controller: _amountController,
                    label: 'Amount',
                    hint: '0.00',
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => _convert(numericRates),
                  ),
                  SizedBox(height: tokens.spaceLg),
                  Row(
                    children: [
                      Expanded(
                        child: _buildCurrencySelector(
                          'From',
                          _fromCurrency,
                          (val) => setState(() => _fromCurrency = val!),
                          numericRates,
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: tokens.spaceXs,
                        ),
                        child: IconButton(
                          icon: const Icon(Icons.swap_horiz),
                          tooltip: 'Swap currencies',
                          onPressed: () {
                            setState(() {
                              final temp = _fromCurrency;
                              _fromCurrency = _toCurrency;
                              _toCurrency = temp;
                              _convert(numericRates);
                            });
                          },
                        ),
                      ),
                      Expanded(
                        child: _buildCurrencySelector(
                          'To',
                          _toCurrency,
                          (val) => setState(() => _toCurrency = val!),
                          numericRates,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: tokens.spaceLg),
                  SurfaceCard(
                    backgroundColor: theme.colorScheme.primaryContainer,
                    borderColor: theme.colorScheme.primary.withValues(alpha: 0.2),
                    padding: EdgeInsets.all(tokens.spaceLg),
                    child: Column(
                      children: [
                        Text(
                          'Converted Amount',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        SizedBox(height: tokens.spaceSm),
                        Text(
                          '${_convertedAmount.toStringAsFixed(2)} $_toCurrency',
                          style: AppTheme.tabularStyle(
                            theme.textTheme.headlineSmall,
                          ).copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: tokens.spaceMd),
                  exchangeRatesState.maybeWhen(
                    data: (data) => Text(
                      'Last updated: ${data['last_updated_utc'] ?? 'N/A'}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    orElse: () => const SizedBox.shrink(),
                  ),
                ],
              );
            },
            loading: () =>
                const Center(child: CircularProgressIndicator.adaptive()),
            error: (err, stack) => Center(child: Text('Error: $err')),
          ),
        ),
      ),
    );
  }

  Widget _buildCurrencySelector(
    String title,
    String value,
    ValueChanged<String?> onChanged,
    Map<String, dynamic> exchangeRates,
  ) {
    return DropdownButtonFormField<String>(
      decoration: InputDecoration(
        labelText: title,
      ),
      initialValue: value,
      items: exchangeRates.keys
          .map((c) => DropdownMenuItem(value: c, child: Text(c)))
          .toList(),
      onChanged: (val) {
        if (val != null) {
          onChanged(val);
          _convert(exchangeRates);
        }
      },
    );
  }
}
