import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:pennypilot/src/services/llm_extraction_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CanonicalRule {
  final String groupName;
  final List<RegExp> patterns;
  final RegExp? exclude;

  const _CanonicalRule({
    required this.groupName,
    required this.patterns,
    this.exclude,
  });
}

class ProductAiSortResult {
  final bool usedLocalLlm;
  final int itemsAnalyzed;
  final int updatedCount;
  final String? modelName;

  const ProductAiSortResult({
    required this.usedLocalLlm,
    required this.itemsAnalyzed,
    required this.updatedCount,
    this.modelName,
  });
}

/// Groups store-specific receipt line items (e.g. "Great Value Whole Milk" and
/// "Foodtown 2% Milk") into canonical staple product names ("Milk") using
/// built-in rules, persisted user/AI overrides, and optional on-device GGUF LLM
/// classification.
class ProductGroupingService extends ChangeNotifier {
  static const String _overridesPrefsKey = 'product_group_overrides_v1';
  static const String _manualKeysPrefsKey = 'product_group_manual_keys_v1';

  final SharedPreferences? _prefs;
  final Map<String, String> _overrides = {};
  final Set<String> _manualKeys = {};

  ProductGroupingService([this._prefs]) {
    _load();
  }

  void reload() {
    _overrides.clear();
    _manualKeys.clear();
    _load();
    notifyListeners();
  }

  void _load() {
    final prefs = _prefs;
    if (prefs == null) return;

    final raw = prefs.getString(_overridesPrefsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            final k = normalizeItemKey(key.toString());
            final v = value.toString().trim();
            if (k.isNotEmpty && v.isNotEmpty) {
              _overrides[k] = v;
            }
          });
        }
      } catch (_) {
        // Ignore malformed persisted grouping overrides.
      }
    }

    final manualRaw = prefs.getStringList(_manualKeysPrefsKey);
    if (manualRaw != null) {
      for (final entry in manualRaw) {
        final k = normalizeItemKey(entry);
        if (k.isNotEmpty) _manualKeys.add(k);
      }
    }
  }

  Future<void> _save() async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setString(_overridesPrefsKey, jsonEncode(_overrides));
    await prefs.setStringList(_manualKeysPrefsKey, _manualKeys.toList()..sort());
  }

  static String normalizeItemKey(String description) {
    return description
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Deduplicates item descriptions case-insensitively while preferring
  /// mixed-case labels over all-caps receipt strings.
  static List<String> deduplicateVariants(Iterable<String> descriptions) {
    final byKey = <String, String>{};
    for (final raw in descriptions) {
      final clean = raw.trim();
      if (clean.isEmpty) continue;
      final key = clean.toLowerCase();
      final prev = byKey[key];
      if (prev == null ||
          (prev == prev.toUpperCase() && clean != clean.toUpperCase())) {
        byKey[key] = clean;
      }
    }
    final list = byKey.values.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  /// Filters out receipt footer/greeting lines or standalone prices that were
  /// accidentally captured as [LineItemType.item].
  static bool isLikelyProductDescription(String description) {
    final trimmed = description.trim();
    if (trimmed.length < 2) return false;
    if (!RegExp(r'[a-zA-Z]').hasMatch(trimmed)) return false;

    // Pure prices, currency amounts, percentages, or numeric codes.
    if (RegExp(r'^[\$€£¥₹+\-.,\d\s%()/#*]+$').hasMatch(trimmed)) {
      return false;
    }

    if (_nonProductLinePattern.hasMatch(trimmed)) {
      return false;
    }

    return true;
  }

  static final RegExp _nonProductLinePattern = RegExp(
    r'^(?:'
    r'thank\s*you(?:\s+for\s+shopping(?:\s+with\s+us)?)?|'
    r'thanks(?:\s+for\s+shopping)?|'
    r'have\s+a\s+(?:nice|great|good)\s+day|'
    r'sub[-\s]*total|total|grand\s+total|balance(?:\s+due)?|amount\s+due|'
    r'(?:sales\s+)?tax(?:\s+\d+(?:\.\d+)?%?)?|'
    r'change(?:\s+due)?|cash(?:\s+tendered)?|tender(?:ed)?|'
    r'approved|auth(?:orization)?(?:\s+code)?|ref(?:erence)?\s*#?|'
    r'customer\s+copy|merchant\s+copy|store\s+copy|'
    r'items?\s+sold|total\s+items?|number\s+of\s+items|'
    r'you\s+saved|total\s+savings|member\s+savings|'
    r'visa|mastercard|amex|american\s+express|discover|debit|credit|'
    r'ebt|snap|wic|chip\s+read|swiped|contactless'
    r')[!.:?\s\d*$#-]*$',
    caseSensitive: false,
  );

  static final List<_CanonicalRule> _canonicalRules = [
    _CanonicalRule(
      groupName: 'Ice Cream',
      patterns: [
        RegExp(r'\b(ice\s*cream|gelato|sorbet|ben\s*&?\s*jerry|haagen-?dazs|breyers|talenti)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Chocolate & Candy',
      patterns: [
        RegExp(
            r'\b(milk\s+chocolate|chocolate|candy|hershey|reese.?s|snickers|kit\s*kat|m&m|twix|skittles|gummy|gummies)\b',
            caseSensitive: false),
      ],
      exclude: RegExp(r'\bchocolate\s+milk\b', caseSensitive: false),
    ),
    _CanonicalRule(
      groupName: 'Pet Food',
      patterns: [
        RegExp(
            r'\b(pet\s+food|dog\s+food|cat\s+food|dog\s+treats?|cat\s+treats?|cat\s+litter|milk[-\s]*bone|kibble|purina|pedigree|friskies|blue\s+buffalo)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Cream & Creamer',
      patterns: [
        RegExp(
            r'\b(half\s*(?:&|and)\s*half|heavy\s+cream|whipping\s+cream|sour\s+cream|coffee\s+creamer|creamer|cool\s+whip)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Milk',
      patterns: [
        RegExp(r'\b(milk|mlk|lactaid|fairlife)\b', caseSensitive: false),
      ],
      exclude: RegExp(
        r'\b(milk\s+chocolate|milkshake|milk[-\s]*bone|magnesia|cleanser|lotion|soap)\b',
        caseSensitive: false,
      ),
    ),
    _CanonicalRule(
      groupName: 'Eggs',
      patterns: [
        RegExp(r'\b(eggs?|eggland.?s)\b', caseSensitive: false),
      ],
      exclude: RegExp(
        r'\b(eggplant|eggnog|egg\s*rolls?|egg\s*noodles?)\b',
        caseSensitive: false,
      ),
    ),
    _CanonicalRule(
      groupName: 'Bread',
      patterns: [
        RegExp(
            r'\b(bread|brioche|sourdough|baguette|bagels?|english\s+muffins?|tortillas?|burger\s+buns?|hot\s+dog\s+buns?|croissants?|pita)\b',
            caseSensitive: false),
      ],
      exclude: RegExp(
        r'\b(breadcrumbs?|breaded|gingerbread)\b',
        caseSensitive: false,
      ),
    ),
    _CanonicalRule(
      groupName: 'Peanut Butter & Jam',
      patterns: [
        RegExp(
            r'\b(peanut\s+butter|almond\s+butter|cashew\s+butter|jelly|jam|preserves|nutella|jif|skippy)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Butter',
      patterns: [
        RegExp(r'\b(butter|btr|margarine|ghee|land\s+o\s+lakes|kerrygold)\b',
            caseSensitive: false),
      ],
      exclude: RegExp(
        r'\b(peanut\s+butter|almond\s+butter|cashew\s+butter|body\s+butter|shea\s+butter|butterfinger|buttermilk|butterscotch)\b',
        caseSensitive: false,
      ),
    ),
    _CanonicalRule(
      groupName: 'Cheese',
      patterns: [
        RegExp(
            r'\b(cheese|cheddar|chdr|chz|mozzarella|parmesan|swiss|provolone|gouda|feta|brie|ricotta|monterey|colby)\b',
            caseSensitive: false),
      ],
      exclude: RegExp(r'\b(cheesecake|mac\s*(?:&|and)\s*cheese)\b',
          caseSensitive: false),
    ),
    _CanonicalRule(
      groupName: 'Yogurt',
      patterns: [
        RegExp(r'\b(yogurt|yoghurt|ygrt|kefir|chobani|yoplait|fage|oikos)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Coffee',
      patterns: [
        RegExp(
            r'\b(coffee|coff|espresso|cold\s+brew|k-?cups?|folgers|starbucks|nescafe|peet.?s|lavazza)\b',
            caseSensitive: false),
      ],
      exclude: RegExp(r'\b(coffee\s+filter|coffee\s+maker|coffee\s+table)\b',
          caseSensitive: false),
    ),
    _CanonicalRule(
      groupName: 'Tea',
      patterns: [
        RegExp(r'\b(tea|chai|matcha|lipton|tazo|twinings|bigelow)\b',
            caseSensitive: false),
      ],
      exclude: RegExp(r'\b(tea\s+tree)\b', caseSensitive: false),
    ),
    _CanonicalRule(
      groupName: 'Soda',
      patterns: [
        RegExp(
            r'\b(soda|cola|coke|coca-?cola|pepsi|sprite|fanta|dr\.?\s*pepper|m(?:oun)?t(?:ai)?n\s+dew|ginger\s+ale|root\s+beer|7up|seltzer|sparkling\s+water)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Juice',
      patterns: [
        RegExp(
            r'\b(juice|tropicana|minute\s+maid|simply\s+orange|lemonade|apple\s+cider)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Water',
      patterns: [
        RegExp(
            r'\b(water|spring\s+water|purified\s+water|mineral\s+water|dasani|aquafina|poland\s+spring|fiji|evian|smartwater)\b',
            caseSensitive: false),
      ],
      exclude: RegExp(
        r'\b(watermelon|watercress|waterproof|water\s+filter|sparkling\s+water|coconut\s+water)\b',
        caseSensitive: false,
      ),
    ),
    _CanonicalRule(
      groupName: 'Bananas',
      patterns: [
        RegExp(r'\b(bananas?|bnns?)\b', caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Apples',
      patterns: [
        RegExp(r'\b(apples?|honeycrisp|gala|fuji|granny\s+smith)\b',
            caseSensitive: false),
      ],
      exclude: RegExp(
        r'\b(apple\s+juice|apple\s+cider|pineapple|apple\s+watch|apple\s+pie)\b',
        caseSensitive: false,
      ),
    ),
    _CanonicalRule(
      groupName: 'Berries',
      patterns: [
        RegExp(
            r'\b(strawberr\w*|blueberr\w*|raspberr\w*|blackberr\w*|cranberr\w*|berr(?:y|ies))\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Produce',
      patterns: [
        RegExp(
            r'\b(avocados?|tomato(?:es)?|potato(?:es)?|onions?|garlic|lettuce|spinach|kale|broccoli|carrots?|cucumbers?|bell\s+peppers?|jalapenos?|celery|mushrooms?|lemons?|limes?|oranges?|grapes?|watermelon|cantaloupe|cilantro|parsley|romaine|salad)\b',
            caseSensitive: false),
      ],
      exclude: RegExp(
        r'\b(potato\s+chips?|garlic\s+bread|onion\s+rings?|orange\s+juice|tomato\s+sauce|tomato\s+paste|tomato\s+soup)\b',
        caseSensitive: false,
      ),
    ),
    _CanonicalRule(
      groupName: 'Chicken',
      patterns: [
        RegExp(
            r'\b(chicken|chkn|poultry|rotisserie|chicken\s+breast|chicken\s+thighs?|chicken\s+wings?|drumsticks?)\b',
            caseSensitive: false),
      ],
      exclude: RegExp(
        r'\b(chicken\s+broth|chicken\s+stock|chicken\s+noodle|chicken\s+soup)\b',
        caseSensitive: false,
      ),
    ),
    _CanonicalRule(
      groupName: 'Beef',
      patterns: [
        RegExp(
            r'\b(beef|steak|ground\s+chuck|sirloin|ribeye|roast\s+beef|brisket)\b',
            caseSensitive: false),
      ],
      exclude: RegExp(
        r'\b(beef\s+broth|beef\s+stock|beef\s+jerky)\b',
        caseSensitive: false,
      ),
    ),
    _CanonicalRule(
      groupName: 'Pork & Bacon',
      patterns: [
        RegExp(r'\b(pork|bacon|ham|sausage|chorizo|prosciutto|pepperoni)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Seafood',
      patterns: [
        RegExp(
            r'\b(salmon|tuna|shrimp|tilapia|cod|crab|lobster|seafood|sardines?|halibut|mahi)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Cereal & Oats',
      patterns: [
        RegExp(
            r'\b(cereal|oatmeal|rolled\s+oats|oats|granola|cheerios|corn\s+flakes|frosted\s+flakes|special\s+k)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Rice & Pasta',
      patterns: [
        RegExp(
            r'\b(rice|pasta|spaghetti|penne|macaroni|noodles?|ramen|quinoa|couscous|barilla)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Snacks & Chips',
      patterns: [
        RegExp(
            r'\b(chips|doritos|lay.?s|cheetos|pretzels|popcorn|crackers|goldfish|trail\s+mix|almonds|cashews|peanuts|pistachios|snack)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Paper Towels',
      patterns: [
        RegExp(r'\b(paper\s+towels?|bounty|viva|brawny)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Toilet Paper',
      patterns: [
        RegExp(
            r'\b(toilet\s+paper|bath\s+tissue|charmin|cottonelle|angel\s+soft|scott\s+tissue)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Laundry Detergent',
      patterns: [
        RegExp(
            r'\b(detergent|laundry|tide|gain|persil|downy|fabric\s+softener|dryer\s+sheets?)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Cleaning',
      patterns: [
        RegExp(
            r'\b(bleach|clorox|lysol|disinfect\w*|dish\s+(?:soap|liquid)|dawn|windex|sponge|trash\s+bags?|garbage\s+bags?|cleaner)\b',
            caseSensitive: false),
      ],
      exclude: RegExp(r'\b(beauty|face|facial|skin)\s+cleanser\b',
          caseSensitive: false),
    ),
    _CanonicalRule(
      groupName: 'Skincare & Cleanser',
      patterns: [
        RegExp(
            r'\b(cleanser|moisturizer|lotion|sunscreen|skincare|face\s+wash|cerave|cetaphil|neutrogena)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Soap & Body Wash',
      patterns: [
        RegExp(
            r'\b(body\s+wash|hand\s+soap|bar\s+soap|soap|shampoo|conditioner|deodorant|dove|old\s+spice)\b',
            caseSensitive: false),
      ],
    ),
    _CanonicalRule(
      groupName: 'Toothpaste & Oral Care',
      patterns: [
        RegExp(
            r'\b(toothpaste|toothbrush|mouthwash|dental\s+floss|colgate|crest|oral-?b|listerine)\b',
            caseSensitive: false),
      ],
    ),
  ];

  static final List<String> _storeBrandPrefixes = [
    'great value',
    'gv',
    'foodtown',
    'trader joe\'s',
    'trader joes',
    'kirkland signature',
    'kirkland',
    'member\'s mark',
    'members mark',
    'good & gather',
    'market pantry',
    'up & up',
    'simple truth',
    'private selection',
    'o organics',
    'signature select',
    'bowl & basket',
    'equate',
    'marketside',
    'sam\'s choice',
    'sams choice',
    '365 everyday value',
    'clover valley',
    'kroger',
    'walmart',
    'target',
    'aldi',
    'publix',
    'wegmans',
    'organic',
    'fresh',
  ];

  /// Returns canonical staple group name for [description].
  /// Order of precedence:
  /// 1. Persisted manual or local-AI override for [description] / [rawDescription]
  /// 2. Curated canonical grocery/household staple rules
  /// 3. Fallback store-brand & package-size normalization
  String groupFor(String description, {String? rawDescription}) {
    final norm = normalizeItemKey(description);
    if (norm.isNotEmpty && _overrides.containsKey(norm)) {
      return _overrides[norm]!;
    }
    if (rawDescription != null) {
      final rawNorm = normalizeItemKey(rawDescription);
      if (rawNorm.isNotEmpty && _overrides.containsKey(rawNorm)) {
        return _overrides[rawNorm]!;
      }
    }
    return canonicalFallbackFor(description, rawDescription: rawDescription);
  }

  /// Resolves built-in rule / stripped name without applying user/AI overrides.
  static String canonicalFallbackFor(
    String description, {
    String? rawDescription,
  }) {
    final candidates = [
      description.trim(),
      if (rawDescription != null && rawDescription.trim().isNotEmpty)
        rawDescription.trim(),
    ];

    for (final candidate in candidates) {
      if (candidate.isEmpty) continue;
      for (final rule in _canonicalRules) {
        if (rule.exclude != null && rule.exclude!.hasMatch(candidate)) {
          continue;
        }
        if (rule.patterns.any((p) => p.hasMatch(candidate))) {
          return rule.groupName;
        }
      }
    }

    return _stripBrandAndUnits(description);
  }

  static String _stripBrandAndUnits(String description) {
    var s = description.trim();
    if (s.isEmpty) return 'Other';

    // Remove trailing or embedded package counts/weights like "16 oz", "1 gal", "12 pk", "2.5lb".
    s = s.replaceAll(
      RegExp(
        r'\b\d+(?:\.\d+|/\d+)?\s*(?:fl\s*oz|oz|lb|lbs|kg|g|mg|ml|l|gal|gallon|qt|pt|ct|pk|pack|pcs|pc)\b',
        caseSensitive: false,
      ),
      ' ',
    );
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();

    // Strip leading store brands repeatedly (e.g. "Great Value Organic ...").
    var stripped = true;
    while (stripped) {
      stripped = false;
      final lower = s.toLowerCase();
      for (final brand in _storeBrandPrefixes) {
        if (lower.startsWith('$brand ')) {
          final remainder = s.substring(brand.length).trim();
          if (remainder.length >= 2) {
            s = remainder;
            stripped = true;
            break;
          }
        }
      }
    }

    s = s.replaceAll(RegExp(r'^[-,.\s]+|[-,.\s]+$'), '').trim();
    if (s.isEmpty) {
      s = description.trim();
    }

    return _titleCase(s);
  }

  static String _titleCase(String input) {
    final words = input.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    return words.map((w) {
      if (w.length <= 2 && w.toUpperCase() == w && RegExp(r'[A-Z]').hasMatch(w)) {
        return w;
      }
      if (w.length == 1) return w.toUpperCase();
      return w[0].toUpperCase() + w.substring(1).toLowerCase();
    }).join(' ');
  }

  bool hasOverride(String description) {
    return _overrides.containsKey(normalizeItemKey(description));
  }

  String? getOverride(String description) {
    return _overrides[normalizeItemKey(description)];
  }

  /// All curated + currently overridden canonical group names, sorted A-Z.
  List<String> get knownGroupNames {
    final names = <String>{
      for (final r in _canonicalRules) r.groupName,
      ..._overrides.values,
    }.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return names;
  }

  /// Assigns [description] to [groupName] (e.g. merging an unrecognized item into "Milk").
  Future<void> setGroupOverride(
    String description,
    String groupName, {
    bool isManual = true,
  }) async {
    final key = normalizeItemKey(description);
    final cleanGroup = groupName.trim();
    if (key.isEmpty || cleanGroup.isEmpty) return;
    _overrides[key] = cleanGroup;
    if (isManual) {
      _manualKeys.add(key);
    }
    await _save();
    notifyListeners();
  }

  Future<void> removeGroupOverride(String description) async {
    final key = normalizeItemKey(description);
    final removedOverride = _overrides.remove(key) != null;
    final removedManual = _manualKeys.remove(key);
    if (removedOverride || removedManual) {
      await _save();
      notifyListeners();
    }
  }

  Future<void> clearAllOverrides() async {
    if (_overrides.isEmpty && _manualKeys.isEmpty) return;
    _overrides.clear();
    _manualKeys.clear();
    await _save();
    notifyListeners();
  }

  /// Classifies product items using the local on-device GGUF model if active,
  /// otherwise re-evaluates built-in canonical staple rules.
  Future<ProductAiSortResult> sortWithLocalAi({
    required List<String> descriptions,
    required LLMExtractionService? llmService,
  }) async {
    final uniqueByKey = <String, String>{};
    for (final d in descriptions) {
      final clean = d.trim();
      if (!isLikelyProductDescription(clean)) continue;
      final k = normalizeItemKey(clean);
      uniqueByKey.putIfAbsent(k, () => clean);
    }

    if (uniqueByKey.isEmpty) {
      return const ProductAiSortResult(
        usedLocalLlm: false,
        itemsAnalyzed: 0,
        updatedCount: 0,
      );
    }

    final llmActive =
        llmService != null && llmService.isInitialized && llmService.isEnabled;

    if (llmActive) {
      final toClassify = <String>[];
      for (final entry in uniqueByKey.entries) {
        if (_manualKeys.contains(entry.key)) continue;
        toClassify.add(entry.value);
      }

      if (toClassify.isNotEmpty) {
        final classified = await llmService.classifyItemGroups(
          descriptions: toClassify,
          existingGroups: knownGroupNames,
        );

        var updated = 0;
        classified.forEach((rawDesc, group) {
          final k = normalizeItemKey(rawDesc);
          if (k.isNotEmpty &&
              !_manualKeys.contains(k) &&
              group.trim().isNotEmpty) {
            final cleanGroup = _titleCase(group.trim());
            if (_overrides[k] != cleanGroup) {
              _overrides[k] = cleanGroup;
              updated++;
            }
          }
        });

        if (updated > 0) {
          await _save();
          notifyListeners();
        }
        return ProductAiSortResult(
          usedLocalLlm: true,
          itemsAnalyzed: toClassify.length,
          updatedCount: updated,
          modelName: llmService.activeModelName,
        );
      }

      return ProductAiSortResult(
        usedLocalLlm: true,
        itemsAnalyzed: uniqueByKey.length,
        updatedCount: 0,
        modelName: llmService.activeModelName,
      );
    }

    // Fallback when no GGUF model is active: count items resolved cleanly into
    // canonical staple groups via built-in rules (without touching manual overrides).
    var matchedCanonical = 0;
    for (final entry in uniqueByKey.entries) {
      final group = groupFor(entry.value);
      if (group.toLowerCase() != entry.value.toLowerCase()) {
        matchedCanonical++;
      }
    }
    notifyListeners();
    return ProductAiSortResult(
      usedLocalLlm: false,
      itemsAnalyzed: uniqueByKey.length,
      updatedCount: matchedCanonical,
    );
  }
}
