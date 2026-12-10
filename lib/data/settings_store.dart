import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SearchProvider { bocha, tavily, serper }

extension SearchProviderX on SearchProvider {
  String get label => switch (this) {
        SearchProvider.bocha => '博查 Bocha（推荐，中文友好）',
        SearchProvider.tavily => 'Tavily（英文/学术更强）',
        SearchProvider.serper => 'Serper（Google 结果）',
      };

  String get short => switch (this) {
        SearchProvider.bocha => '博查',
        SearchProvider.tavily => 'Tavily',
        SearchProvider.serper => 'Serper',
      };

  String get keyHint => switch (this) {
        SearchProvider.bocha => '在 open.bocha.cn 申请，形如 sk-xxxx',
        SearchProvider.tavily => '在 tavily.com 申请，形如 tvly-xxxx',
        SearchProvider.serper => '在 serper.dev 申请（Google 搜索）',
      };

  static SearchProvider parse(String? s) => SearchProvider.values.firstWhere(
        (e) => e.name == s,
        orElse: () => SearchProvider.bocha,
      );
}


/// 常见 OpenAI 兼容服务商预设，仅用于填充 Base URL 与提示文案。
enum ApiPreset {
  siliconflow(
    label: '硅基流动',
    baseUrl: 'https://api.siliconflow.cn/v1',
    keyHint: 'sk-…（cloud.siliconflow.cn 获取）',
    docsUrl: 'https://cloud.siliconflow.cn',
    models: [
      'deepseek-ai/DeepSeek-V4-Flash',
      'deepseek-ai/DeepSeek-V4-Pro',
      'deepseek-ai/DeepSeek-V3.2-Exp',
    ],
  ),
  deepseek(
    label: 'DeepSeek 官方',
    baseUrl: 'https://api.deepseek.com/v1',
    keyHint: 'sk-…（platform.deepseek.com 获取）',
    docsUrl: 'https://platform.deepseek.com',
    models: ['deepseek-chat', 'deepseek-reasoner'],
  ),
  openai(
    label: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    keyHint: 'sk-…（platform.openai.com 获取）',
    docsUrl: 'https://platform.openai.com/api-keys',
    models: ['gpt-4o', 'gpt-4o-mini', 'gpt-4.1-mini'],
  ),
  openrouter(
    label: 'OpenRouter',
    baseUrl: 'https://openrouter.ai/api/v1',
    keyHint: 'sk-or-…（openrouter.ai 获取）',
    docsUrl: 'https://openrouter.ai/keys',
    models: ['deepseek/deepseek-chat', 'anthropic/claude-3.5-sonnet'],
  ),
  ollama(
    label: '本地 Ollama',
    baseUrl: 'http://127.0.0.1:11434/v1',
    keyHint: '本地服务可留空或填 ollama',
    docsUrl: 'https://ollama.com',
    models: ['qwen2.5:7b', 'deepseek-r1:7b', 'llama3.1:8b'],
  ),
  custom(
    label: '自定义',
    baseUrl: '',
    keyHint: '按服务商要求填写，可留空',
    docsUrl: '',
    models: [],
  );

  const ApiPreset({
    required this.label,
    required this.baseUrl,
    required this.keyHint,
    required this.docsUrl,
    required this.models,
  });

  final String label;
  final String baseUrl;
  final String keyHint;
  final String docsUrl;
  final List<String> models;

  static ApiPreset fromBaseUrl(String url) {
    final u = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (u.isEmpty) return ApiPreset.custom;
    for (final p in ApiPreset.values) {
      if (p.baseUrl.isNotEmpty &&
          p.baseUrl.replaceAll(RegExp(r'/+$'), '') == u) {
        return p;
      }
    }
    if (u.contains('siliconflow')) return ApiPreset.siliconflow;
    if (u.contains('deepseek')) return ApiPreset.deepseek;
    if (u.contains('openai.com')) return ApiPreset.openai;
    if (u.contains('openrouter')) return ApiPreset.openrouter;
    if (u.contains('11434')) return ApiPreset.ollama;
    return ApiPreset.custom;
  }
}

class AppSettings {
  final String apiKey;
  final String baseUrl;
  final String model;
  final double temperature;
  final bool webSearchEnabled;
  final SearchProvider searchProvider;
  final String searchKey;
  final int topK;
  final int tokenBudget;
  final double vectorWeight;
  final double bm25Weight;
  final int maxToolRounds;

  const AppSettings({
    this.apiKey = '',
    this.baseUrl = 'https://api.siliconflow.cn/v1',
    this.model = defaultModel,
    this.temperature = 0.3,
    this.webSearchEnabled = false,
    this.searchProvider = SearchProvider.bocha,
    this.searchKey = '',
    this.topK = 8,
    this.tokenBudget = 2600,
    this.vectorWeight = 0.55,
    this.bm25Weight = 0.45,
    this.maxToolRounds = 4,
  });

  static const defaultModel = 'deepseek-ai/DeepSeek-V4-Flash';

  /// 预设里的常见模型（离线候选）；真正的完整列表用「拉取模型列表」从服务端取。
  static List<String> hintsForBaseUrl(String baseUrl) =>
      ApiPreset.fromBaseUrl(baseUrl).models;

  static const modelOptions = <String, String>{
    'deepseek-ai/DeepSeek-V4-Flash': 'DeepSeek V4 Flash（快、便宜，推荐）',
    'deepseek-ai/DeepSeek-V4-Pro': 'DeepSeek V4 Pro（更强推理，较贵）',
    'deepseek-ai/DeepSeek-V3.2-Exp': 'DeepSeek V3.2 Exp（备选）',
  };

  ApiPreset get preset => ApiPreset.fromBaseUrl(baseUrl);

  static final _localHostRe = RegExp(
    r'(localhost|127\.0\.0\.1|0\.0\.0\.0|10\.\d+\.\d+\.\d+|'
    r'192\.168\.\d+\.\d+|172\.(1[6-9]|2\d|3[01])\.\d+\.\d+)',
  );

  /// 本地/局域网推理服务（Ollama、vLLM、LM Studio、Android 模拟器宿主）通常不需要 Key。
  bool get isLocalEndpoint => _localHostRe.hasMatch(baseUrl);

  bool get needsApiKey => !isLocalEndpoint;

  bool get isConfigured =>
      !needsApiKey || apiKey.trim().isNotEmpty;

  bool get canWebSearch =>
      webSearchEnabled && searchKey.trim().isNotEmpty;

  AppSettings copyWith({
    String? apiKey,
    String? baseUrl,
    String? model,
    double? temperature,
    bool? webSearchEnabled,
    SearchProvider? searchProvider,
    String? searchKey,
    int? topK,
    int? tokenBudget,
    double? vectorWeight,
    double? bm25Weight,
    int? maxToolRounds,
  }) {
    return AppSettings(
      apiKey: apiKey ?? this.apiKey,
      baseUrl: baseUrl ?? this.baseUrl,
      model: model ?? this.model,
      temperature: temperature ?? this.temperature,
      webSearchEnabled: webSearchEnabled ?? this.webSearchEnabled,
      searchProvider: searchProvider ?? this.searchProvider,
      searchKey: searchKey ?? this.searchKey,
      topK: topK ?? this.topK,
      tokenBudget: tokenBudget ?? this.tokenBudget,
      vectorWeight: vectorWeight ?? this.vectorWeight,
      bm25Weight: bm25Weight ?? this.bm25Weight,
      maxToolRounds: maxToolRounds ?? this.maxToolRounds,
    );
  }
}

class SettingsStore extends ChangeNotifier {
  static const _kApiKey = 'api_key';
  static const _kBaseUrl = 'base_url';
  static const _kModel = 'model';
  static const _kTemp = 'temperature';
  static const _kWeb = 'web_search_enabled';
  static const _kProvider = 'search_provider';
  static const _kSearchKey = 'search_key';
  static const _kTopK = 'top_k';
  static const _kBudget = 'token_budget';
  static const _kVec = 'vector_weight';
  static const _kBm25 = 'bm25_weight';
  static const _kRounds = 'max_tool_rounds';

  AppSettings _s = const AppSettings();
  bool _loaded = false;

  AppSettings get value => _s;
  bool get loaded => _loaded;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _s = AppSettings(
      apiKey: p.getString(_kApiKey) ?? '',
      baseUrl: p.getString(_kBaseUrl) ?? 'https://api.siliconflow.cn/v1',
      model: p.getString(_kModel) ?? AppSettings.defaultModel,
      temperature: p.getDouble(_kTemp) ?? 0.3,
      webSearchEnabled: p.getBool(_kWeb) ?? false,
      searchProvider: SearchProviderX.parse(p.getString(_kProvider)),
      searchKey: p.getString(_kSearchKey) ?? '',
      topK: p.getInt(_kTopK) ?? 8,
      tokenBudget: p.getInt(_kBudget) ?? 2600,
      vectorWeight: p.getDouble(_kVec) ?? 0.55,
      bm25Weight: p.getDouble(_kBm25) ?? 0.45,
      maxToolRounds: p.getInt(_kRounds) ?? 4,
    );
    _loaded = true;
    notifyListeners();
  }

  Future<void> update(AppSettings next) async {
    _s = next;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kApiKey, next.apiKey);
    await p.setString(_kBaseUrl, next.baseUrl);
    await p.setString(_kModel, next.model);
    await p.setDouble(_kTemp, next.temperature);
    await p.setBool(_kWeb, next.webSearchEnabled);
    await p.setString(_kProvider, next.searchProvider.name);
    await p.setString(_kSearchKey, next.searchKey);
    await p.setInt(_kTopK, next.topK);
    await p.setInt(_kBudget, next.tokenBudget);
    await p.setDouble(_kVec, next.vectorWeight);
    await p.setDouble(_kBm25, next.bm25Weight);
    await p.setInt(_kRounds, next.maxToolRounds);
  }
}
