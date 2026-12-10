import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ai/tool_engine.dart';
import '../../ai/chat_controller.dart';

Future<void> showSourcesSheet(BuildContext context, List<SourceRef> sources) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        builder: (ctx, scroll) {
          return ListView.separated(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            itemCount: sources.length + 1,
            separatorBuilder: (_, __) => const Divider(height: 20),
            itemBuilder: (ctx, i) {
              if (i == 0) {
                return Row(
                  children: [
                    const Icon(Icons.link, size: 18),
                    const SizedBox(width: 8),
                    Text('参考来源（${sources.length}）',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600)),
                  ],
                );
              }
              final s = sources[i - 1];
              final isWeb = s.kind == SourceKind.web;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: isWeb
                              ? const Color(0xFFE8F1FB)
                              : const Color(0xFFE7F4F1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          s.label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isWeb
                                ? const Color(0xFF1D4E89)
                                : const Color(0xFF0B6B58),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    s.subtitle,
                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7C84)),
                  ),
                  const SizedBox(height: 6),
                  Text(s.snippet,
                      style: const TextStyle(fontSize: 12.5, height: 1.5)),
                  if (isWeb && s.url != null) ...[
                    const SizedBox(height: 6),
                    InkWell(
                      onTap: () => _open(s.url!),
                      child: Text(
                        s.url!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF0E7490),
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          );
        },
      );
    },
  );
}

Future<void> showToolSheet(BuildContext context, ToolTrace t) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(t.displayName),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.summary, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          const Text('调用参数',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F6F8),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(t.argsPreview,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
      ],
    ),
  );
}

Future<void> _open(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}
