import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pennypilot/src/presentation/providers/data_providers.dart';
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

  @override
  Widget build(BuildContext context) {
    final llm = ref.watch(llmExtractionServiceProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('On-Device Local LLM'),
      ),
      body: RefreshIndicator(
        onRefresh: _refreshInstalledModels,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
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
                              ? Colors.green
                              : theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 12),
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
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                llm.isInitialized
                                    ? '${llm.activeModelName} (llama.cpp GGUF on-device)'
                                    : 'ML Kit OCR + Smart Parser run offline now. Download or load a GGUF model below for on-device LLM extraction.',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Use On-Device LLM for Receipts'),
                      subtitle: const Text(
                        'Runs 100% locally on your device CPU/GPU via llama.cpp',
                      ),
                      value: llm.isEnabled,
                      onChanged: (val) async {
                        await llm.setEnabled(val);
                        await _refreshInstalledModels();
                      },
                    ),
                    if (llm.lastError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        llm.lastError!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ],
                    if (llm.isInitialized) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _isTestingPrompt ? null : _runSelfTest,
                            icon: _isTestingPrompt
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.play_arrow),
                            label: const Text('Test On-Device LLM'),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () async {
                              await llm.unloadModel();
                              await _refreshInstalledModels();
                            },
                            child: const Text('Unload'),
                          ),
                        ],
                      ),
                      if (_testResponse != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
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
            ),
            if (llm.isDownloading) ...[
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Downloading ${llm.downloadingModelName ?? 'Model'}...',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value:
                            llm.downloadProgress > 0 ? llm.downloadProgress : null,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${(llm.downloadedBytes / (1024 * 1024)).toStringAsFixed(1)} MB / ${(llm.totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB (${(llm.downloadProgress * 100).toStringAsFixed(0)}%)',
                            style: theme.textTheme.bodySmall,
                          ),
                          TextButton(
                            onPressed: llm.cancelDownload,
                            child: const Text('Cancel'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            Text(
              'INSTALLED MODELS',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            if (_installedModels.isEmpty)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.folder_off_outlined),
                  title: Text('No GGUF models downloaded yet'),
                  subtitle: Text(
                    'Download a mobile model below or import a local .gguf file.',
                  ),
                ),
              )
            else
              ..._installedModels.map((model) {
                final sizeMb =
                    (model.sizeBytes / (1024 * 1024)).toStringAsFixed(0);
                return Card(
                  child: ListTile(
                    leading: Icon(
                      model.isActive
                          ? Icons.check_circle
                          : Icons.smart_toy_outlined,
                      color: model.isActive ? Colors.green : null,
                    ),
                    title: Text(model.name),
                    subtitle: Text('$sizeMb MB • GGUF'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!model.isActive)
                          TextButton(
                            onPressed: llm.isLoadingModel
                                ? null
                                : () async {
                                    await llm.loadModelFile(model.path);
                                    await _refreshInstalledModels();
                                  },
                            child: const Text('Load'),
                          )
                        else
                          const Chip(label: Text('Active')),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            await llm.deleteModel(model.path);
                            await _refreshInstalledModels();
                          },
                        ),
                      ],
                    ),
                  ),
                );
              }),
            const SizedBox(height: 20),
            Text(
              'DOWNLOAD MOBILE GGUF MODELS',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            ...LLMExtractionService.mobilePresets.map((preset) {
              final isInstalled = _installedModels.any(
                (m) => m.name == preset.name,
              );
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.download_for_offline_outlined),
                  title: Text(preset.name),
                  subtitle: Text(preset.description),
                  trailing: isInstalled
                      ? const Icon(Icons.check, color: Colors.green)
                      : FilledButton.tonal(
                          onPressed: llm.isDownloading || llm.isLoadingModel
                              ? null
                              : () async {
                                  final ok =
                                      await llm.downloadPresetModel(preset);
                                  await _refreshInstalledModels();
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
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
                          child: Text('${preset.approxSizeMb} MB'),
                        ),
                ),
              );
            }),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: llm.isDownloading || llm.isLoadingModel
                  ? null
                  : _pickLocalGguf,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('Import Local .gguf File from Device'),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}
