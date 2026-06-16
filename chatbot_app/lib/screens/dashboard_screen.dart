import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import '../main.dart';
import '../models/message_model.dart';
import '../services/chat_service.dart';
import '../widgets/message_bubble.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with SingleTickerProviderStateMixin {
  // ── State ──────────────────────────────────────────────────────────────────
  final List<Message> _messages = [];
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final ChatService _chatService = ChatService();
  final ImagePicker _imagePicker = ImagePicker();
  final Uuid _uuid = const Uuid();

  bool _isLoading = false;
  bool _isSearching = false;
  bool _sidebarOpen = false;
  int _sidebarTab = 0; // 0 = history, 1 = memory, 2 = tools

  Message? _replyingTo;
  Message? _editingMessage;
  final List<Attachment> _pendingAttachments = [];
  final List<Map<String, String>> _history = [];

  // Sidebar data
  List<Map<String, dynamic>> _chatHistory = [];
  Map<String, dynamic> _memoryData = {};
  bool _loadingSidebar = false;

  // Sources panel (shown when web search runs)
  List<Source> _lastSources = [];
  Verification? _lastVerification;
  bool _sourcePanelOpen = false;

  static const _purple = Color(0xFF6C63FF);

  final _tools = [
    {'icon': Icons.calculate_rounded, 'label': 'Calculator', 'example': 'Calculate 15% of 2500', 'color': _purple},
    {'icon': Icons.wb_sunny_rounded, 'label': 'Weather', 'example': 'Weather in Karachi', 'color': Color(0xFF2196F3)},
    {'icon': Icons.currency_exchange_rounded, 'label': 'Currency', 'example': 'Convert 100 USD to PKR', 'color': Color(0xFF4CAF50)},
    {'icon': Icons.schedule_rounded, 'label': 'Date & Time', 'example': 'What is today\'s date?', 'color': Color(0xFFFF9800)},
    {'icon': Icons.travel_explore, 'label': 'Web Search', 'example': 'Latest AI news today', 'color': Color(0xFF2196F3)},
    {'icon': Icons.description_rounded, 'label': 'Documents', 'example': 'Attach a file to analyze', 'color': Color(0xFF9C27B0)},
  ];

  @override
  void initState() {
    super.initState();
    _addBotWelcome();
  }

  void _addBotWelcome() {
    _messages.add(Message(
      id: _uuid.v4(),
      text: 'Hello! 👋 I\'m your AI assistant with powerful tools.',
      isUser: false,
      timestamp: DateTime.now(),
    ));
  }

  // ── Message send ────────────────────────────────────────────────────────────

  Future<void> _sendMessage(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty && _pendingAttachments.isEmpty) return;
    if (_isLoading) return;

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
        id: _uuid.v4(), text: trimmed, isUser: true,
        timestamp: DateTime.now(), attachments: attachments, replyTo: replyTo,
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

    final searchWords = ['latest', 'recent', 'current', 'today', 'news', 'price', 'weather', 'trending', '2025', '2026'];
    if (searchWords.any((k) => query.toLowerCase().contains(k))) {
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
          toolResult: response.toolResult,
        ));
        if (response.sources.isNotEmpty) {
          _lastSources = response.sources;
          _lastVerification = response.verification;
          _sourcePanelOpen = true;
        }
      });
    } catch (e) {
      setState(() {
        _messages.removeWhere((m) => m.id == loadingId);
        _messages.add(Message(
          id: _uuid.v4(),
          text: 'Error: ${e.toString().replaceAll('Exception: ', '')}',
          isUser: false, timestamp: DateTime.now(),
        ));
      });
    } finally {
      setState(() { _isLoading = false; _isSearching = false; });
      _scrollToBottom();
    }
  }

  // ── Sidebar ─────────────────────────────────────────────────────────────────

  Future<void> _openSidebar(int tab) async {
    setState(() { _sidebarTab = tab; _sidebarOpen = true; _loadingSidebar = true; });
    try {
      if (tab == 0) {
        _chatHistory = await _chatService.getHistory();
      } else if (tab == 1) {
        _memoryData = await _chatService.getMemory();
      }
    } catch (_) {}
    setState(() => _loadingSidebar = false);
  }

  // ── Attachment pickers ───────────────────────────────────────────────────────

  Future<void> _pickImage(ImageSource source) async {
    Navigator.pop(context);
    try {
      final XFile? file = await _imagePicker.pickImage(source: source, imageQuality: 70);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      setState(() {
        _pendingAttachments.add(Attachment(
          name: p.basename(file.path), path: file.path,
          base64: base64Encode(bytes), type: AttachmentType.image, sizeBytes: bytes.length,
        ));
      });
    } catch (e) { _showSnack('Could not pick image'); }
  }

  Future<void> _pickFile() async {
    Navigator.pop(context);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['txt', 'pdf', 'md', 'csv', 'json', 'py', 'dart', 'js', 'html'],
        withData: true, // ensures bytes are loaded on web AND Android
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;

      // Use in-memory bytes (works on web where path is null)
      Uint8List? bytes = file.bytes;
      if (bytes == null && file.path != null) {
        bytes = await File(file.path!).readAsBytes();
      }
      if (bytes == null) {
        _showSnack('Could not read file data');
        return;
      }

      setState(() {
        _pendingAttachments.add(Attachment(
          name: file.name,
          path: file.path ?? '',   // empty string on web, that's fine
          base64: base64Encode(bytes!),
          type: AttachmentType.file,
          sizeBytes: bytes.length,
        ));
      });
    } catch (e) { _showSnack('Could not pick file: $e'); }
  }

  void _showAttachSheet() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => SafeArea(child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2))),
          const Text('Add Attachment', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          ListTile(leading: const Icon(Icons.photo_library, color: _purple),
              title: const Text('Photo Library'), onTap: () => _pickImage(ImageSource.gallery)),
          ListTile(leading: const Icon(Icons.camera_alt, color: Colors.blue),
              title: const Text('Camera'), onTap: () => _pickImage(ImageSource.camera)),
          ListTile(leading: const Icon(Icons.insert_drive_file, color: Colors.orange),
              title: const Text('File (txt, pdf, code...)'), onTap: _pickFile),
        ]),
      )),
    );
  }

  // ── Callbacks ────────────────────────────────────────────────────────────────

  void _onReply(Message msg) => setState(() { _replyingTo = msg; _editingMessage = null; });
  void _onEdit(Message msg) {
    setState(() { _editingMessage = msg; _replyingTo = null; });
    _inputCtrl.text = msg.text;
    _inputCtrl.selection = TextSelection.fromPosition(TextPosition(offset: msg.text.length));
  }
  void _onCopy(Message msg) {
    Clipboard.setData(ClipboardData(text: msg.text));
    _showSnack('Copied to clipboard');
  }
  void _cancelAction() { setState(() { _replyingTo = null; _editingMessage = null; }); _inputCtrl.clear(); }

  void _clearChat() {
    setState(() {
      _messages.clear(); _history.clear(); _pendingAttachments.clear();
      _replyingTo = null; _editingMessage = null;
      _lastSources = []; _lastVerification = null; _sourcePanelOpen = false;
    });
    _addBotWelcome();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(_scrollCtrl.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    });
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  // ── Build ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: scheme.surface,
      body: Row(
        children: [
          // ── Sidebar ───────────────────────────────────────────────────────
          AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeInOut,
            width: _sidebarOpen ? 300 : 0,
            child: _sidebarOpen
                ? _Sidebar(
                    tab: _sidebarTab,
                    loading: _loadingSidebar,
                    history: _chatHistory,
                    memoryData: _memoryData,
                    tools: _tools,
                    onTabChange: (t) => _openSidebar(t),
                    onClose: () => setState(() => _sidebarOpen = false),
                    onClearMemory: () async {
                      await _chatService.clearMemory();
                      setState(() => _memoryData = {});
                      _showSnack('Memory cleared');
                    },
                    onToolTap: (example) {
                      setState(() => _sidebarOpen = false);
                      _inputCtrl.text = example;
                    },
                    isDark: isDark,
                  )
                : const SizedBox.shrink(),
          ),

          // ── Main content ──────────────────────────────────────────────────
          Expanded(
            child: Column(
              children: [
                _buildAppBar(scheme, isDark),
                if (_isSearching) _buildSearchBanner(),

                // Sources panel
                if (_sourcePanelOpen && _lastSources.isNotEmpty)
                  _SourcesPanel(
                    sources: _lastSources,
                    verification: _lastVerification,
                    onClose: () => setState(() => _sourcePanelOpen = false),
                  ),

                // Messages
                Expanded(
                  child: ListView.builder(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                    itemCount: _messages.length,
                    itemBuilder: (_, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: MessageBubble(
                        message: _messages[i],
                        onReply: _onReply,
                        onEdit: _onEdit,
                        onCopy: _onCopy,
                      ),
                    ),
                  ),
                ),

                if (_messages.length <= 1) _buildSuggestions(scheme),
                if (_replyingTo != null || _editingMessage != null) _buildActionBanner(),
                if (_pendingAttachments.isNotEmpty) _buildAttachPreview(),
                _buildInputBar(scheme),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppBar(ColorScheme scheme, bool isDark) {
    return Container(
      padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top, left: 8, right: 8, bottom: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [_purple, _purple.withAlpha(200)],
          begin: Alignment.topLeft, end: Alignment.bottomRight,
        ),
        boxShadow: [BoxShadow(color: _purple.withAlpha(60), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Row(
        children: [
          // Sidebar toggle
          IconButton(
            icon: Icon(_sidebarOpen ? Icons.close : Icons.menu_rounded, color: Colors.white),
            onPressed: () => _sidebarOpen ? setState(() => _sidebarOpen = false) : _openSidebar(0),
          ),
          const SizedBox(width: 4),
          // Logo
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: Colors.white.withAlpha(50), shape: BoxShape.circle),
            child: const Icon(Icons.smart_toy_rounded, color: Colors.white, size: 22),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('AI Assistant', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                Text('Tools · Memory · Verified Search', style: TextStyle(color: Colors.white70, fontSize: 11)),
              ],
            ),
          ),

          // Sidebar quick buttons
          _appBarBtn(Icons.history_rounded, 'History', () => _openSidebar(0)),
          _appBarBtn(Icons.psychology_rounded, 'Memory', () => _openSidebar(1)),
          _appBarBtn(Icons.build_circle_rounded, 'Tools', () => _openSidebar(2)),
          _appBarBtn(Icons.dark_mode_rounded, 'Theme',
              () => ChatbotApp.of(context).toggleTheme()),
          _appBarBtn(Icons.delete_outline_rounded, 'Clear', _clearChat),
        ],
      ),
    );
  }

  Widget _appBarBtn(IconData icon, String tip, VoidCallback onTap) => Tooltip(
    message: tip,
    child: IconButton(
      icon: Icon(icon, color: Colors.white, size: 22),
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
    ),
  );

  Widget _buildSearchBanner() => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
    color: Colors.blue.withAlpha(26),
    child: const Row(children: [
      SizedBox(width: 14, height: 14,
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.blue)),
      SizedBox(width: 8),
      Text('Searching & verifying 3 sources...', style: TextStyle(color: Colors.blue, fontSize: 13, fontWeight: FontWeight.w500)),
    ]),
  );

  Widget _buildSuggestions(ColorScheme scheme) => SizedBox(
    height: 42,
    child: ListView(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      scrollDirection: Axis.horizontal,
      children: [
        _chip('🧮 Calculate 15% of 2500', scheme),
        _chip('🌤️ Weather in London', scheme),
        _chip('💱 Convert 100 USD to EUR', scheme),
        _chip('📅 What day is today?', scheme),
        _chip('🔍 Latest AI news', scheme),
      ],
    ),
  );

  Widget _chip(String text, ColorScheme scheme) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ActionChip(
      label: Text(text, style: const TextStyle(fontSize: 12)),
      onPressed: () => _sendMessage(text.substring(3)),
      backgroundColor: scheme.primaryContainer,
    ),
  );

  Widget _buildActionBanner() {
    final isEdit = _editingMessage != null;
    final msg = isEdit ? _editingMessage! : _replyingTo!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: isEdit ? Colors.orange.withAlpha(26) : Colors.green.withAlpha(26),
      child: Row(children: [
        Icon(isEdit ? Icons.edit : Icons.reply, size: 18,
            color: isEdit ? Colors.orange : Colors.green),
        const SizedBox(width: 8),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(isEdit ? 'Editing message' : 'Replying to ${msg.isUser ? "yourself" : "AI"}',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold,
                    color: isEdit ? Colors.orange : Colors.green)),
            Text(msg.text.length > 60 ? '${msg.text.substring(0, 60)}...' : msg.text,
                style: const TextStyle(fontSize: 12, color: Colors.grey),
                maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        )),
        IconButton(icon: const Icon(Icons.close, size: 18), onPressed: _cancelAction),
      ]),
    );
  }

  Widget _buildAttachPreview() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    color: Colors.grey.withAlpha(20),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: _pendingAttachments.map((att) => Container(
          margin: const EdgeInsets.only(right: 8),
          child: Stack(children: [
            att.type == AttachmentType.image
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(File(att.path), width: 52, height: 52, fit: BoxFit.cover))
                : Container(
                    width: 52, height: 52,
                    decoration: BoxDecoration(color: Colors.orange.withAlpha(26), borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.insert_drive_file, color: Colors.orange)),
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
          ]),
        )).toList(),
      ),
    ),
  );

  Widget _buildInputBar(ColorScheme scheme) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: scheme.surface,
      boxShadow: [BoxShadow(color: Colors.black.withAlpha(15), blurRadius: 8, offset: const Offset(0, -2))],
    ),
    child: SafeArea(
      child: Row(children: [
        IconButton(
          icon: const Icon(Icons.attach_file_rounded),
          color: _purple,
          onPressed: _showAttachSheet,
        ),
        Expanded(
          child: TextField(
            controller: _inputCtrl,
            maxLines: 4, minLines: 1,
            textInputAction: TextInputAction.send,
            onSubmitted: _sendMessage,
            decoration: InputDecoration(
              hintText: _editingMessage != null ? 'Edit message...'
                  : _replyingTo != null ? 'Write a reply...' : 'Ask anything...',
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
          backgroundColor: _editingMessage != null ? Colors.orange
              : _isLoading ? Colors.grey : _purple,
          child: _isLoading
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Icon(_editingMessage != null ? Icons.check : Icons.send_rounded, color: Colors.white),
        ),
      ]),
    ),
  );

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }
}

// ─── Sidebar ──────────────────────────────────────────────────────────────────

class _Sidebar extends StatelessWidget {
  final int tab;
  final bool loading;
  final List<Map<String, dynamic>> history;
  final Map<String, dynamic> memoryData;
  final List<Map<String, dynamic>> tools;
  final void Function(int) onTabChange;
  final VoidCallback onClose;
  final VoidCallback onClearMemory;
  final void Function(String) onToolTap;
  final bool isDark;

  const _Sidebar({
    required this.tab, required this.loading, required this.history,
    required this.memoryData, required this.tools, required this.onTabChange,
    required this.onClose, required this.onClearMemory, required this.onToolTap,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 300,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(right: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        children: [
          // Header with tabs
          Container(
            padding: EdgeInsets.only(
              top: MediaQuery.of(context).padding.top + 8, left: 12, right: 8, bottom: 0),
            color: const Color(0xFF6C63FF),
            child: Column(
              children: [
                Row(children: [
                  const Icon(Icons.dashboard_rounded, color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                  const Text('Dashboard', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  IconButton(icon: const Icon(Icons.close, color: Colors.white, size: 20), onPressed: onClose),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  _tab(context, 0, Icons.history_rounded, 'History'),
                  _tab(context, 1, Icons.psychology_rounded, 'Memory'),
                  _tab(context, 2, Icons.build_rounded, 'Tools'),
                ]),
              ],
            ),
          ),

          // Content
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : tab == 0 ? _HistoryPanel(history: history)
                    : tab == 1 ? _MemoryPanel(data: memoryData, onClear: onClearMemory)
                        : _ToolsPanel(tools: tools, onTap: onToolTap),
          ),
        ],
      ),
    );
  }

  Widget _tab(BuildContext context, int idx, IconData icon, String label) {
    final active = tab == idx;
    return Expanded(
      child: GestureDetector(
        onTap: () => onTabChange(idx),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? Colors.white : Colors.transparent, width: 2)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 14, color: active ? Colors.white : Colors.white60),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(
                  fontSize: 12, color: active ? Colors.white : Colors.white60,
                  fontWeight: active ? FontWeight.bold : FontWeight.normal)),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryPanel extends StatelessWidget {
  final List<Map<String, dynamic>> history;
  const _HistoryPanel({required this.history});

  @override
  Widget build(BuildContext context) {
    if (history.isEmpty) {
      return const Center(child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(children: [
          Icon(Icons.history, size: 48, color: Colors.grey),
          SizedBox(height: 8),
          Text('No chat history yet.', style: TextStyle(color: Colors.grey)),
        ]),
      ));
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: history.length,
      itemBuilder: (_, i) {
        final msg = history[i];
        final isUser = msg['role'] == 'user';
        return ListTile(
          dense: true,
          leading: CircleAvatar(
            radius: 14,
            backgroundColor: isUser
                ? const Color(0xFF6C63FF).withAlpha(30)
                : Colors.green.withAlpha(30),
            child: Icon(isUser ? Icons.person : Icons.smart_toy,
                size: 14, color: isUser ? const Color(0xFF6C63FF) : Colors.green),
          ),
          title: Text(
            (msg['content'] as String? ?? '').length > 60
                ? '${(msg['content'] as String).substring(0, 60)}...'
                : msg['content'] ?? '',
            style: const TextStyle(fontSize: 12),
            maxLines: 2,
          ),
          subtitle: Text(isUser ? 'You' : 'AI',
              style: TextStyle(fontSize: 11, color: isUser ? const Color(0xFF6C63FF) : Colors.green)),
        );
      },
    );
  }
}

class _MemoryPanel extends StatelessWidget {
  final Map<String, dynamic> data;
  final VoidCallback onClear;
  const _MemoryPanel({required this.data, required this.onClear});

  @override
  Widget build(BuildContext context) {
    final prefs = data['preferences'] as Map<String, dynamic>? ?? {};
    final stats = data['stats'] as Map<String, dynamic>? ?? {};

    return Column(
      children: [
        // Stats
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            _statChip('${stats['total_messages'] ?? 0}', 'Messages', Colors.blue),
            const SizedBox(width: 8),
            _statChip('${stats['saved_facts'] ?? 0}', 'Facts', const Color(0xFF6C63FF)),
            const Spacer(),
            TextButton.icon(
              icon: const Icon(Icons.delete_outline, size: 16, color: Colors.red),
              label: const Text('Clear', style: TextStyle(color: Colors.red, fontSize: 12)),
              onPressed: onClear,
            ),
          ]),
        ),
        const Divider(height: 1),
        if (prefs.isEmpty)
          const Expanded(child: Center(child: Padding(
            padding: EdgeInsets.all(32),
            child: Column(children: [
              Icon(Icons.psychology_alt, size: 48, color: Colors.grey),
              SizedBox(height: 8),
              Text('No memory yet.\nTell me about yourself!',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
            ]),
          )))
        else
          Expanded(
            child: ListView(padding: const EdgeInsets.all(8), children: [
              ...prefs.entries.map((cat) {
                final items = cat.value as Map<String, dynamic>;
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Icon(_catIcon(cat.key), size: 14, color: const Color(0xFF6C63FF)),
                        const SizedBox(width: 6),
                        Text(cat.key.toUpperCase(), style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF6C63FF))),
                      ]),
                      const SizedBox(height: 6),
                      ...items.entries.map((item) => Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Icon(Icons.circle, size: 5, color: Colors.grey),
                          const SizedBox(width: 6),
                          Expanded(child: Text.rich(TextSpan(children: [
                            TextSpan(text: '${item.key}: ', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                            TextSpan(text: item.value.toString(), style: const TextStyle(fontSize: 12, color: Colors.grey)),
                          ]))),
                        ]),
                      )),
                    ]),
                  ),
                );
              }),
            ]),
          ),
      ],
    );
  }

  Widget _statChip(String val, String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    decoration: BoxDecoration(color: color.withAlpha(22), borderRadius: BorderRadius.circular(20)),
    child: Row(children: [
      Text(val, style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 15)),
      const SizedBox(width: 4),
      Text(label, style: TextStyle(color: color, fontSize: 11)),
    ]),
  );

  IconData _catIcon(String c) {
    switch (c) {
      case 'personal': return Icons.person;
      case 'learning': return Icons.school;
      case 'interests': return Icons.favorite;
      case 'goals': return Icons.flag;
      case 'technical': return Icons.code;
      default: return Icons.info;
    }
  }
}

class _ToolsPanel extends StatelessWidget {
  final List<Map<String, dynamic>> tools;
  final void Function(String) onTap;
  const _ToolsPanel({required this.tools, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: tools.length,
      itemBuilder: (_, i) {
        final t = tools[i];
        final color = t['color'] as Color;
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => onTap(t['example'] as String),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: color.withAlpha(26), borderRadius: BorderRadius.circular(10)),
                  child: Icon(t['icon'] as IconData, color: color, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t['label'] as String,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  const SizedBox(height: 2),
                  Text('Try: "${t['example']}"',
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ])),
                Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey.shade400),
              ]),
            ),
          ),
        );
      },
    );
  }
}

// ─── Sources panel ────────────────────────────────────────────────────────────

class _SourcesPanel extends StatefulWidget {
  final List<Source> sources;
  final Verification? verification;
  final VoidCallback onClose;

  const _SourcesPanel({required this.sources, this.verification, required this.onClose});

  @override
  State<_SourcesPanel> createState() => _SourcesPanelState();
}

class _SourcesPanelState extends State<_SourcesPanel> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final v = widget.verification;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      color: Colors.blue.withAlpha(13),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.verified_rounded, size: 16, color: Colors.blue),
            const SizedBox(width: 6),
            Text(
              v != null ? '${v.status} · ${v.confidence} Confidence' : 'Sources',
              style: const TextStyle(fontSize: 13, color: Colors.blue, fontWeight: FontWeight.bold),
            ),
            const Spacer(),
            TextButton(
              onPressed: () => setState(() => _expanded = !_expanded),
              child: Text(_expanded ? 'Hide' : '${widget.sources.length} Sources',
                  style: const TextStyle(fontSize: 12, color: Colors.blue)),
            ),
            IconButton(icon: const Icon(Icons.close, size: 16, color: Colors.grey),
                onPressed: widget.onClose, visualDensity: VisualDensity.compact),
          ]),
          if (_expanded) ...[
            if (v != null && v.agreements.isNotEmpty) ...[
              const Text('✅ Agreements:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.green)),
              ...v.agreements.map((a) => Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 2),
                child: Text('• $a', style: const TextStyle(fontSize: 12)),
              )),
              const SizedBox(height: 4),
            ],
            if (v != null && v.conflicts.isNotEmpty) ...[
              const Text('⚠️ Conflicts:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.orange)),
              ...v.conflicts.map((c) => Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 2),
                child: Text('• $c', style: const TextStyle(fontSize: 12)),
              )),
              const SizedBox(height: 4),
            ],
            ...widget.sources.take(4).map((s) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.link, size: 12, color: Colors.blue),
                const SizedBox(width: 4),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.title.isEmpty ? s.url : s.title,
                      style: const TextStyle(fontSize: 12, color: Colors.blue, fontWeight: FontWeight.w500),
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (s.snippet.isNotEmpty)
                    Text(s.snippet, style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                ])),
              ]),
            )),
          ],
        ],
      ),
    );
  }
}
