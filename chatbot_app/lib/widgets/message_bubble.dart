import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../models/message_model.dart';
import 'verification_card.dart';
import 'tool_card.dart';

class MessageBubble extends StatelessWidget {
  final Message message;
  final void Function(Message) onReply;
  final void Function(Message) onEdit;
  final void Function(Message) onCopy;

  const MessageBubble({
    super.key,
    required this.message,
    required this.onReply,
    required this.onEdit,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final isUser = message.isUser;
    final scheme = Theme.of(context).colorScheme;

    return GestureDetector(
      onLongPress: () => _showContextMenu(context),
      child: Align(
        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
        child: Row(
          mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!isUser) ...[
              CircleAvatar(
                radius: 16,
                backgroundColor: scheme.primary,
                child: const Icon(Icons.smart_toy, size: 18, color: Colors.white),
              ),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Column(
                crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  // Badges row
                  if (!isUser) ...[
                    if (message.memoryUsed && !message.webSearchUsed)
                      _badge(Icons.psychology, 'Using your memory', Colors.purple),
                    if (message.webSearchUsed)
                      _badge(Icons.travel_explore, '3 Sources Verified', Colors.blue),
                    if (message.toolResult != null)
                      _badge(message.toolResult!.icon, message.toolResult!.label, message.toolResult!.color),
                  ],

                  // Main bubble
                  Container(
                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
                    decoration: BoxDecoration(
                      color: isUser ? scheme.primary : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(18),
                        topRight: const Radius.circular(18),
                        bottomLeft: Radius.circular(isUser ? 18 : 4),
                        bottomRight: Radius.circular(isUser ? 4 : 18),
                      ),
                      boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 4, offset: const Offset(0, 2))],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(18),
                        topRight: const Radius.circular(18),
                        bottomLeft: Radius.circular(isUser ? 18 : 4),
                        bottomRight: Radius.circular(isUser ? 4 : 18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Reply preview inside bubble
                          if (message.replyTo != null)
                            _ReplyPreview(replyTo: message.replyTo!, isUser: isUser),

                          // Attachments
                          if (message.attachments.isNotEmpty)
                            _AttachmentsWidget(attachments: message.attachments, isUser: isUser),

                          // Text
                          if (!message.isLoading && message.text.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                              child: Text(
                                message.text,
                                style: TextStyle(
                                  color: isUser ? Colors.white : scheme.onSurface,
                                  fontSize: 15,
                                  height: 1.4,
                                ),
                              ),
                            ),

                          if (message.isLoading)
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: _TypingIndicator(),
                            ),

                          // Timestamp + edited
                          if (!message.isLoading)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    DateFormat('hh:mm a').format(message.timestamp),
                                    style: TextStyle(fontSize: 10, color: isUser ? Colors.white60 : Colors.grey),
                                  ),
                                  if (message.isEdited) ...[
                                    const SizedBox(width: 4),
                                    Text('· edited', style: TextStyle(fontSize: 10, color: isUser ? Colors.white54 : Colors.grey)),
                                  ],
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                  // Tool result card
                  if (!isUser && message.toolResult != null)
                    ToolCard(result: message.toolResult!),
                  // Verification + sources below bubble
                  if (!isUser && message.verification != null)
                    VerificationCard(verification: message.verification!),
                  if (!isUser && message.sources.isNotEmpty)
                    _SourcesWidget(sources: message.sources),
                ],
              ),
            ),
            if (isUser) ...[
              const SizedBox(width: 8),
              CircleAvatar(
                radius: 16,
                backgroundColor: scheme.primaryContainer,
                child: Icon(Icons.person, size: 18, color: scheme.onPrimaryContainer),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _badge(IconData icon, String label, Color color) {
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  void _showContextMenu(BuildContext context) {
    final isUser = message.isUser;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 40, height: 4, margin: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2))),
            // Copy
            ListTile(
              leading: const Icon(Icons.copy, color: Colors.blue),
              title: const Text('Copy Text'),
              onTap: () {
                Navigator.pop(context);
                onCopy(message);
              },
            ),
            // Reply
            ListTile(
              leading: const Icon(Icons.reply, color: Colors.green),
              title: const Text('Reply'),
              onTap: () {
                Navigator.pop(context);
                onReply(message);
              },
            ),
            // Edit (only user messages)
            if (isUser)
              ListTile(
                leading: const Icon(Icons.edit, color: Colors.orange),
                title: const Text('Edit Message'),
                onTap: () {
                  Navigator.pop(context);
                  onEdit(message);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

// ─── Reply preview inside bubble ─────────────────────────────────────────────

class _ReplyPreview extends StatelessWidget {
  final Message replyTo;
  final bool isUser;
  const _ReplyPreview({required this.replyTo, required this.isUser});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isUser ? Colors.white.withOpacity(0.2) : Colors.black.withOpacity(0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: isUser ? Colors.white60 : const Color(0xFF6C63FF), width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            replyTo.isUser ? 'You' : 'AI Assistant',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold,
                color: isUser ? Colors.white70 : const Color(0xFF6C63FF)),
          ),
          Text(
            replyTo.text.length > 80 ? '${replyTo.text.substring(0, 80)}...' : replyTo.text,
            style: TextStyle(fontSize: 12, color: isUser ? Colors.white70 : Colors.grey.shade600),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

// ─── Attachments ─────────────────────────────────────────────────────────────

class _AttachmentsWidget extends StatelessWidget {
  final List<Attachment> attachments;
  final bool isUser;
  const _AttachmentsWidget({required this.attachments, required this.isUser});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: attachments.map((att) {
          if (att.type == AttachmentType.image) {
            return ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(att.path),
                width: 200,
                height: 160,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const Icon(Icons.broken_image, size: 48, color: Colors.grey),
              ),
            );
          }
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isUser ? Colors.white.withOpacity(0.2) : Colors.grey.shade100,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.insert_drive_file, size: 20, color: Colors.orange),
                const SizedBox(width: 6),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(att.name,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600,
                            color: isUser ? Colors.white : Colors.black87),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    if (att.sizeBytes != null)
                      Text('${(att.sizeBytes! / 1024).toStringAsFixed(1)} KB',
                          style: TextStyle(fontSize: 10, color: isUser ? Colors.white60 : Colors.grey)),
                  ],
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ─── Sources widget ───────────────────────────────────────────────────────────

class _SourcesWidget extends StatefulWidget {
  final List<Source> sources;
  const _SourcesWidget({required this.sources});

  @override
  State<_SourcesWidget> createState() => _SourcesWidgetState();
}

class _SourcesWidgetState extends State<_SourcesWidget> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      constraints: const BoxConstraints(maxWidth: 320),
      decoration: BoxDecoration(
        color: Colors.blue.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.blue.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.link, size: 14, color: Colors.blue),
                  const SizedBox(width: 4),
                  Text('${widget.sources.length} Source Links',
                      style: const TextStyle(fontSize: 12, color: Colors.blue, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 4),
                  Icon(_expanded ? Icons.expand_less : Icons.expand_more, size: 14, color: Colors.blue),
                ],
              ),
            ),
          ),
          if (_expanded)
            ...widget.sources.map((s) => GestureDetector(
              onTap: () => Clipboard.setData(ClipboardData(text: s.url)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.circle, size: 5, color: Colors.blue),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.title.isEmpty ? s.url : s.title,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: Colors.blue),
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          if (s.snippet.isNotEmpty)
                            Text(s.snippet,
                                style: const TextStyle(fontSize: 11, color: Colors.grey),
                                maxLines: 2, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )),
        ],
      ),
    );
  }
}

// ─── Typing indicator ─────────────────────────────────────────────────────────

class _TypingIndicator extends StatefulWidget {
  const _TypingIndicator();

  @override
  State<_TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<_TypingIndicator> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48, height: 20,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: List.generate(3, (i) => AnimatedBuilder(
          animation: _ctrl,
          builder: (_, __) {
            final p = (_ctrl.value + i * 0.33) % 1.0;
            final s = (p < 0.5 ? 0.6 + p * 0.8 : 1.0 - (p - 0.5) * 0.8).clamp(0.6, 1.0);
            return Transform.scale(
              scale: s,
              child: Container(width: 8, height: 8, decoration: const BoxDecoration(color: Colors.grey, shape: BoxShape.circle)),
            );
          },
        )),
      ),
    );
  }
}
