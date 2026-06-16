import 'package:flutter/material.dart';
import '../models/message_model.dart';

class VerificationCard extends StatefulWidget {
  final Verification verification;
  const VerificationCard({super.key, required this.verification});

  @override
  State<VerificationCard> createState() => _VerificationCardState();
}

class _VerificationCardState extends State<VerificationCard> {
  bool _expanded = false;

  Color get _statusColor {
    switch (widget.verification.status) {
      case 'Verified': return Colors.green;
      case 'Partially Verified': return Colors.orange;
      default: return Colors.red;
    }
  }

  IconData get _statusIcon {
    switch (widget.verification.status) {
      case 'Verified': return Icons.verified;
      case 'Partially Verified': return Icons.rule;
      default: return Icons.cancel_outlined;
    }
  }

  Color get _confidenceColor {
    switch (widget.verification.confidence) {
      case 'High': return Colors.green;
      case 'Medium': return Colors.orange;
      default: return Colors.red;
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.verification;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      constraints: const BoxConstraints(maxWidth: 320),
      decoration: BoxDecoration(
        color: _statusColor.withOpacity(0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _statusColor.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(_statusIcon, color: _statusColor, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          v.status,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: _statusColor),
                        ),
                        Text(
                          'Confidence: ${v.confidence}',
                          style: TextStyle(fontSize: 11, color: _confidenceColor),
                        ),
                      ],
                    ),
                  ),
                  // Confidence pill
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: _confidenceColor.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '3 Sources',
                      style: TextStyle(fontSize: 10, color: _confidenceColor, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(_expanded ? Icons.expand_less : Icons.expand_more, size: 16, color: Colors.grey),
                ],
              ),
            ),
          ),

          if (_expanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Confidence reason
                  if (v.confidenceReason.isNotEmpty) ...[
                    _label('Why ${v.confidence} Confidence'),
                    Text(v.confidenceReason, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                    const SizedBox(height: 10),
                  ],

                  // Agreements
                  if (v.agreements.isNotEmpty) ...[
                    _label('✅ All Sources Agree'),
                    ...v.agreements.map((a) => _bullet(a, Colors.green)),
                    const SizedBox(height: 10),
                  ],

                  // Conflicts
                  if (v.conflicts.isNotEmpty) ...[
                    _label('⚠️ Conflicting Info'),
                    ...v.conflicts.map((c) => _bullet(c, Colors.orange)),
                    const SizedBox(height: 10),
                  ],

                  // Source summaries
                  _label('📋 Source Summaries'),
                  ...v.sourceSummaries.map((s) => _SourceSummaryTile(summary: s)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
  );

  Widget _bullet(String text, Color color) => Padding(
    padding: const EdgeInsets.only(bottom: 4, left: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.circle, size: 6, color: color),
        const SizedBox(width: 6),
        Flexible(child: Text(text, style: const TextStyle(fontSize: 12))),
      ],
    ),
  );
}

class _SourceSummaryTile extends StatefulWidget {
  final SourceSummary summary;
  const _SourceSummaryTile({required this.summary});

  @override
  State<_SourceSummaryTile> createState() => _SourceSummaryTileState();
}

class _SourceSummaryTileState extends State<_SourceSummaryTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => setState(() => _open = !_open),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.5),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.source, size: 13, color: Colors.blue),
                const SizedBox(width: 4),
                Text(widget.summary.source,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.blue)),
                const Spacer(),
                Icon(_open ? Icons.expand_less : Icons.expand_more, size: 14, color: Colors.grey),
              ],
            ),
            if (_open) ...[
              const SizedBox(height: 4),
              Text(widget.summary.summary,
                  style: const TextStyle(fontSize: 12, color: Colors.black87, height: 1.4)),
            ],
          ],
        ),
      ),
    );
  }
}
