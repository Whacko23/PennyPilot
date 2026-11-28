import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:llamadart/llamadart.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Metadata for a curated mobile-friendly on-device GGUF model.
class LocalLlmPreset {
  final String id;
  final String name;
  final String filename;
  final String downloadUrl;
  final int approxSizeMb;
  final String description;

  const LocalLlmPreset({
    required this.id,
    required this.name,
    required this.filename,
    required this.downloadUrl,
    required this.approxSizeMb,
    required this.description,
  });
}

class LocalModelFileInfo {
  final String name;
  final String path;
  final int sizeBytes;
  final bool isActive;

  const LocalModelFileInfo({
    required this.name,
    required this.path,
    required this.sizeBytes,
    required this.isActive,
  });
}

class LLMExtractionService extends ChangeNotifier {
  static const String _prefModelPathKey = 'local_llm_model_path';
  static const String _prefEnabledKey = 'local_llm_enabled';

  static const List<LocalLlmPreset> mobilePresets = [
    LocalLlmPreset(
      id: 'smollm2-360m-q4',
      name: 'SmolLM2 360M Instruct',
      filename: 'SmolLM2-360M-Instruct-Q4_K_M.gguf',
      downloadUrl:
          'https://huggingface.co/bartowski/SmolLM2-360M-Instruct-GGUF/resolve/main/SmolLM2-360M-Instruct-Q4_K_M.gguf',
      approxSizeMb: 258,
      description: 'Ultra-lightweight GGUF (~258 MB). Runs fast on 2+ GB RAM devices.',
    ),
    LocalLlmPreset(
      id: 'qwen2.5-0.5b-q4',
      name: 'Qwen 2.5 0.5B Instruct',
      filename: 'qwen2.5-0.5b-instruct-q4_k_m.gguf',
      downloadUrl:
          'https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf',
      approxSizeMb: 469,
      description: 'Best accuracy-to-size (~469 MB) for receipt JSON extraction.',
    ),
    LocalLlmPreset(
      id: 'llama3.2-1b-q4',
      name: 'Llama 3.2 1B Instruct',
      filename: 'Llama-3.2-1B-Instruct-Q4_K_M.gguf',
      downloadUrl:
          'https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf',
      approxSizeMb: 770,
      description: 'Higher reasoning accuracy (~770 MB) for 4+ GB RAM phones.',
    ),
  ];

  final SharedPreferences? _prefs;
  final _logger = Logger('LLMExtractionService');

  LlamaEngine? _engine;
  bool _isInitialized = false;
  bool _isLoadingModel = false;
  bool _isDownloading = false;
  bool _downloadCancelled = false;
  double _downloadProgress = 0.0;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  String? _downloadingModelName;
  String? _activeModelPath;
  String? _activeModelName;
  String? _lastError;
  http.Client? _downloadClient;

  LLMExtractionService([this._prefs]);

  bool get isInitialized => _isInitialized && _engine != null;
  bool get isEnabled => _prefs?.getBool(_prefEnabledKey) ?? true;
  bool get isLoadingModel => _isLoadingModel;
  bool get isDownloading => _isDownloading;
  double get downloadProgress => _downloadProgress;
  int get downloadedBytes => _downloadedBytes;
  int get totalBytes => _totalBytes;
  String? get downloadingModelName => _downloadingModelName;
  String? get activeModelPath => _activeModelPath;
  String? get activeModelName => _activeModelName;
  String? get lastError => _lastError;

  Future<Directory> getModelsDirectory() async {
    final dir = await getApplicationSupportDirectory();
    final modelsDir = Directory(p.join(dir.path, 'models'));
    if (!await modelsDir.exists()) {
      await modelsDir.create(recursive: true);
    }
    return modelsDir;
  }

  Future<List<LocalModelFileInfo>> listInstalledModels() async {
    try {
      final modelsDir = await getModelsDirectory();
      final files = await modelsDir
          .list()
          .where((e) => e is File && e.path.toLowerCase().endsWith('.gguf'))
          .cast<File>()
          .toList();

      final result = <LocalModelFileInfo>[];
      for (final f in files) {
        final stat = await f.stat();
        result.add(
          LocalModelFileInfo(
            name: _prettyModelName(p.basename(f.path)),
            path: f.path,
            sizeBytes: stat.size,
            isActive: f.path == _activeModelPath,
          ),
        );
      }
      result.sort((a, b) => a.name.compareTo(b.name));
      return result;
    } catch (e) {
      _logger.warning('Failed to list local models: $e');
      return [];
    }
  }

  /// Initialize the on-device LLM engine if a GGUF model is installed.
  Future<void> initialize({String? overrideModelPath}) async {
    if (_isLoadingModel) return;
    if (!isEnabled && overrideModelPath == null) {
      return;
    }

    try {
      final targetPath = overrideModelPath ?? await _resolveTargetModelPath();
      if (targetPath == null || !await File(targetPath).exists()) {
        _logger.info(
          'No local GGUF model installed yet. On-device LLM stays standby until a model is downloaded or loaded.',
        );
        return;
      }

      if (_isInitialized && _activeModelPath == targetPath && _engine != null) {
        return;
      }

      await loadModelFile(targetPath);
    } catch (e) {
      _lastError = e.toString();
      _logger.warning('Failed to initialize local LLM: $e');
      notifyListeners();
    }
  }

  Future<String?> _resolveTargetModelPath() async {
    final savedPath = _prefs?.getString(_prefModelPathKey);
    if (savedPath != null && await File(savedPath).exists()) {
      return savedPath;
    }
    final installed = await listInstalledModels();
    if (installed.isNotEmpty) {
      return installed.first.path;
    }
    return null;
  }

  /// Load a local GGUF model file into the on-device llama.cpp engine.
  Future<bool> loadModelFile(String modelPath) async {
    if (_isLoadingModel) return false;

    final file = File(modelPath);
    if (!await file.exists()) {
      _lastError = 'Model file does not exist: $modelPath';
      notifyListeners();
      return false;
    }

    if (!await _isValidGgufFile(file)) {
      _lastError = 'Invalid GGUF file header in ${p.basename(modelPath)}';
      notifyListeners();
      return false;
    }

    _isLoadingModel = true;
    _lastError = null;
    notifyListeners();

    try {
      await _disposeEngine();

      LlamaEngine engine;
      try {
        engine = await LlamaEngine.load(
          LlamaModel(ModelSource.path(modelPath)),
          params: const ModelParams(
            contextSize: 1024,
            device: ComputeDevice.auto,
          ),
        );
      } catch (autoErr) {
        _logger.info('Auto compute device failed ($autoErr), retrying on CPU...');
        engine = await LlamaEngine.load(
          LlamaModel(ModelSource.path(modelPath)),
          params: const ModelParams(
            contextSize: 1024,
            device: ComputeDevice.cpu,
            gpuLayers: 0,
          ),
        );
      }

      _engine = engine;
      _isInitialized = true;
      _activeModelPath = modelPath;
      _activeModelName = _prettyModelName(p.basename(modelPath));
      await _prefs?.setString(_prefModelPathKey, modelPath);
      await _prefs?.setBool(_prefEnabledKey, true);
      _logger.info('On-device LLM loaded: $_activeModelName');
      return true;
    } catch (e, stack) {
      _isInitialized = false;
      _engine = null;
      _lastError = 'Failed to load model: $e';
      _logger.severe('Failed to load GGUF model', e, stack);
      return false;
    } finally {
      _isLoadingModel = false;
      notifyListeners();
    }
  }

  /// Download one of the curated mobile GGUF models to app storage and load it.
  Future<bool> downloadPresetModel(LocalLlmPreset preset) async {
    if (_isDownloading) return false;

    _isDownloading = true;
    _downloadCancelled = false;
    _downloadProgress = 0.0;
    _downloadedBytes = 0;
    _totalBytes = preset.approxSizeMb * 1024 * 1024;
    _downloadingModelName = preset.name;
    _lastError = null;
    notifyListeners();

    final modelsDir = await getModelsDirectory();
    final finalPath = p.join(modelsDir.path, preset.filename);
    final partFile = File('$finalPath.part');
    IOSink? sink;

    try {
      final existingBytes =
          await partFile.exists() ? await partFile.length() : 0;

      _downloadClient = http.Client();
      final request = http.Request('GET', Uri.parse(preset.downloadUrl));
      if (existingBytes > 0) {
        request.headers['Range'] = 'bytes=$existingBytes-';
      }
      final response = await _downloadClient!.send(request);

      if (response.statusCode == 416 &&
          existingBytes > 0 &&
          await _isValidGgufFile(partFile)) {
        // Partial file already contains full model
        _downloadedBytes = existingBytes;
        _totalBytes = existingBytes;
        _downloadProgress = 1.0;
        notifyListeners();
      } else {
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw Exception('HTTP ${response.statusCode} while downloading model');
        }

        final isResuming = response.statusCode == 206 && existingBytes > 0;
        final contentRange = response.headers['content-range'];
        int? parsedRangeTotal;
        if (contentRange != null) {
          final m = RegExp(r'/(\d+)$').firstMatch(contentRange);
          if (m != null) parsedRangeTotal = int.tryParse(m.group(1)!);
        }

        if (isResuming) {
          _downloadedBytes = existingBytes;
          _totalBytes = parsedRangeTotal ??
              (response.contentLength != null
                  ? existingBytes + response.contentLength!
                  : _totalBytes);
          sink = partFile.openWrite(mode: FileMode.append);
        } else {
          if (existingBytes > 0) {
            await partFile.delete();
          }
          _downloadedBytes = 0;
          _totalBytes = response.contentLength ?? _totalBytes;
          sink = partFile.openWrite();
        }

        if (_totalBytes > 0 && _downloadedBytes > 0) {
          _downloadProgress = (_downloadedBytes / _totalBytes).clamp(0.0, 1.0);
          notifyListeners();
        }

        await for (final chunk in response.stream) {
          if (_downloadCancelled) {
            throw Exception('Download cancelled');
          }
          sink.add(chunk);
          _downloadedBytes += chunk.length;
          if (_totalBytes > 0) {
            _downloadProgress =
                (_downloadedBytes / _totalBytes).clamp(0.0, 1.0);
          }
          notifyListeners();
        }

        await sink.flush();
        await sink.close();
        sink = null;
      }

      if (!await _isValidGgufFile(partFile)) {
        if (await partFile.exists()) {
          await partFile.delete();
        }
        throw Exception('Downloaded file is not a valid GGUF model');
      }

      final targetFile = File(finalPath);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await partFile.rename(finalPath);

      _isDownloading = false;
      _downloadingModelName = null;
      notifyListeners();

      return await loadModelFile(finalPath);
    } catch (e) {
      await sink?.close();
      // Keep .part file on network drops so retry resumes cleanly; delete only on explicit cancel.
      if (_downloadCancelled && await partFile.exists()) {
        await partFile.delete();
      }
      _lastError = _downloadCancelled
          ? 'Download cancelled'
          : '$e (retry will resume downloaded bytes)';
      _logger.warning('Model download failed: $e');
      return false;
    } finally {
      _downloadClient?.close();
      _downloadClient = null;
      _isDownloading = false;
      _downloadingModelName = null;
      notifyListeners();
    }
  }

  void cancelDownload() {
    if (!_isDownloading) return;
    _downloadCancelled = true;
    _downloadClient?.close();
    notifyListeners();
  }

  /// Copy a user-selected GGUF model into app storage and load it.
  Future<bool> importLocalGguf(String sourcePath) async {
    final src = File(sourcePath);
    if (!await src.exists()) {
      _lastError = 'Selected file not found.';
      notifyListeners();
      return false;
    }
    if (!await _isValidGgufFile(src)) {
      _lastError = 'Selected file is not a valid GGUF model.';
      notifyListeners();
      return false;
    }

    final modelsDir = await getModelsDirectory();
    final destPath = p.join(modelsDir.path, p.basename(sourcePath));
    if (sourcePath != destPath) {
      await src.copy(destPath);
    }
    return await loadModelFile(destPath);
  }

  Future<void> deleteModel(String modelPath) async {
    if (_activeModelPath == modelPath) {
      await unloadModel();
      await _prefs?.remove(_prefModelPathKey);
    }
    final f = File(modelPath);
    if (await f.exists()) {
      await f.delete();
    }
    notifyListeners();
  }

  Future<void> unloadModel() async {
    await _disposeEngine();
    _isInitialized = false;
    _activeModelPath = null;
    _activeModelName = null;
    notifyListeners();
  }

  Future<void> setEnabled(bool enabled) async {
    await _prefs?.setBool(_prefEnabledKey, enabled);
    if (!enabled) {
      await _disposeEngine();
      _isInitialized = false;
    } else {
      await initialize();
    }
    notifyListeners();
  }

  Future<void> _disposeEngine() async {
    final engine = _engine;
    _engine = null;
    if (engine != null) {
      try {
        await engine.dispose();
      } catch (e) {
        _logger.fine('Error disposing LlamaEngine: $e');
      }
    }
  }

  static const Map<String, dynamic> _receiptJsonSchema = {
    'type': 'object',
    'properties': {
      'merchant': {'type': ['string', 'null']},
      'amount': {'type': ['number', 'null']},
      'date': {'type': ['string', 'null']},
      'tax': {'type': ['number', 'null']},
      'category': {'type': ['string', 'null']},
    },
    'required': ['merchant', 'amount', 'date'],
  };

  /// Quick sanity prompt against the loaded on-device LLM.
  Future<String> runQuickPrompt(String prompt) async {
    if (!isInitialized) {
      throw StateError('No local LLM model is currently loaded.');
    }
    final completion = await _engine!
        .complete(
          [
            const LlamaChatMessage.fromText(
              role: LlamaChatRole.system,
              text: 'You are a concise, helpful on-device financial assistant.',
            ),
            LlamaChatMessage.fromText(
              role: LlamaChatRole.user,
              text: prompt,
            ),
          ],
          enableThinking: false,
          params: const GenerationParams(
            maxTokens: 64,
            temp: 0.2,
          ),
        )
        .timeout(
          const Duration(seconds: 25),
          onTimeout: () {
            _engine?.cancelGeneration();
            throw TimeoutException('Local LLM test prompt timed out.');
          },
        );
    return completion.text.trim();
  }

  /// Multi-turn grounded assistant completion using the active on-device GGUF engine.
  Future<String> runChatPrompt({
    required String systemContext,
    List<({bool isUser, String text})> history = const [],
    required String userMessage,
  }) async {
    if (!isInitialized) {
      throw StateError('No local LLM model is currently loaded.');
    }
    final messages = <LlamaChatMessage>[
      LlamaChatMessage.fromText(
        role: LlamaChatRole.system,
        text: systemContext,
      ),
      for (final turn in history.take(6))
        LlamaChatMessage.fromText(
          role: turn.isUser ? LlamaChatRole.user : LlamaChatRole.assistant,
          text: turn.text,
        ),
      LlamaChatMessage.fromText(
        role: LlamaChatRole.user,
        text: userMessage,
      ),
    ];

    final completion = await _engine!
        .complete(
          messages,
          enableThinking: false,
          params: const GenerationParams(
            maxTokens: 160,
            temp: 0.25,
          ),
        )
        .timeout(
          const Duration(seconds: 25),
          onTimeout: () {
            _engine?.cancelGeneration();
            throw TimeoutException('On-device LLM chat timed out.');
          },
        );
    return completion.text.trim();
  }

  /// Uses the on-device LLM to suggest plain-English product names for cryptic
  /// POS abbreviations (e.g. "GV WHL MLK" -> "Great Value Whole Milk").
  Future<Map<String, String>> decodeCrypticItems({
    required String merchant,
    required List<String> rawDescriptions,
  }) async {
    if (!isInitialized || !isEnabled || rawDescriptions.isEmpty) {
      return const {};
    }
    try {
      final subset = rawDescriptions.take(6).toList();
      final prompt =
          'Expand abbreviated store receipt item codes from "$merchant" into clear product names. '
          'Return ONLY a JSON object mapping exact input string to plain product name:\n'
          '${jsonEncode(subset)}';

      final completion = await _engine!
          .complete(
            [
              const LlamaChatMessage.fromText(
                role: LlamaChatRole.system,
                text:
                    'You decode abbreviated retail POS receipt product codes into short readable names. Output compact JSON object only.',
              ),
              LlamaChatMessage.fromText(
                role: LlamaChatRole.user,
                text: prompt,
              ),
            ],
            enableThinking: false,
            params: const GenerationParams(
              maxTokens: 160,
              temp: 0.1,
            ),
          )
          .timeout(
            const Duration(seconds: 20),
            onTimeout: () {
              _engine?.cancelGeneration();
              throw TimeoutException('LLM item decoding timed out.');
            },
          );

      final cleaned = completion.text
          .replaceAll(RegExp(r'```json\s*', caseSensitive: false), '')
          .replaceAll('```', '')
          .trim();
      final jsonStr = RegExp(r'\{.*\}', dotAll: true).stringMatch(cleaned);
      if (jsonStr == null) return const {};

      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map) return const {};
      final result = <String, String>{};
      for (final raw in subset) {
        final mapped = decoded[raw]?.toString().trim();
        if (mapped != null &&
            mapped.isNotEmpty &&
            mapped.toUpperCase() != raw.toUpperCase() &&
            mapped.length <= 60) {
          result[raw] = mapped;
        }
      }
      return result;
    } catch (e) {
      _logger.fine('Cryptic item decode skipped: $e');
      return const {};
    }
  }

  /// Uses the active on-device GGUF LLM to classify receipt line items into
  /// short canonical staple groups (e.g. "Great Value Whole Milk" -> "Milk").
  Future<Map<String, String>> classifyItemGroups({
    required List<String> descriptions,
    List<String> existingGroups = const [],
  }) async {
    if (!isInitialized || !isEnabled || descriptions.isEmpty) {
      return const {};
    }
    try {
      final result = <String, String>{};
      final unique = <String>[];
      final seen = <String>{};
      for (final d in descriptions) {
        final clean = d.trim();
        if (clean.isEmpty) continue;
        final lower = clean.toLowerCase();
        if (seen.add(lower)) {
          unique.add(clean);
        }
        if (unique.length >= 16) break;
      }
      if (unique.isEmpty) return const {};

      final hintGroups = existingGroups.take(24).join(', ');
      for (var i = 0; i < unique.length; i += 8) {
        final batch = unique.sublist(i, (i + 8).clamp(0, unique.length));
        final prompt =
            'Group each retail receipt item into a short 1-2 word staple product name '
            '(e.g. "Great Value Whole Milk" -> "Milk", "Foodtown 2% Milk" -> "Milk", '
            '"Organic Honeycrisp Apples" -> "Apples"). '
            '${hintGroups.isNotEmpty ? 'Prefer existing groups when matching: $hintGroups. ' : ''}'
            'Return ONLY a compact JSON object mapping exact input string to canonical group name:\n'
            '${jsonEncode(batch)}';

        final completion = await _engine!
            .complete(
              [
                const LlamaChatMessage.fromText(
                  role: LlamaChatRole.system,
                  text:
                      'You classify receipt items into concise 1-2 word household staple group names so cross-store variants merge together. Output compact JSON object only.',
                ),
                LlamaChatMessage.fromText(
                  role: LlamaChatRole.user,
                  text: prompt,
                ),
              ],
              enableThinking: false,
              params: const GenerationParams(
                maxTokens: 200,
                temp: 0.1,
              ),
            )
            .timeout(
              const Duration(seconds: 25),
              onTimeout: () {
                _engine?.cancelGeneration();
                throw TimeoutException('LLM item group classification timed out.');
              },
            );

        final cleaned = completion.text
            .replaceAll(RegExp(r'```json\s*', caseSensitive: false), '')
            .replaceAll('```', '')
            .trim();
        final jsonStr = RegExp(r'\{.*\}', dotAll: true).stringMatch(cleaned);
        if (jsonStr == null) continue;

        final decoded = jsonDecode(jsonStr);
        if (decoded is! Map) continue;
        for (final raw in batch) {
          final mapped = decoded[raw]?.toString().trim();
          if (mapped != null &&
              mapped.isNotEmpty &&
              mapped.length <= 32 &&
              RegExp(r'[a-zA-Z]').hasMatch(mapped)) {
            result[raw] = mapped;
          }
        }
      }
      return result;
    } catch (e) {
      _logger.fine('Item group classification skipped: $e');
      return const {};
    }
  }

  /// Extract transaction data from receipt/email text using the on-device LLM.
  Future<LLMExtractionResult?> extractFromText(String text) async {
    if (!isInitialized || !isEnabled) {
      _logger.fine('Local LLM not active, skipping LLM extraction.');
      return null;
    }

    try {
      final truncated = text.length > 1000 ? text.substring(0, 1000) : text;
      final engine = _engine!;
      final caps = await engine.capabilities;
      final responseFormat = caps.supportsStructuredOutput
          ? const {
              'type': 'json_schema',
              'json_schema': {'schema': _receiptJsonSchema},
            }
          : null;

      final completion = await engine
          .complete(
            [
              const LlamaChatMessage.fromText(
                role: LlamaChatRole.system,
                text:
                    'Extract receipt fields into compact single-line JSON only.',
              ),
              LlamaChatMessage.fromText(
                role: LlamaChatRole.user,
                text: _buildPrompt(truncated),
              ),
            ],
            enableThinking: false,
            responseFormat: responseFormat,
            params: const GenerationParams(
              maxTokens: 96,
              temp: 0.1,
              topK: 40,
            ),
          )
          .timeout(
            const Duration(seconds: 25),
            onTimeout: () {
              engine.cancelGeneration();
              throw TimeoutException('On-device LLM extraction timed out.');
            },
          );

      return _parseLLMResponse(completion.text);
    } catch (e) {
      _logger.warning('On-device LLM extraction failed: $e');
      return null;
    }
  }

  String _buildPrompt(String text) {
    return '''
Extract receipt details as compact JSON with keys "merchant" (string or null), "amount" (final total number or null), "date" ("YYYY-MM-DD" or null), "tax" (number or null), "category" (one of Groceries, Food & Dining, Transportation, Shopping, Utilities & Bills, Entertainment & Subscriptions, Health & Personal Care, Other):
$text
''';
  }

  LLMExtractionResult? _parseLLMResponse(String response) {
    try {
      final cleaned = response
          .replaceAll(RegExp(r'```json\s*', caseSensitive: false), '')
          .replaceAll('```', '')
          .trim();
      final jsonMatch = RegExp(r'\{.*\}', dotAll: true).stringMatch(cleaned);
      if (jsonMatch == null) {
        _logger.warning('No JSON found in LLM response: $response');
        return null;
      }

      final Map<String, dynamic> data = jsonDecode(jsonMatch);

      final rawItems = data['items'] as List?;
      final parsedItems = <Map<String, dynamic>>[];
      if (rawItems != null) {
        for (final entry in rawItems) {
          if (entry is Map) {
            final desc = entry['description']?.toString().trim() ?? '';
            final price = _asDouble(entry['price']) ?? 0.0;
            if (desc.isNotEmpty && price >= 0) {
              parsedItems.add({'description': desc, 'price': price});
            }
          }
        }
      }

      final rawCategories = data['categories'];
      String? category;
      if (rawCategories is List && rawCategories.isNotEmpty) {
        category = rawCategories.first?.toString();
      } else if (data['category'] is String) {
        category = data['category'] as String;
      }

      return LLMExtractionResult(
        merchant: data['merchant']?.toString().trim(),
        amount: _asDouble(data['amount']),
        date: data['date'] != null
            ? DateTime.tryParse(data['date'].toString().trim())
            : null,
        currency: data['currency']?.toString().trim(),
        tax: _asDouble(data['tax']),
        items: parsedItems.isEmpty ? null : parsedItems,
        paymentMethod: data['payment_method']?.toString().trim(),
        category: category,
      );
    } catch (e) {
      _logger.warning('Failed to parse LLM response: $e\nResponse: $response');
      return null;
    }
  }

  double? _asDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) {
      return double.tryParse(value.replaceAll(RegExp(r'[^0-9.-]'), ''));
    }
    return null;
  }

  Future<bool> _isValidGgufFile(File file) async {
    try {
      final raf = await file.open();
      try {
        final header = await raf.read(4);
        return header.length == 4 &&
            header[0] == 0x47 &&
            header[1] == 0x47 &&
            header[2] == 0x55 &&
            header[3] == 0x46; // "GGUF"
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  String _prettyModelName(String filename) {
    for (final preset in mobilePresets) {
      if (preset.filename.toLowerCase() == filename.toLowerCase()) {
        return preset.name;
      }
    }
    return filename.replaceAll(RegExp(r'\.gguf$', caseSensitive: false), '');
  }
}

class LLMExtractionResult {
  final String? merchant;
  final double? amount;
  final DateTime? date;
  final String? currency;
  final double? tax;
  final List<Map<String, dynamic>>? items;
  final String? paymentMethod;
  final String? category;

  LLMExtractionResult({
    this.merchant,
    this.amount,
    this.date,
    this.currency,
    this.tax,
    this.items,
    this.paymentMethod,
    this.category,
  });
}
