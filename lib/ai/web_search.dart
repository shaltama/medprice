import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/settings_store.dart';

class WebSource {
  final String title;
  final String url;
  final String snippet;
  final String site;

  const WebSource({
    required this.title,
    required this.url,
    required this.snippet,
    this.site = '',
  });
}

/// 联网搜索：支持博查 / Tavily / Serper 三种接口，统一返回结构。
class WebSearchService {
  WebSearchService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  void close() => _client.close();

  Future<List<WebSource>> search({
    required String query,
    required SearchProvider provider,
    required String apiKey,
    int count = 5,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw const WebSearchException('未配置联网搜索的 API Key');
    }
    return switch (provider) {
      SearchProvider.bocha => _bocha(query, apiKey, count),
      SearchProvider.tavily => _tavily(query, apiKey, count),
      SearchProvider.serper => _serper(query, apiKey, count),
    };
  }

  Future<List<WebSource>> _bocha(String query, String key, int count) async {
    final resp = await _post(
      'https://api.bochaai.com/v1/web-search',
      headers: {'Authorization': 'Bearer $key'},
      body: {
        'query': query,
        'summary': true,
        'freshness': 'noLimit',
        'count': count,
      },
    );
    final json = _decode(resp);
    final data = json['data'] ?? json;
    final pages = data is Map ? (data['webPages'] ?? data['webpages']) : null;
    final list = pages is Map ? pages['value'] : null;
    if (list is! List) {
      final msg = (json['msg'] ?? json['message'] ?? '博查返回结构异常').toString();
      throw WebSearchException(msg);
    }
    return list
        .whereType<Map>()
        .map((e) => WebSource(
              title: (e['name'] ?? e['title'] ?? '未命名').toString(),
              url: (e['url'] ?? '').toString(),
              snippet: (e['summary'] ?? e['snippet'] ?? '').toString(),
              site: (e['siteName'] ?? '').toString(),
            ))
        .where((e) => e.url.isNotEmpty)
        .toList();
  }

  Future<List<WebSource>> _tavily(String query, String key, int count) async {
    final resp = await _post(
      'https://api.tavily.com/search',
      body: {
        'api_key': key,
        'query': query,
        'max_results': count,
        'search_depth': 'basic',
        'include_answer': false,
        'include_raw_content': false,
      },
    );
    final json = _decode(resp);
    final list = json['results'];
    if (list is! List) {
      throw WebSearchException(
          (json['detail'] ?? json['error'] ?? 'Tavily 返回结构异常').toString());
    }
    return list
        .whereType<Map>()
        .map((e) => WebSource(
              title: (e['title'] ?? '未命名').toString(),
              url: (e['url'] ?? '').toString(),
              snippet: (e['content'] ?? '').toString(),
            ))
        .where((e) => e.url.isNotEmpty)
        .toList();
  }

  Future<List<WebSource>> _serper(String query, String key, int count) async {
    final resp = await _post(
      'https://google.serper.dev/search',
      headers: {'X-API-KEY': key},
      body: {'q': query, 'num': count, 'hl': 'zh-cn', 'gl': 'cn'},
    );
    final json = _decode(resp);
    final list = json['organic'];
    if (list is! List) {
      throw WebSearchException(
          (json['message'] ?? json['error'] ?? 'Serper 返回结构异常').toString());
    }
    return list
        .whereType<Map>()
        .map((e) => WebSource(
              title: (e['title'] ?? '未命名').toString(),
              url: (e['link'] ?? '').toString(),
              snippet: (e['snippet'] ?? '').toString(),
              site: (e['source'] ?? '').toString(),
            ))
        .where((e) => e.url.isNotEmpty)
        .toList();
  }

  Future<http.Response> _post(
    String url, {
    required Map<String, dynamic> body,
    Map<String, String>? headers,
  }) async {
    try {
      final resp = await _client
          .post(
            Uri.parse(url),
            headers: {
              'Content-Type': 'application/json',
              ...?headers,
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 25));
      if (resp.statusCode >= 400) {
        var detail = resp.body;
        try {
          final j = jsonDecode(resp.body);
          if (j is Map) {
            detail = (j['message'] ?? j['msg'] ?? j['error'] ?? detail).toString();
          }
        } catch (_) {}
        throw WebSearchException('搜索服务返回 HTTP ${resp.statusCode}：'
            '${detail.length > 200 ? detail.substring(0, 200) : detail}');
      }
      return resp;
    } on TimeoutException {
      throw const WebSearchException('联网搜索超时，请稍后重试。');
    } on WebSearchException {
      rethrow;
    } on Exception catch (e) {
      throw WebSearchException('联网搜索请求失败：$e');
    }
  }

  Map<String, dynamic> _decode(http.Response resp) {
    final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
    try {
      final v = jsonDecode(text);
      if (v is Map<String, dynamic>) return v;
      throw const WebSearchException('搜索服务返回了非 JSON 对象');
    } on FormatException {
      throw const WebSearchException('搜索服务返回内容无法解析');
    }
  }
}

class WebSearchException implements Exception {
  final String message;
  const WebSearchException(this.message);
  @override
  String toString() => message;
}
