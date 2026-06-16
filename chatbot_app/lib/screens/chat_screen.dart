import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import '../models/message_model.dart';
import '../services/chat_service.dart';
import '../widgets/message_bubble.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final List<Message> _messages = [];
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final ChatService _chatService = ChatService();
  final ImagePicker _imagePicker = ImagePicker();
  final Uuid _uuid = const Uuid();

  bool _isLoading = false;
  bool _isSearching = false;

  // Reply & Edit state
  Message? _replyingTo;
  Message? _editingMessage;

  // Pending attachments
  final List<Attachment> _pendingAttachments = [];

  final List<Map<String, String>> _history = [];

  final List<String> _suggestions = [
    'I am learning Python',
    'Latest AI news today',
    'My name is Rafia',
    'What do you remember about me?',
  ];

  @override
  void initState() {
    super.initState();
    _addBotMessage('Hello! 👋 I\'m your AI assistant.\n\n• 📎 Attach images or files\n• ↩️ Long-press any message to reply or copy\n• ✏️ Long-press your message to edit\n• 🧠 I remember your preferences!');
  }

  void _addBotMessage(String text, {bool webSearchUsed = false, bool memoryUsed = false,
      List<Source> sources = const [], Verification? verification}) {
    setState(() {
      _messages.add(Message(
        id: _uuid.v4(), text: text, isUser: false, timestamp: DateTime.now(),
        webSearchUsed: webSearchUsed, memoryUsed: memoryUsed,
        sources: sources, verification: verification,
      ));
    });
    _scrollToBottom();
  }

  // ─── Send / Edit ───────────────────────────────────────────────────────────

  Future<void> _sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty && _pendingAttachments.isEmpty) return;
    if (_isLoading) return;

    // Edit mode: update existing bubble in place, then re-ask AI (no new user bubble)
    if (_editingMessage != null) {
      final editTarget = _editingMessage!;
      setState(() {
        final idx = _messages.indexWhere((m) => m.id == editTarget.id);
        if (idx != -1) _messages[idx] = editTarget.copyWith(text: trimmed, isEdited: true);
        _editingMessage = null;
        _replyingTo = null;
      });
      _inputCtrl.clear();
      _history.removeWhere((m) => m['role'] == 'user' && m['content'] == editTarget.text);
      await _callAI(trimmed, []);
      return;
    }

    _inputCtrl.clear();
    final attachments = List<Attachment>.from(_pendingAttachments);
    final replyTo = _replyingTo;
    setState(() { _pendingAttachments.clear(); _replyingTo = null; });

    String apiQuery = trimmed;
    if (replyTo != null) {
      apiQuery = 'Replying to: "${replyTo.text.substring(0, replyTo.text.length.clamp(0, 100))}"\n\n$trimmed';
    }

    setState(() {
      _messages.add(Message(
        id: _uuid.v4(), text: trimmed, isUser: true, timestamp: DateTime.now(),
        attachments: attachments, replyTo: replyTo,
      ));
    });
    _scrollToBottom();

    await _callAI(apiQuery, attachments);
  }

  Future<void> _callAI(String query, List<Attachment> attachments) async {
    _history.add({'role': 'user', 'content': query});

    final loadingId = _uuid.v4();
    setState(() {
      _isLoading = true;
      _messages.add(Message(id: loadingId, text: '', isUser: false, timestamp: DateTime.now(), isLoading: true));
    });
    _scrollToBottom();

    final searchKeywords = ['latest', 'recent', 'current', 'today', 'news', 'price', 'weather', 'trending', '2025', '2026'];
    if (searchKeywords.any((k) => query.toLowerCase().contains(k))) {
      setState(() => _isSearching = true);
    }

    try {
      final response = await _chatService.sendMessage(List.from(_history), attachments: attachments);
      _history.add({'role': 'assistant', 'content': response.reply});

      setState(() {
        _messages.removeWhere((m) => m.id == loadingId);
        _messages.add(Message(
          id: _uuid.v4(), text: response.reply, isUser: false, timestamp: DateTime.now(),
          webSearchUsed: response.webSearchUsed, memoryUsed: response.memoryUsed,
          sources: response.sources, verification: response.verification,
        ));
      });
    } catch (e) {
      setState(() {
        _messages.removeWhere((m) => m.id == loadingId);
        _messages.add(Message(
          id: _uuid.v4(),
          text: 'Something went wrong:\n${e.toString().replaceAll('Exception: ', '')}',
          isUser: false, timestamp: DateTime.now(),
        ));
      });
    } finally {
      setState(() { _isLoading = false; _isSearching = false; });
      _scrollToBottom();
    }
  }

  // ─── Attachment pickers ────────────────────────────────────────────────────

  Future<void> _pickImage(ImageSource source) async {
    Navigator.pop(context);
    try {
      final XFile? file = await _imagePicker.pickImage(source: source, imageQuality: 70);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      setState(() {
        _pendingAttachments.add(Attachment(
          name: p.basename(file.path),
          path: file.path,
          base64: base64Encode(bytes),
          type: AttachmentType.image,
          sizeBytes: bytes.length,
        ));
      });
    } catch (e) {
      _showSnack('Could not pick image: $e');
    }
  }

  Future<void> _pickFile() async {
    Navigator.pop(context);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['txt', 'pdf', 'md', 'csv', 'json', 'py', 'dart', 'js', 'html'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      Uint8List? bytes = file.bytes;
      if (bytes == null && file.path != null) {
        bytes = await File(file.path!).readAsBytes();
      }
      if (bytes == null) { _showSnack('Could not read file data'); return; }
      setState(() {
        _pendingAttachments.add(Attachment(
          name: file.name,
          path: file.path ?? '',
          base64: base64Encode(bytes!),
          type: AttachmentType.file,
          sizeBytes: bytes.length,
        ));
      });
    } catch (e) {
      _showSnack('Could not pick file: $e');
    }
  }

  void _showAttachmentSheet() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2))),
              const Text('Add Attachment', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              ListTile(leading: const Icon(Icons.photo_library, color: Colors.purple),
                  title: const Text('Photo Library'),
                  onTap: () => _pickImage(ImageSource.gallery)),
              ListTile(leading: const Icon(Icons.camera_alt, color: Colors.blue),
                  title: const Text('Camera'),
                  onTap: () => _pickImage(ImageSource.camera)),
              ListTile(leading: const Icon(Icons.insert_drive_file, color: Colors.orange),
                  title: const Text('File (txt, pdf, code...)'),
                  onTap: _pickFile),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Reply / Edit / Copy callbacks ─────────────────────────────────────────

  void _onReply(Message msg) {
    setState(() { _replyingTo = msg; _editingMessage = null; });
    _inputCtrl.clear();
    FocusScope.of(context).requestFocus(FocusNode());
  }

  void _onEdit(Message msg) {
    setState(() { _editingMessage = msg; _replyingTo = null; });
    _inputCtrl.text = msg.text;
    _inputCtrl.selection = TextSelection.fromPosition(TextPosition(offset: msg.text.length));
  }

  void _onCopy(Message msg) {
    Clipboard.setData(ClipboardData(text: msg.text));
    _showSnack('Copied to clipboard');
  }

  void _cancelReplyOrEdit() {
    setState(() { _replyingTo = null; _editingMessage = null; });
    _inputCtrl.clear();
  }

  // ─── Helpers ───────────────────────────────────────────────────────────────

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(_scrollCtrl.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    });
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  void _clearChat() {
    setState(() { _messages.clear(); _history.clear(); _pendingAttachments.clear(); _replyingTo = null; _editingMessage = null; });
    _addBotMessage('Chat cleared! Your memory is still saved. 🧠');
  }

  Future<void> _showMemoryPanel() async {
    showDialog(context: context, builder: (_) => const Center(child: CircularProgressIndicator()));
    final memory = await _chatService.getMemory();
    if (!mounted) return;
    Navigator.pop(context);
    final prefs = memory['preferences'] as Map<String, dynamic>? ?? {};
    final stats = memory['stats'] as Map<String, dynamic>? ?? {};
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.6, maxChildSize: 0.9, minChildSize: 0.4, expand: false,
        builder: (_, ctrl) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.psychology, color: Colors.purple),
                const SizedBox(width: 8),
                const Text('Your Memory', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const Spacer(),
                TextButton.icon(
                  icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                  label: const Text('Clear', style: TextStyle(color: Colors.red)),
                  onPressed: () async { await _chatService.clearMemory(); if (mounted) { Navigator.pop(context); _showSnack('Memory cleared!'); } },
                ),
              ]),
              Row(children: [
                _statChip('${stats['total_messages'] ?? 0}', 'Messages', Colors.blue),
                const SizedBox(width: 8),
                _statChip('${stats['saved_facts'] ?? 0}', 'Saved Facts', Colors.purple),
              ]),
              const SizedBox(height: 16),
              if (prefs.isEmpty)
                const Center(child: Padding(padding: EdgeInsets.all(32),
                  child: Column(children: [Icon(Icons.psychology_alt, size: 48, color: Colors.grey), SizedBox(height: 8),
                    Text('No memory yet.\nTell me about yourself!', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey))])))
              else
                Expanded(child: ListView(controller: ctrl, children: prefs.entries.map((cat) {
                  final items = cat.value as Map<String, dynamic>;
                  return Card(margin: const EdgeInsets.only(bottom: 10), child: Padding(padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [Icon(_categoryIcon(cat.key), size: 16, color: Colors.purple), const SizedBox(width: 6),
                        Text(cat.key.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.purple))]),
                      const SizedBox(height: 8),
                      ...items.entries.map((item) => Padding(padding: const EdgeInsets.only(bottom: 4),
                        child: Row(children: [const Icon(Icons.circle, size: 5, color: Colors.grey), const SizedBox(width: 8),
                          Text('${item.key}: ', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          Expanded(child: Text(item.value.toString(), style: const TextStyle(fontSize: 13, color: Colors.grey)))]))),
                    ])));
                }).toList())),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statChip(String value, String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(20)),
    child: Row(children: [Text(value, style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 16)),
      const SizedBox(width: 4), Text(label, style: TextStyle(color: color, fontSize: 12))]),
  );

  IconData _categoryIcon(String category) {
    switch (category) {
      case 'personal': return Icons.person;
      case 'learning': return Icons.school;
      case 'interests': return Icons.favorite;
      case 'goals': return Icons.flag;
      case 'technical': return Icons.code;
      default: return Icons.info;
    }
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: scheme.primary,
        foregroundColor: Colors.white,
        title: Row(children: [
          Container(padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), shape: BoxShape.circle),
              child: const Icon(Icons.smart_toy, size: 22)),
          const SizedBox(width: 10),
          const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('AI Assistant', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            Text('Memory · Search · Verified', style: TextStyle(fontSize: 11, color: Colors.white70)),
          ]),
        ]),
        actions: [
          IconButton(icon: const Icon(Icons.psychology), tooltip: 'View Memory', onPressed: _showMemoryPanel),
          IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Clear chat', onPressed: _clearChat),
        ],
      ),
      body: Column(
        children: [
          // Searching banner
          if (_isSearching)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
              color: Colors.blue.withOpacity(0.1),
              child: const Row(children: [
                SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.blue)),
                SizedBox(width: 8),
                Text('Searching & verifying 3 sources...', style: TextStyle(color: Colors.blue, fontSize: 13, fontWeight: FontWeight.w500)),
              ]),
            ),

          // Messages
          Expanded(
            child: ListView.builder(
              controller: _scrollCtrl,
              padding: const EdgeInsets.all(16),
              itemCount: _messages.length,
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: MessageBubble(
                  message: _messages[i],
                  onReply: _onReply,
                  onEdit: _onEdit,
                  onCopy: _onCopy,
                ),
              ),
            ),
          ),

          if (_messages.length <= 1) _buildSuggestions(),

          // Reply / Edit banner
          if (_replyingTo != null || _editingMessage != null)
            _buildActionBanner(),

          // Pending attachments preview
          if (_pendingAttachments.isNotEmpty)
            _buildAttachmentsPreview(),

          _buildInputBar(scheme),
        ],
      ),
    );
  }

  Widget _buildActionBanner() {
    final isEdit = _editingMessage != null;
    final msg = isEdit ? _editingMessage! : _replyingTo!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: isEdit ? Colors.orange.withOpacity(0.1) : Colors.green.withOpacity(0.1),
        border: Border(top: BorderSide(color: isEdit ? Colors.orange.shade200 : Colors.green.shade200)),
      ),
      child: Row(
        children: [
          Icon(isEdit ? Icons.edit : Icons.reply, size: 18, color: isEdit ? Colors.orange : Colors.green),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(isEdit ? 'Editing message' : 'Replying to ${msg.isUser ? "yourself" : "AI"}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold,
                        color: isEdit ? Colors.orange : Colors.green)),
                Text(msg.text.length > 60 ? '${msg.text.substring(0, 60)}...' : msg.text,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          IconButton(icon: const Icon(Icons.close, size: 18), onPressed: _cancelReplyOrEdit),
        ],
      ),
    );
  }

  Widget _buildAttachmentsPreview() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: Colors.grey.shade50,
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _pendingAttachments.map((att) => Container(
                  margin: const EdgeInsets.only(right: 8),
                  child: Stack(
                    children: [
                      att.type == AttachmentType.image
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(File(att.path), width: 56, height: 56, fit: BoxFit.cover),
                            )
                          : Container(
                              width: 56, height: 56,
                              decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(8)),
                              child: const Icon(Icons.insert_drive_file, color: Colors.orange),
                            ),
                      Positioned(
                        top: -4, right: -4,
                        child: GestureDetector(
                          onTap: () => setState(() => _pendingAttachments.remove(att)),
                          child: Container(
                            decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                            child: const Icon(Icons.close, size: 14, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                )).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSuggestions() {
    return Container(
      height: 44,
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: _suggestions.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) => ActionChip(
          avatar: Icon(i < 2 ? Icons.psychology : Icons.search, size: 14,
              color: Theme.of(context).colorScheme.primary),
          label: Text(_suggestions[i], style: const TextStyle(fontSize: 13)),
          onPressed: () => _sendMessage(_suggestions[i]),
          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
        ),
      ),
    );
  }

  Widget _buildInputBar(ColorScheme scheme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, -2))],
      ),
      child: SafeArea(
        child: Row(
          children: [
            // Attach button
            IconButton(
              icon: const Icon(Icons.attach_file_rounded),
              color: scheme.primary,
              onPressed: _showAttachmentSheet,
            ),
            Expanded(
              child: TextField(
                controller: _inputCtrl,
                maxLines: 4,
                minLines: 1,
                textInputAction: TextInputAction.send,
                onSubmitted: _sendMessage,
                decoration: InputDecoration(
                  hintText: _editingMessage != null
                      ? 'Edit your message...'
                      : _replyingTo != null
                          ? 'Write a reply...'
                          : 'Ask anything...',
                  filled: true,
                  fillColor: scheme.surfaceContainerHighest,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FloatingActionButton.small(
              onPressed: _isLoading ? null : () => _sendMessage(_inputCtrl.text),
              backgroundColor: _editingMessage != null
                  ? Colors.orange
                  : _isLoading ? Colors.grey : scheme.primary,
              child: _isLoading
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Icon(_editingMessage != null ? Icons.check : Icons.send_rounded, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }
}
