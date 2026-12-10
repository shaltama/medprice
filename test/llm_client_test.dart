import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:medprice_rag/ai/llm_client.dart';
import 'package:medprice_rag/data/settings_store.dart';

void main() {
  group('LlmClient.listModels', () {
    test('OpenAI 风格 {data:[{id}]}', () async {
      final client = LlmClient(
        client: MockClient((req) async {
          expect(req.url.toString(), 'https://api.x.com/v1/models');
          expect(req.headers['Authorization'], 'Bearer k');
          return http.Response(
            jsonEncode({
              'object': 'list',
              'data': [
                {'id': 'b-model'},
                {'id': 'a-model'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final models = await client.listModels(
        baseUrl: 'https://api.x.com/v1/',
        apiKey: 'k',
      );
      expect(models, ['a-model', 'b-model']);
    });

    test('Ollama 风格 {models:[{name}]}', () async {
      final client = LlmClient(
        client: MockClient((_) async => http.Response(
              jsonEncode({
                'models': [
                  {'name': 'qwen2.5:7b'},
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            )),
      );
      final models = await client.listModels(
        baseUrl: 'http://127.0.0.1:11434/v1',
        apiKey: '',
      );
      expect(models, ['qwen2.5:7b']);
    });

    test('直接数组', () async {
      final client = LlmClient(
        client: MockClient((_) async => http.Response(
              jsonEncode(['m1', 'm2']),
              200,
              headers: {'content-type': 'application/json'},
            )),
      );
      expect(
        await client.listModels(baseUrl: 'https://a/v1', apiKey: 'k'),
        ['m1', 'm2'],
      );
    });

    test('HTTP 401 映射为可读错误', () async {
      final client = LlmClient(
        client: MockClient((_) async => http.Response(
              jsonEncode({
                'error': {'message': 'Invalid token'}
              }),
              401,
              headers: {'content-type': 'application/json'},
            )),
      );
      await expectLater(
        client.listModels(baseUrl: 'https://a/v1', apiKey: 'bad'),
        throwsA(isA<ApiException>().having(
            (e) => e.message, 'message', contains('API Key 无效'))),
      );
    });
  });

  group('ApiPreset / AppSettings', () {
    test('按 Base URL 识别预设', () {
      expect(ApiPreset.fromBaseUrl('https://api.siliconflow.cn/v1'),
          ApiPreset.siliconflow);
      expect(ApiPreset.fromBaseUrl('https://api.deepseek.com/v1/'),
          ApiPreset.deepseek);
      expect(ApiPreset.fromBaseUrl('http://127.0.0.1:11434/v1'),
          ApiPreset.ollama);
      expect(ApiPreset.fromBaseUrl('https://my-proxy.example.com/v1'),
          ApiPreset.custom);
      expect(ApiPreset.fromBaseUrl(''), ApiPreset.custom);
    });

    test('本地服务不强制 API Key', () {
      const local = AppSettings(baseUrl: 'http://192.168.1.9:11434/v1');
      expect(local.needsApiKey, isFalse);
      expect(local.isConfigured, isTrue);

      const remote = AppSettings(baseUrl: 'https://api.deepseek.com/v1');
      expect(remote.needsApiKey, isTrue);
      expect(remote.isConfigured, isFalse);
      expect(remote.copyWith(apiKey: 'sk-1').isConfigured, isTrue);
    });

    test('预设候选模型可用作离线建议', () {
      expect(AppSettings.hintsForBaseUrl('https://api.deepseek.com/v1'),
          contains('deepseek-chat'));
    });
  });
}
