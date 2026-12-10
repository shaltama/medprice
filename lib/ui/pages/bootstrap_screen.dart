import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/rag_index_service.dart';
import '../../data/record_repository.dart';
import '../pages/home_shell.dart';
import '../theme.dart';

/// 启动页：加载本地向量模型（首次启动需把 24MB 模型复制到沙盒）。
class BootstrapScreen extends StatefulWidget {
  const BootstrapScreen({super.key});

  @override
  State<BootstrapScreen> createState() => _BootstrapScreenState();
}

class _BootstrapScreenState extends State<BootstrapScreen> {
  String _status = '正在加载本地向量模型…';
  String? _error;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    setState(() {
      _error = null;
      _status = '正在加载本地向量模型（首次启动约 5~15 秒）…';
    });
    try {
      final rag = context.read<RagIndexService>();
      await rag.initialize();
      if (!mounted) return;
      setState(() {
        _status = '预热本地索引…';
      });
      final repo = context.read<RecordRepository>();
      await repo.count();
      if (!mounted) return;
      setState(() => _ready = true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return const HomeShell();
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    color: seedColor,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: const Icon(Icons.biotech_outlined,
                      color: Colors.white, size: 38),
                ),
                const SizedBox(height: 20),
                const Text(
                  '医械智研',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                const Text(
                  '本地向量索引 · 医疗设备中标价格智能问答',
                  style: TextStyle(fontSize: 13, color: Color(0xFF5B6B73)),
                ),
                const SizedBox(height: 36),
                if (_error == null) ...[
                  const LinearProgressIndicator(minHeight: 4),
                  const SizedBox(height: 16),
                  Text(
                    _status,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12.5, color: Color(0xFF5B6B73)),
                  ),
                ] else ...[
                  PanelCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.error_outline, color: Color(0xFFB3261E)),
                            SizedBox(width: 8),
                            Text('本地引擎初始化失败',
                                style: TextStyle(fontWeight: FontWeight.w600)),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _error!,
                          style: const TextStyle(fontSize: 12.5, height: 1.5),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          '常见原因：模型文件缺失或哈希不匹配、设备内存不足。'
                          '请确认 assets/mobile_rag/ 下 model.onnx、tokenizer.json、'
                          'model-pack.json 三个文件齐全。',
                          style: TextStyle(fontSize: 12, color: Color(0xFF5B6B73)),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _init,
                            child: const Text('重试'),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: TextButton(
                            onPressed: () => setState(() => _ready = true),
                            child: const Text('先进入应用（仅使用结构化统计）'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
