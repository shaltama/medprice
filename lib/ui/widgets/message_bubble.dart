import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ai/chat_controller.dart';
import '../../data/models/device_record.dart';
import '../../ai/tool_engine.dart';
import '../pages/detail_table_page.dart';
import 'source_sheet.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({super.key, required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    if (message.role == ChatRole.user) {
      return Padding(
        padding: const EdgeInsets.only(left: 48, right: 16, top: 10, bottom: 6),
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF0E7490),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(14),
                topRight: Radius.circular(14),
                bottomLeft: Radius.circular(14),
                bottomRight: Radius.circular(4),
              ),
            ),
            child: SelectableText(
              message.content,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14.5,
                height: 1.5,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 16, top: 6, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: const Color(0xFFE7F4F1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(Icons.auto_awesome,
                    size: 13, color: Color(0xFF0B6B58)),
              ),
              const SizedBox(width: 8),
              const Text('医械智研',
                  style: TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w600)),
              if (message.streaming) ...[
                const SizedBox(width: 8),
                const SizedBox(
                  width: 10,
                  height: 10,
                  child: CircularProgressIndicator(strokeWidth: 1.6),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          if (message.tools.isNotEmpty) ...[
            _ToolTraces(traces: message.tools),
            const SizedBox(height: 8),
          ],
          if (message.reasoning.trim().isNotEmpty) ...[
            _Reasoning(text: message.reasoning),
            const SizedBox(height: 8),
          ],
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: message.isError ? const Color(0xFFFDF3F2) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: message.isError
                    ? const Color(0xFFF2C9C5)
                    : const Color(0xFFE4EAEE),
              ),
            ),
            child: message.content.trim().isEmpty
                ? const _Typing()
                : MarkdownBody(
                    data: message.content,
                    selectable: true,
                    onTapLink: (text, href, title) async {
                      if (href == null) return;
                      final uri = Uri.tryParse(href);
                      if (uri != null) {
                        await launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    },
                    styleSheet: _markdownStyle(context),
                  ),
          ),
          if (message.detailRows.isNotEmpty) ...[
            const SizedBox(height: 8),
            _DetailRowsCard(
              rows: message.detailRows,
              total: message.detailTotal,
            ),
          ],
          if (message.sources.isNotEmpty) ...[
            const SizedBox(height: 8),
            _SourceChips(sources: message.sources),
          ],
        ],
      ),
    );
  }

  MarkdownStyleSheet _markdownStyle(BuildContext context) {
    return MarkdownStyleSheet(
      p: const TextStyle(fontSize: 14, height: 1.62, color: Color(0xFF1B2B33)),
      h1: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.5),
      h2: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.5),
      h3: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, height: 1.5),
      listBullet: const TextStyle(fontSize: 14, height: 1.6),
      strong: const TextStyle(fontWeight: FontWeight.w700),
      code: const TextStyle(
        fontSize: 12.5,
        fontFamily: 'monospace',
        backgroundColor: Color(0xFFF1F4F6),
      ),
      codeblockDecoration: BoxDecoration(
        color: const Color(0xFFF3F6F8),
        borderRadius: BorderRadius.circular(8),
      ),
      blockquoteDecoration: const BoxDecoration(
        border: Border(left: BorderSide(color: Color(0xFFB9CBD4), width: 3)),
      ),
      blockquotePadding: const EdgeInsets.only(left: 12),
      tableBorder: TableBorder.all(color: const Color(0xFFDCE4E9), width: 1),
      tableColumnWidth: const FlexColumnWidth(),
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      tableHead: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      tableBody: const TextStyle(fontSize: 12, height: 1.45),
      horizontalRuleDecoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFE4EAEE))),
      ),
    );
  }
}

/// 可展开的原始明细：默认展示前 5 条，可跳转到筛选表。
class _DetailRowsCard extends StatelessWidget {
  const _DetailRowsCard({required this.rows, required this.total});

  final List<DeviceRecord> rows;
  final int total;

  @override
  Widget build(BuildContext context) {
    final preview = rows.take(5).toList(growable: false);
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF7FAFB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE1E9EE)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          dense: true,
          leading: const Icon(Icons.table_chart_outlined,
              size: 18, color: Color(0xFF0E7490)),
          title: Text(
            total > rows.length
                ? '原始明细 · 命中 $total 条（已载入 ${rows.length} 条）'
                : '原始明细 · ${rows.length} 条',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          subtitle: const Text('点开可看明细，并可进入筛选表按品牌/型号过滤',
              style: TextStyle(fontSize: 11, color: Color(0xFF6B7C84))),
          children: [
            ...preview.map((r) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 76,
                        child: Text(
                          r.dealDate.isEmpty ? '—' : r.dealDate,
                          style: const TextStyle(
                              fontSize: 11, color: Color(0xFF6B7C84)),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          [
                            r.device.isEmpty ? '—' : r.device,
                            if (r.brand.isNotEmpty) r.brand,
                            if (r.model.isNotEmpty) r.model,
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, height: 1.4),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        r.amountWan == null ? '—' : '${r.amountWan!.toStringAsFixed(1)} 万',
                        style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0B6B58)),
                      ),
                    ],
                  ),
                )),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => DetailTablePage(rows: rows, totalMatched: total),
                  ),
                ),
                icon: const Icon(Icons.filter_alt_outlined, size: 16),
                label: const Text('打开筛选表', style: TextStyle(fontSize: 12.5)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Typing extends StatelessWidget {
  const _Typing();

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        SizedBox(
          width: 12,
          height: 12,
          child: CircularProgressIndicator(strokeWidth: 1.8),
        ),
        SizedBox(width: 10),
        Text('正在分析本地数据…',
            style: TextStyle(fontSize: 13, color: Color(0xFF6B7C84))),
      ],
    );
  }
}

class _ToolTraces extends StatelessWidget {
  const _ToolTraces({required this.traces});

  final List<ToolTrace> traces;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: traces.map((t) {
        final color = t.ok ? const Color(0xFF0B6B58) : const Color(0xFF9A5B00);
        final bg = t.ok ? const Color(0xFFE7F4F1) : const Color(0xFFFDF3E3);
        return InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => showToolSheet(context, t),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(t.ok ? Icons.check_circle_outline : Icons.info_outline,
                    size: 13, color: color),
                const SizedBox(width: 5),
                Text(
                  '${t.displayName} · ${t.summary}',
                  style: TextStyle(fontSize: 11.5, color: color),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _Reasoning extends StatefulWidget {
  const _Reasoning({required this.text});

  final String text;

  @override
  State<_Reasoning> createState() => _ReasoningState();
}

class _ReasoningState extends State<_Reasoning> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF5F7F9),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.psychology_outlined,
                      size: 14, color: Color(0xFF6B7C84)),
                  const SizedBox(width: 6),
                  const Text('思考过程',
                      style: TextStyle(fontSize: 12, color: Color(0xFF6B7C84))),
                  const Spacer(),
                  Icon(_open ? Icons.expand_less : Icons.expand_more,
                      size: 16, color: const Color(0xFF6B7C84)),
                ],
              ),
            ),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: Text(
                widget.text,
                style: const TextStyle(
                    fontSize: 12, height: 1.5, color: Color(0xFF5B6B73)),
              ),
            ),
        ],
      ),
    );
  }
}

class _SourceChips extends StatelessWidget {
  const _SourceChips({required this.sources});

  final List<SourceRef> sources;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        ...sources.take(6).map((s) => InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => showSourcesSheet(context, sources),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFFDCE4E9)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      s.kind == SourceKind.web
                          ? Icons.public
                          : Icons.storage_outlined,
                      size: 12,
                      color: const Color(0xFF6B7C84),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${s.label} ${s.kind == SourceKind.web ? '网页' : '本地'}',
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xFF5B6B73)),
                    ),
                  ],
                ),
              ),
            )),
        if (sources.length > 1)
          InkWell(
            onTap: () => showSourcesSheet(context, sources),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                '全部 ${sources.length} 条来源',
                style: const TextStyle(fontSize: 11, color: Color(0xFF0E7490)),
              ),
            ),
          ),
      ],
    );
  }
}
