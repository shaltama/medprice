import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ai/chat_controller.dart';
import '../../data/settings_store.dart';
import '../theme.dart';
import '../widgets/message_bubble.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _scroll = ScrollController();
  final _input = TextEditingController();
  final _focus = FocusNode();
  ChatController? _chat;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final chat = context.read<ChatController>();
    if (!identical(_chat, chat)) {
      _chat?.removeListener(_onChatChanged);
      _chat = chat;
      _chat!.addListener(_onChatChanged);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<ChatController>().refreshDataset();
    });
  }

  void _onChatChanged() {
    if (!mounted) return;
    setState(() {});
    if (_chat?.busy ?? false) _autoScroll();
  }

  void _autoScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final pos = _scroll.position;
      if (pos.maxScrollExtent - pos.pixels > 360) return;
      _scroll.animateTo(
        pos.maxScrollExtent,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send([String? preset]) async {
    final chat = _chat;
    if (chat == null) return;
    final text = preset ?? _input.text;
    if (text.trim().isEmpty) return;
    if (chat.busy) return;
    if (!chat.canSend) {
      _toast('请先在「设置」中配置模型接口（Base URL / API Key）');
      return;
    }
    _input.clear();
    _focus.unfocus();
    await chat.send(text);
    _autoScroll();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
    );
  }

  @override
  void dispose() {
    _chat?.removeListener(_onChatChanged);
    _scroll.dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chat = context.watch<ChatController>();
    final settings = context.watch<SettingsStore>().value;
    final modelShort = settings.model.split('/').last;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('医械智研'),
            const SizedBox(height: 2),
            Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    color: Color(0xFF16A34A),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '本地向量索引 · $modelShort',
                  style: const TextStyle(
                      fontSize: 11, color: Color(0xFF6B7C84), height: 1.2),
                ),
              ],
            ),
          ],
        ),
        actions: [
          if (chat.messages.isNotEmpty)
            IconButton(
              tooltip: '清空对话',
              onPressed: chat.busy ? null : chat.clear,
              icon: const Icon(Icons.delete_outline, size: 21),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          if (!settings.isConfigured) const _ConfigBanner(),
          if ((chat.datasetTotal ?? 0) == 0) const _DataBanner(),
          Expanded(
            child: chat.messages.isEmpty
                ? _EmptyState(onPick: _send)
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.only(top: 6, bottom: 12),
                    itemCount: chat.messages.length,
                    itemBuilder: (_, i) =>
                        MessageBubble(message: chat.messages[i]),
                  ),
          ),
          _Composer(
            controller: _input,
            focusNode: _focus,
            busy: chat.busy,
            useWeb: chat.useWeb,
            webKeyReady: settings.canWebSearch,
            onSend: _send,
            onStop: chat.stop,
            onToggleWeb: (v) {
              if (v && !settings.canWebSearch) {
                _toast('未配置搜索 API Key，联网搜索将不可用（可在设置中填写）');
              }
              chat.toggleWeb(v);
            },
          ),
        ],
      ),
    );
  }
}

class _ConfigBanner extends StatelessWidget {
  const _ConfigBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: const Color(0xFFFDF3E3),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: const Row(
        children: [
          Icon(Icons.key_outlined, size: 16, color: Color(0xFF9A5B00)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              '尚未配置模型接口，请到「设置」页填写 Base URL 与 API Key 后开始问答。',
              style: TextStyle(fontSize: 12, color: Color(0xFF9A5B00)),
            ),
          ),
        ],
      ),
    );
  }
}

class _DataBanner extends StatelessWidget {
  const _DataBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: const Color(0xFFE8F1FB),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: const Row(
        children: [
          Icon(Icons.dataset_outlined, size: 16, color: Color(0xFF1D4E89)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              '本地还没有索引，请到「数据与索引」页导入（快速体验约 3~6 分钟）。',
              style: TextStyle(fontSize: 12, color: Color(0xFF1D4E89)),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onPick});

  final void Function(String) onPick;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
      children: [
        Center(
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: seedColor,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.biotech_outlined,
                color: Colors.white, size: 30),
          ),
        ),
        const SizedBox(height: 16),
        const Center(
          child: Text('问点什么？',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: 6),
        const Center(
          child: Text(
            '18.4 万条医疗设备中标记录已向量化到手机本地，\n检索不出设备，回答不出手机。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, height: 1.6, color: Color(0xFF6B7C84)),
          ),
        ),
        const SizedBox(height: 24),
        ...ChatController.suggestions.map((s) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onPick(s),
                child: PanelCard(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 13),
                  child: Row(
                    children: [
                      const Icon(Icons.arrow_outward,
                          size: 15, color: Color(0xFF0E7490)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(s,
                            style: const TextStyle(fontSize: 13.5, height: 1.4)),
                      ),
                    ],
                  ),
                ),
              ),
            )),
        const SizedBox(height: 8),
        const Center(
          child: Text(
            '提示：金额单位统一为万元；回答会标注样本量与时间范围。',
            style: TextStyle(fontSize: 11, color: Color(0xFF8B9AA2)),
          ),
        ),
      ],
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.busy,
    required this.useWeb,
    required this.webKeyReady,
    required this.onSend,
    required this.onStop,
    required this.onToggleWeb,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool busy;
  final bool useWeb;
  final bool webKeyReady;
  final void Function([String?]) onSend;
  final VoidCallback onStop;
  final ValueChanged<bool> onToggleWeb;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE4EAEE))),
      ),
      padding: EdgeInsets.fromLTRB(
          14, 10, 14, 10 + MediaQuery.of(context).viewPadding.bottom),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => onSend(),
                  decoration: const InputDecoration(
                    hintText: '询问设备价格、品牌差异、预算配置…',
                    hintStyle:
                        TextStyle(fontSize: 13.5, color: Color(0xFF9AA8AF)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _SendButton(busy: busy, onSend: onSend, onStop: onStop),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: busy ? null : () => onToggleWeb(!useWeb),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: useWeb
                        ? const Color(0xFFE8F1FB)
                        : const Color(0xFFF2F5F7),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.public,
                        size: 13,
                        color: useWeb
                            ? const Color(0xFF1D4E89)
                            : const Color(0xFF6B7C84),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        useWeb ? '联网搜索已开启' : '联网搜索',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: useWeb
                              ? const Color(0xFF1D4E89)
                              : const Color(0xFF6B7C84),
                        ),
                      ),
                      if (useWeb && !webKeyReady)
                        const Padding(
                          padding: EdgeInsets.only(left: 4),
                          child: Icon(Icons.warning_amber_rounded,
                              size: 13, color: Color(0xFF9A5B00)),
                        ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              const Text(
                '本地检索 · 不联网也可用',
                style: TextStyle(fontSize: 10.5, color: Color(0xFF9AA8AF)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.busy,
    required this.onSend,
    required this.onStop,
  });

  final bool busy;
  final void Function([String?]) onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 44,
      height: 44,
      child: busy
          ? Material(
              color: const Color(0xFFE7EBEE),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onStop,
                child: const Icon(Icons.stop_rounded,
                    size: 22, color: Color(0xFF41535C)),
              ),
            )
          : FilledButton(
              style: FilledButton.styleFrom(
                padding: EdgeInsets.zero,
                shape: const CircleBorder(),
              ),
              onPressed: () => onSend(),
              child: const Icon(Icons.arrow_upward, size: 20),
            ),
    );
  }
}
