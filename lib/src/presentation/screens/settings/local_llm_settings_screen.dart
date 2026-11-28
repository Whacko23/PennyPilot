import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pennypilot/src/core/theme/app_theme.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
import 'package:pennypilot/src/presentation/widgets/adaptive/adaptive_kit.dart';
import 'package:pennypilot/src/presentation/widgets/shadcn_card.dart';
import 'package:pennypilot/src/services/llm_extraction_service.dart';

class LocalLlmSettingsScreen extends ConsumerStatefulWidget {
  const LocalLlmSettingsScreen({super.key});

  @override
  ConsumerState<LocalLlmSettingsScreen> createState() =>
      _LocalLlmSettingsScreenState();
}

class _LocalLlmSettingsScreenState
    extends ConsumerState<LocalLlmSettingsScreen> {
  List<LocalModelFileInfo> _installedModels = [];
  bool _isTestingPrompt = false;
  String? _testResponse;

  @override
  void initState() {
    super.initState();
    _refreshInstalledModels();
  }

  Future<void> _refreshInstalledModels() async {
    final models =
        await ref.read(llmExtractionServiceProvider).listInstalledModels();
    if (mounted) {
      setState(() => _installedModels = models);
    }
  }

  Future<void> _pickLocalGguf() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
    );
    final path = result?.files.single.path;
    if (path == null) return;

    final service = ref.read(llmExtractionServiceProvider);
    final ok = await service.importLocalGguf(path);
    await _refreshInstalledModels();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Loaded on-device model: ${service.activeModelName}'
                : (service.lastError ?? 'Failed to load model file'),
          ),
        ),
      );
    }
  }

  Future<void> _runSelfTest() async {
    setState(() {
      _isTestingPrompt = true;
      _testResponse = null;
    });
    try {
      final reply = await ref
          .read(llmExtractionServiceProvider)
          .runQuickPrompt('Reply in 5 words confirming you run locally.');
      if (mounted) {
        setState(() => _testResponse = reply);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _testResponse = 'Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isTestingPrompt = false);
      }
    }
  }

  Future<void> _confirmDeleteModel(
    LLMExtractionService llm,
    LocalModelFileInfo model,
  ) async {
    final confirmed = await AdaptiveDialog.confirm(
      context,
      title: 'Delete Local Model?',
      message: 'Remove "${model.name}" from device storage?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmed) return;
    await llm.deleteModel(model.path);
    await _refreshInstalledModels();
  }

  @override
  Widget build(BuildContext context) {
    final llm = ref.watch(llmExtractionServiceProvider);
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final fin = FinancialColors.of(context);
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    return AdaptiveScaffold(
      appBar: const AdaptiveAppBar(
        title: 'On-Device Local LLM',
      ),
      body: RefreshIndicator.adaptive(
        onRefresh: _refreshInstalledModels,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            tokens.spaceMd,
            tokens.spaceMd,
            tokens.spaceMd,
            tokens.spaceLg + bottomSafe,
          ),
          children: [
            SurfaceCard(
              padding: EdgeInsets.all(tokens.spaceMd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        llm.isInitialized
                            ? Icons.check_circle
                            : Icons.memory_outlined,
                        color: llm.isInitialized
                            ? fin.positive
                            : theme.colorScheme.primary,
                      ),
                      SizedBox(width: tokens.spaceSm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              llm.isInitialized
                                  ? 'Local LLM Active'
                                  : llm.isLoadingModel
                                      ? 'Loading Model...'
                                      : 'No Local LLM Loaded',
                              style: theme.textTheme.titleMedium,
                            ),
                            Text(
                              llm.isInitialized
                                  ? '${llm.activeModelName} (llama.cpp GGUF on-device)'
                                  : 'ML Kit OCR + Smart Parser run offline now. Download or load a GGUF model below for on-device LLM extraction.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: tokens.spaceSm),
                  AdaptiveSwitchTile(
                    contentPadding: EdgeInsets.zero,
                    title: 'Use On-Device LLM for Receipts',
                    subtitle:
                        'Runs 100% locally on your device CPU/GPU via llama.cpp',
                    value: llm.isEnabled,
                    onChanged: (val) async {
                      await llm.setEnabled(val);
                      await _refreshInstalledModels();
                    },
                  ),
                  if (llm.lastError != null) ...[
                    SizedBox(height: tokens.spaceSm),
                    Text(
                      llm.lastError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                  if (llm.isInitialized) ...[
                    SizedBox(height: tokens.spaceSm),
                    Wrap(
                      spacing: tokens.spaceSm,
                      runSpacing: tokens.spaceSm,
                      children: [
                        AdaptiveButton(
                          label: 'Test On-Device LLM',
                          icon: Icons.play_arrow,
                          variant: AdaptiveButtonVariant.tonal,
                          isLoading: _isTestingPrompt,
                          onPressed: _isTestingPrompt ? null : _runSelfTest,
                        ),
                        AdaptiveButton(
                          label: 'Unload',
                          variant: AdaptiveButtonVariant.text,
                          onPressed: () async {
                            await llm.unloadModel();
                            await _refreshInstalledModels();
                          },
                        ),
                      ],
                    ),
                    if (_testResponse != null) ...[
                      SizedBox(height: tokens.spaceSm),
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(tokens.spaceSm),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius:
                              BorderRadius.circular(tokens.radiusSm),
                        ),
                        child: Text(
                          _testResponse!,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
            if (llm.isDownloading) ...[
              SizedBox(height: tokens.spaceMd),
              SurfaceCard(
                padding: EdgeInsets.all(tokens.spaceMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Downloading ${llm.downloadingModelName ?? 'Model'}...',
                      style: theme.textTheme.titleSmall,
                    ),
                    SizedBox(height: tokens.spaceSm),
                    LinearProgressIndicator(
                      value: llm.downloadProgress > 0
                          ? llm.downloadProgress
                          : null,
                    ),
                    SizedBox(height: tokens.spaceSm),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${(llm.downloadedBytes / (1024 * 1024)).toStringAsFixed(1)} MB / ${(llm.totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB (${(llm.downloadProgress * 100).toStringAsFixed(0)}%)',
                            style: AppTheme.tabularStyle(
                              theme.textTheme.bodySmall,
                            ),
                          ),
                        ),
                        AdaptiveButton(
                          label: 'Cancel',
                          variant: AdaptiveButtonVariant.text,
                          onPressed: llm.cancelDownload,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            SizedBox(height: tokens.spaceLg),
            Text(
              'Installed Models',
              style: theme.textTheme.titleMedium,
            ),
            SizedBox(height: tokens.spaceSm),
            if (_installedModels.isEmpty)
              SurfaceCard(
                child: ListTile(
                  leading: Icon(
                    Icons.folder_off_outlined,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  title: const Text('No GGUF models downloaded yet'),
                  subtitle: const Text(
                    'Download a mobile model below or import a local .gguf file.',
                  ),
                ),
              )
            else
              ..._installedModels.map((model) {
                final sizeMb =
                    (model.sizeBytes / (1024 * 1024)).toStringAsFixed(0);
                return Padding(
                  padding: EdgeInsets.only(bottom: tokens.spaceSm),
                  child: SurfaceCard(
                    child: ListTile(
                      leading: Icon(
                        model.isActive
                            ? Icons.check_circle
                            : Icons.smart_toy_outlined,
                        color: model.isActive ? fin.positive : null,
                      ),
                      title: Text(model.name),
                      subtitle: Text(
                        '$sizeMb MB • GGUF',
                        style:
                            AppTheme.tabularStyle(theme.textTheme.bodySmall),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!model.isActive)
                            AdaptiveButton(
                              label: 'Load',
                              variant: AdaptiveButtonVariant.text,
                              onPressed: llm.isLoadingModel
                                  ? null
                                  : () async {
                                      await llm.loadModelFile(model.path);
                                      await _refreshInstalledModels();
                                    },
                            )
                          else
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: tokens.spaceSm,
                                vertical: tokens.spaceXs,
                              ),
                              decoration: BoxDecoration(
                                color: fin.positiveContainer,
                                borderRadius:
                                    BorderRadius.circular(tokens.radiusSm),
                              ),
                              child: Text(
                                'Active',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: fin.positive,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          IconButton(
                            icon: Icon(
                              Icons.delete_outline,
                              color: theme.colorScheme.error,
                            ),
                            tooltip: 'Delete model',
                            onPressed: () => _confirmDeleteModel(llm, model),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            SizedBox(height: tokens.spaceLg),
            Text(
              'Download Mobile GGUF Models',
              style: theme.textTheme.titleMedium,
            ),
            SizedBox(height: tokens.spaceSm),
            ...LLMExtractionService.mobilePresets.map((preset) {
              final isInstalled = _installedModels.any(
                (m) => m.name == preset.name,
              );
              return Padding(
                padding: EdgeInsets.only(bottom: tokens.spaceSm),
                child: SurfaceCard(
                  child: ListTile(
                    leading: const Icon(Icons.download_for_offline_outlined),
                    title: Text(preset.name),
                    subtitle: Text(preset.description),
                    trailing: isInstalled
                        ? Icon(Icons.check_circle, color: fin.positive)
                        : AdaptiveButton(
                            label: '${preset.approxSizeMb} MB',
                            variant: AdaptiveButtonVariant.tonal,
                            onPressed: llm.isDownloading || llm.isLoadingModel
                                ? null
                                : () async {
                                    final ok =
                                        await llm.downloadPresetModel(preset);
                                    await _refreshInstalledModels();
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            ok
                                                ? '${preset.name} downloaded and active!'
                                                : (llm.lastError ??
                                                    'Download failed'),
                                          ),
                                        ),
                                      );
                                    }
                                  },
                          ),
                  ),
                ),
              );
            }),
            SizedBox(height: tokens.spaceMd),
            AdaptiveButton(
              label: 'Import Local .gguf File from Device',
              icon: Icons.file_open_outlined,
              variant: AdaptiveButtonVariant.tonal,
              expanded: true,
              onPressed:
                  llm.isDownloading || llm.isLoadingModel ? null : _pickLocalGguf,
            ),
          ],
        ),
      ),
    );
  }
}
