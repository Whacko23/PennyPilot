import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pennypilot/src/presentation/providers/app_state_provider.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/providers/theme_provider.dart';
import 'package:pennypilot/src/presentation/screens/accounts/accounts_debt_screen.dart';
import 'package:pennypilot/src/presentation/screens/budgets/budgets_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/local_llm_settings_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/wallet_tap_setup_screen.dart';
import 'package:pennypilot/src/presentation/screens/settings/settings_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/bank_statement_import_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/products_list_screen.dart';
import 'package:pennypilot/src/presentation/screens/transactions/receipt_scan_screen.dart';
import 'package:pennypilot/src/services/assistant_service.dart';

class _ChatMessage {
  final bool isUser;
  final String text;
  final List<AssistantAction> actions;
  final String? engineTag;

  const _ChatMessage({
    required this.isUser,
    required this.text,
    this.actions = const [],
    this.engineTag,
  });

  Map<String, dynamic> toJson() => {
        'isUser': isUser,
        'text': text,
        'engineTag': engineTag,
        'actions': actions
            .map((a) => {'label': a.label, 'routeOrAction': a.routeOrAction})
            .toList(),
      };

  factory _ChatMessage.fromJson(Map<String, dynamic> json) {
    final rawActions = json['actions'] as List? ?? const [];
    return _ChatMessage(
      isUser: json['isUser'] == true,
      text: json['text']?.toString() ?? '',
      engineTag: json['engineTag']?.toString(),
      actions: rawActions
          .whereType<Map>()
          .map((a) => AssistantAction(
                label: a['label']?.toString() ?? '',
                routeOrAction: a['routeOrAction']?.toString() ?? '',
              ))
          .toList(),
    );
  }
}

class AssistantScreen extends ConsumerStatefulWidget {
  static const String prefHistoryKey = 'assistant_chat_history_v1';

  const AssistantScreen({super.key});

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_ChatMessage> _messages = [];
  bool _isThinking = false;

  static const List<String> _quickPrompts = [
    'What should I pay off first?',
    'How much debt does family have?',
    'Show unidentified items',
    'Show monthly subscriptions',
    'Am I over budget?',
    'Show linked receipts',
    'What did I spend?',
    'Scan receipt',
    'Import bank statement',
  ];

  static const _welcomeMessage = _ChatMessage(
    isUser: false,
    text:
        'Hi! I am your PennyPilot Assistant.\n'
        'Ask me to identify receipt items or barcodes, check budgets or linked bank receipts, list monthly subscriptions, open screens, or log/edit expenses.',
    actions: [
      AssistantAction(
        label: 'Unidentified Items',
        routeOrAction: 'prompt:Show unidentified items',
      ),
      AssistantAction(
        label: 'Monthly Subs',
        routeOrAction: 'prompt:Show monthly subscriptions',
      ),
      AssistantAction(
        label: 'Check Budgets',
        routeOrAction: 'prompt:Am I over budget?',
      ),
    ],
  );

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  void _loadHistory() {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final raw = prefs.getString(AssistantScreen.prefHistoryKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List;
        final loaded = decoded
            .whereType<Map>()
            .map((e) => _ChatMessage.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        if (loaded.isNotEmpty) {
          _messages.addAll(loaded);
          return;
        }
      }
    } catch (_) {}
    _messages.add(_welcomeMessage);
  }

  Future<void> _saveHistory() async {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final toSave =
          _messages.length > 40 ? _messages.sublist(_messages.length - 40) : _messages;
      await prefs.setString(
        AssistantScreen.prefHistoryKey,
        jsonEncode(toSave.map((m) => m.toJson()).toList()),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage([String? presetText]) async {
    final text = (presetText ?? _controller.text).trim();
    if (text.isEmpty || _isThinking) return;

    if (presetText == null) {
      _controller.clear();
    }

    setState(() {
      _messages.add(_ChatMessage(isUser: true, text: text));
      _isThinking = true;
    });
    _scrollToBottom();

    try {
      final symbol =
          CurrencyInfo.getSymbol(ref.read(appStateProvider).currencyCode);
      final reply = await ref
          .read(assistantServiceProvider)
          .handleRequest(text, currencySymbol: symbol);

      ref.invalidate(subscriptionStatsProvider);

      if (!mounted) return;
      setState(() {
        _messages.add(_ChatMessage(
          isUser: false,
          text: reply.text,
          actions: reply.actions,
          engineTag: reply.engineTag,
        ));
      });
      await _saveHistory();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _messages.add(_ChatMessage(
          isUser: false,
          text: 'Could not complete request: $e',
        ));
      });
    } finally {
      if (mounted) {
        setState(() => _isThinking = false);
        _scrollToBottom();
      }
    }
  }

  void _handleAction(AssistantAction action) {
    final target = action.routeOrAction;
    if (target.startsWith('prompt:')) {
      _sendMessage(target.substring('prompt:'.length));
      return;
    }
    if (target == 'action:scan_receipt') {
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(builder: (_) => const ReceiptScanScreen()),
      );
      return;
    }
    if (target == 'action:import_statement') {
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(builder: (_) => const BankStatementImportScreen()),
      );
      return;
    }
    if (target == 'action:local_llm') {
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(builder: (_) => const LocalLlmSettingsScreen()),
      );
      return;
    }
    if (target == 'action:accounts_debt') {
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(builder: (_) => const AccountsDebtScreen()),
      );
      return;
    }
    if (target == 'action:products') {
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(builder: (_) => const ProductsListScreen()),
      );
      return;
    }
    if (target == '/settings') {
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(builder: (_) => const SettingsScreen()),
      );
      return;
    }
    if (target == '/budgets' || target == 'action:budgets') {
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(builder: (_) => const BudgetsScreen()),
      );
      return;
    }
    if (target == '/wallet-tap' || target == 'action:wallet_tap') {
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(builder: (_) => const WalletTapSetupScreen()),
      );
      return;
    }
    if (target.startsWith('/')) {
      context.go(target);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final llm = ref.watch(llmExtractionServiceProvider);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('PennyPilot Assistant'),
            Text(
              llm.isInitialized
                  ? 'Local LLM: ${llm.activeModelName}'
                  : 'On-Device Agent Ready',
              style: theme.textTheme.labelSmall?.copyWith(
                color: llm.isInitialized
                    ? Colors.green.shade700
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.memory_outlined),
            tooltip: 'Local LLM settings',
            onPressed: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute(builder: (_) => const LocalLlmSettingsScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: 'Clear chat',
            onPressed: () async {
              ref.read(assistantServiceProvider).resetConversationContext();
              setState(() {
                _messages
                  ..clear()
                  ..add(_welcomeMessage);
              });
              await _saveHistory();
            },
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              itemCount: _messages.length + (_isThinking ? 1 : 0),
              itemBuilder: (context, index) {
                if (_isThinking && index == _messages.length) {
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }

                final msg = _messages[index];
                final isUser = msg.isUser;
                return Align(
                  alignment:
                      isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.of(context).size.width * 0.82,
                    ),
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: isUser
                          ? theme.colorScheme.primary
                          : theme.colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(18),
                      border: isUser
                          ? null
                          : Border.all(
                              color: theme.colorScheme.outlineVariant
                                  .withAlpha(64),
                            ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (msg.engineTag != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              msg.engineTag!,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        SelectableText(
                          msg.text.replaceAll('**', ''),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: isUser
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.onSurface,
                            height: 1.38,
                          ),
                        ),
                        if (msg.actions.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: msg.actions
                                .map((action) => ActionChip(
                                      label: Text(action.label),
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => _handleAction(action),
                                    ))
                                .toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              scrollDirection: Axis.horizontal,
              itemCount: _quickPrompts.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, idx) => ActionChip(
                label: Text(_quickPrompts[idx]),
                visualDensity: VisualDensity.compact,
                onPressed: () => _sendMessage(_quickPrompts[idx]),
              ),
            ),
          ),
          const SizedBox(height: 6),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.document_scanner_outlined),
                    tooltip: 'Scan receipt',
                    onPressed: _isThinking
                        ? null
                        : () => Navigator.of(context, rootNavigator: true).push(
                              MaterialPageRoute(
                                  builder: (_) => const ReceiptScanScreen()),
                            ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: InputDecoration(
                        hintText:
                            'Ask bot or tell it e.g. barcode 049000028904 is...',
                        filled: true,
                        fillColor: theme.colorScheme.surfaceContainerLow,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _isThinking ? null : () => _sendMessage(),
                    style: FilledButton.styleFrom(
                      shape: const CircleBorder(),
                      padding: const EdgeInsets.all(14),
                    ),
                    child: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
