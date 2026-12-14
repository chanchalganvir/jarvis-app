import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

void main() => runApp(const JarvisApp());

class JarvisApp extends StatelessWidget {
  const JarvisApp({super.key});

  ThemeData _theme(Brightness b) => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF1F5C73), brightness: b),
      );

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Jarvis',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: const ChatScreen(),
      );
}

class Message {
  Message(this.role, this.text, {this.isError = false});
  final String role;
  final String text;
  final bool isError;
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _storage = const FlutterSecureStorage();
  final _input = TextEditingController();
  final _messages = <Message>[];
  String _url = '', _model = 'qwen3:8b', _key = '';
  bool _waiting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final url = await _storage.read(key: 'url');
    final model = await _storage.read(key: 'model');
    final key = await _storage.read(key: 'key');
    if (!mounted) return;
    setState(() {
      _url = url ?? '';
      _model = model ?? _model;
      _key = key ?? '';
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _waiting) return;
    if (_url.isEmpty) return _openSettings();

    setState(() {
      _messages.add(Message('user', text));
      _waiting = true;
      _input.clear();
    });

    Message reply;
    try {
      final res = await http
          .post(
            Uri.parse('$_url/v1/chat/completions'),
            headers: {
              'Content-Type': 'application/json',
              if (_key.isNotEmpty) 'Authorization': 'Bearer $_key',
            },
            body: jsonEncode({
              'model': _model,
              'stream': false,
              'messages': [
                for (final m in _messages)
                  if (!m.isError) {'role': m.role, 'content': m.text}
              ],
            }),
          )
          .timeout(const Duration(minutes: 3));
      if (res.statusCode == 200) {
        final data = jsonDecode(utf8.decode(res.bodyBytes));
        reply = Message('assistant',
            data['choices'][0]['message']['content'] as String? ?? '');
      } else {
        reply = Message('assistant',
            'Server returned ${res.statusCode}. Check the model name and API key.',
            isError: true);
      }
    } on TimeoutException {
      reply = Message('assistant', 'No reply after 3 minutes. Try a smaller model.',
          isError: true);
    } catch (e) {
      reply = Message('assistant',
          'Could not reach Jarvis. Check the address and that the server is running.\n$e',
          isError: true);
    }

    if (!mounted) return;
    setState(() {
      _messages.add(reply);
      _waiting = false;
    });
  }

  Future<void> _openSettings() async {
    final url = TextEditingController(text: _url);
    final model = TextEditingController(text: _model);
    final key = TextEditingController(text: _key);
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Connect to your computer'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                  labelText: 'Server address',
                  hintText: 'http://192.168.1.10:8000'),
            ),
            TextField(
                controller: model,
                decoration: const InputDecoration(labelText: 'Model')),
            TextField(
                controller: key,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'API key')),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (save != true || !mounted) return;
    setState(() {
      _url = url.text.trim().replaceAll(RegExp(r'/+$'), '');
      _model = model.text.trim();
      _key = key.text.trim();
    });
    await _storage.write(key: 'url', value: _url);
    await _storage.write(key: 'model', value: _model);
    await _storage.write(key: 'key', value: _key);
  }

  Widget _bubble(Message m) {
    final c = Theme.of(context).colorScheme;
    final mine = m.role == 'user';
    final bg = m.isError
        ? c.errorContainer
        : mine
            ? c.primaryContainer
            : c.surfaceContainerHighest;
    final fg = m.isError
        ? c.onErrorContainer
        : mine
            ? c.onPrimaryContainer
            : c.onSurface;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        constraints:
            BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .82),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
        child: SelectableText(m.text, style: TextStyle(color: fg)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Jarvis'), actions: [
          IconButton(
              tooltip: 'Start new chat',
              onPressed: _waiting ? null : () => setState(_messages.clear),
              icon: const Icon(Icons.add_comment_outlined)),
          IconButton(
              tooltip: 'Settings',
              onPressed: _openSettings,
              icon: const Icon(Icons.settings_outlined)),
        ]),
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: _messages.isEmpty
                  ? const Center(
                      child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                          'Add your server in Settings, then ask Jarvis something.',
                          textAlign: TextAlign.center),
                    ))
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.all(12),
                      itemCount: _messages.length,
                      itemBuilder: (_, i) =>
                          _bubble(_messages[_messages.length - 1 - i]),
                    ),
            ),
            if (_waiting) const LinearProgressIndicator(),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    decoration: const InputDecoration(
                        hintText: 'Message Jarvis',
                        border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                    tooltip: 'Send',
                    onPressed: _waiting ? null : _send,
                    icon: const Icon(Icons.send)),
              ]),
            ),
          ]),
        ),
      );
}
