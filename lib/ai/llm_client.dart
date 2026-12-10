import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  final int? statusCode;
  final String message;
  final String? raw;

  const ApiException(this.message, {this.statusCode, this.raw});

  @override
  String toString() => message;
}

class ToolCall {
  final String id;
  final String name;
  final String rawArguments;
  final Map<String, dynamic> arguments;

  const ToolCall({
    required this.id,
    required this.name,
    required this.rawArguments,
    required this.arguments,
  });

  Map<String, dynamic> toMessageJson() => {
        'id': id,
        'type': 'function',
        'function': {'name': name, 'arguments': rawArguments},
      };
}

class ChatResult {
  final String content;
  final String reasoning;
  final List<ToolCall> toolCalls;
  final String finishReason;
  final int? promptTokens;
  final int? completionTokens;
  final bool aborted;

  const ChatResult({
    required this.content,
    required this.reasoning,
    required this.toolCalls,
    required this.finishReason,
    this.promptTokens,
    this.completionTokens,
    this.aborted = false,
  });

  bool get hasToolCalls => toolCalls.isNotEmpty;
}

class _ToolAcc {
  String id = '';
  String name = '';
  final StringBuffer args = StringBuffer();
}

/// OpenAI 兼容协议的流式聊天客户端。
///
/// 只要服务端实现 `POST {baseUrl}/chat/completions` 与 `GET {baseUrl}/models`，
/// 就可以直接使用：硅基流动、DeepSeek 官方、OpenAI、OpenRouter、Moonshot、
/// 本地 Ollama / vLLM / LM Studio 等。
class LlmClient {
  LlmClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  void close() => _client.close();

  /// 拉取服务端可选模型列表（`GET {baseUrl}/models`）。
  ///
  /// 兼容三类返回：
  /// - OpenAI 风格 `{"data": [{"id": "..."}]}`
  /// - 直接数组 `[{"id": "..."}]` 或字符串数组
  /// - Ollama 原生 `{"models": [{"name": "..."}]}`
  Future<List<String>> listModels({
    required String baseUrl,
    required String apiKey,
  }) async {
    final root = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$root/models');
    http.Response resp;
    try {
      resp = await _client
          .get(uri, headers: {
            if (apiKey.trim().isNotEmpty) 'Authorization': 'Bearer $apiKey',
            'Accept': 'application/json',
          })
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const ApiException('拉取模型列表超时，请检查 Base URL 与网络。');
    } on Exception catch (e) {
      throw ApiException('拉取模型列表失败：$e');
    }
    if (resp.statusCode >= 400) {
      throw _mapError(resp.statusCode, utf8.decode(resp.bodyBytes,
          allowMalformed: true));
    }
    final text = utf8.decode(resp.bodyBytes, allowMalformed: true);
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const ApiException('模型列表返回内容不是合法 JSON，请确认 Base URL 指向 OpenAI 兼容接口。');
    }
    final ids = <String>[];
    void take(Object? node) {
      if (node is String) {
        ids.add(node);
      } else if (node is Map) {
        final id = node['id'] ?? node['name'] ?? node['model'];
        if (id is String && id.isNotEmpty) ids.add(id);
      }
    }

    if (decoded is List) {
      decoded.forEach(take);
    } else if (decoded is Map) {
      for (final key in ['data', 'models', 'items', 'results']) {
        final v = decoded[key];
        if (v is List) {
          v.forEach(take);
          break;
        }
      }
    }
    ids.sort();
    return ids;
  }

  Future<ChatResult> chat({
    required String baseUrl,
    required String apiKey,
    required String model,
    required List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>>? tools,
    String? toolChoice,
    double temperature = 0.3,
    int maxTokens = 2600,
    bool stream = true,
    void Function(String delta)? onContent,
    void Function(String delta)? onReasoning,
    bool Function()? shouldStop,
    Duration idleTimeout = const Duration(seconds: 90),
  }) async {
    final uri = Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}/chat/completions');
    final payload = <String, dynamic>{
      'model': model,
      'messages': messages,
      'temperature': temperature,
      'max_tokens': maxTokens,
      'stream': stream,
      if (tools != null && tools.isNotEmpty) 'tools': tools,
      if (toolChoice != null) 'tool_choice': toolChoice,
    };

    final req = http.Request('POST', uri)
      ..headers.addAll({
        'Authorization': 'Bearer $apiKey',
        'Content-Type': 'application/json',
        'Accept': stream ? 'text/event-stream' : 'application/json',
      })
      ..body = jsonEncode(payload);

    http.StreamedResponse resp;
    try {
      resp = await _client.send(req).timeout(const Duration(seconds: 45));
    } on TimeoutException {
      throw const ApiException('连接模型服务超时，请检查 Base URL 与网络后重试。');
    } on Exception catch (e) {
      throw ApiException('网络请求失败：$e');
    }

    if (resp.statusCode >= 400) {
      final body = await resp.stream.bytesToString();
      throw _mapError(resp.statusCode, body);
    }

    if (!stream) {
      final body = await resp.stream.bytesToString();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final choice = (json['choices'] as List?)?.first as Map<String, dynamic>?;
      final msg = choice?['message'] as Map<String, dynamic>?;
      final usage = json['usage'] as Map<String, dynamic>?;
      return ChatResult(
        content: (msg?['content'] as String?) ?? '',
        reasoning: (msg?['reasoning_content'] as String?) ?? '',
        toolCalls: _parseToolCalls(msg?['tool_calls']),
        finishReason: (choice?['finish_reason'] as String?) ?? 'stop',
        promptTokens: usage?['prompt_tokens'] as int?,
        completionTokens: usage?['completion_tokens'] as int?,
      );
    }

    final contentBuf = StringBuffer();
    final reasonBuf = StringBuffer();
    final accs = <int, _ToolAcc>{};
    var finishReason = '';
    int? promptTokens;
    int? completionTokens;
    var aborted = false;

    final lines = resp.stream
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .timeout(idleTimeout);

    try {
      await for (final line in lines) {
        if (shouldStop?.call() ?? false) {
          aborted = true;
          break;
        }
        final trimmed = line.trim();
        if (trimmed.isEmpty || !trimmed.startsWith('data:')) continue;
        final data = trimmed.substring(5).trim();
        if (data == '[DONE]') break;
        Map<String, dynamic> json;
        try {
          json = jsonDecode(data) as Map<String, dynamic>;
        } catch (_) {
          continue;
        }
        if (json['error'] != null) {
          throw ApiException(_errorMessage(json['error']));
        }
        final usage = json['usage'] as Map<String, dynamic>?;
        if (usage != null) {
          promptTokens = usage['prompt_tokens'] as int?;
          completionTokens = usage['completion_tokens'] as int?;
        }
        final choices = json['choices'] as List?;
        if (choices == null || choices.isEmpty) continue;
        final choice = choices.first as Map<String, dynamic>;
        finishReason = (choice['finish_reason'] as String?) ?? finishReason;
        final delta = choice['delta'] as Map<String, dynamic>?;
        if (delta == null) continue;

        final r = delta['reasoning_content'];
        if (r is String && r.isNotEmpty) {
          reasonBuf.write(r);
          onReasoning?.call(r);
        }
        final c = delta['content'];
        if (c is String && c.isNotEmpty) {
          contentBuf.write(c);
          onContent?.call(c);
        }
        final tcs = delta['tool_calls'] as List?;
        if (tcs != null) {
          for (final item in tcs) {
            if (item is! Map) continue;
            final idx = (item['index'] as num?)?.toInt() ?? 0;
            final acc = accs.putIfAbsent(idx, _ToolAcc.new);
            final id = item['id'];
            if (id is String && id.isNotEmpty) acc.id = id;
            final fn = item['function'];
            if (fn is Map) {
              final name = fn['name'];
              if (name is String && name.isNotEmpty) acc.name = name;
              final args = fn['arguments'];
              if (args is String) acc.args.write(args);
            }
          }
        }
      }
    } on TimeoutException {
      throw const ApiException('响应超时（长时间无数据），请重试或降低检索规模。');
    }

    final calls = <ToolCall>[];
    final keys = accs.keys.toList()..sort();
    for (final k in keys) {
      final acc = accs[k]!;
      if (acc.name.isEmpty) continue;
      final raw = acc.args.toString();
      Map<String, dynamic> parsed = const {};
      if (raw.trim().isNotEmpty) {
        try {
          final v = jsonDecode(raw);
          if (v is Map<String, dynamic>) parsed = v;
        } catch (_) {
          parsed = const {};
        }
      }
      calls.add(ToolCall(
        id: acc.id.isEmpty ? 'call_$k' : acc.id,
        name: acc.name,
        rawArguments: raw,
        arguments: parsed,
      ));
    }

    return ChatResult(
      content: contentBuf.toString(),
      reasoning: reasonBuf.toString(),
      toolCalls: calls,
      finishReason: finishReason.isEmpty ? 'stop' : finishReason,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      aborted: aborted,
    );
  }

  List<ToolCall> _parseToolCalls(Object? raw) {
    if (raw is! List) return const [];
    final out = <ToolCall>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final fn = item['function'];
      if (fn is! Map) continue;
      final name = (fn['name'] as String?) ?? '';
      if (name.isEmpty) continue;
      final args = (fn['arguments'] as String?) ?? '{}';
      Map<String, dynamic> parsed = const {};
      try {
        final v = jsonDecode(args);
        if (v is Map<String, dynamic>) parsed = v;
      } catch (_) {}
      out.add(ToolCall(
        id: (item['id'] as String?) ?? 'call_${out.length}',
        name: name,
        rawArguments: args,
        arguments: parsed,
      ));
    }
    return out;
  }

  ApiException _mapError(int code, String body) {
    var detail = body;
    try {
      final json = jsonDecode(body);
      if (json is Map) {
        detail = _errorMessage(json['error'] ?? json['message'] ?? json);
      }
    } catch (_) {}
    final hint = switch (code) {
      400 => '请求格式错误',
      401 => 'API Key 无效或已过期',
      402 => '账户余额不足',
      403 => '无权限访问该模型（可能未实名、未开通或余额/额度限制）',
      404 => '接口或模型不存在，请检查 Base URL 与模型名',
      429 => '请求过于频繁，已被限流',
      >= 500 => '模型服务端异常',
      _ => '请求失败',
    };
    return ApiException('$hint（HTTP $code）：$detail',
        statusCode: code, raw: body);
  }

  String _errorMessage(Object? err) {
    if (err is String) return err;
    if (err is Map) {
      final m = err['message'] ?? err['msg'] ?? err['detail'];
      if (m is String) return m;
      return jsonEncode(err);
    }
    return err?.toString() ?? '未知错误';
  }
}
