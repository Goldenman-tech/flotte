import 'dart:async';

import 'package:flutter/material.dart';

import '../api.dart';
import '../badges.dart';
import '../format.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

/// Discussion : messages avec photos, dans les deux sens.
/// kind 'expense' | 'report' | 'member' (avec [ref]) ou 'chat' (avec [other]).
class ThreadScreen extends StatefulWidget {
  final Profile me;
  final String kind;
  final String? ref;
  final String? other;
  final String title;

  /// Bloc affiché en haut (détail de la dépense, du signalement…). Reçoit une fonction de rechargement.
  final Widget Function(BuildContext context, VoidCallback reload)? header;
  const ThreadScreen({
    super.key,
    required this.me,
    required this.kind,
    this.ref,
    this.other,
    required this.title,
    this.header,
  });

  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  List<Map<String, dynamic>> _msgs = [];
  bool _loading = true;
  String? _error;
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final List<PickedPhoto> _pending = [];
  bool _sending = false;
  Timer? _timer;
  int _headerVersion = 0;

  String get _seenKey => widget.kind == 'chat' ? 'chat:${widget.other}' : '${widget.kind}:${widget.ref}';

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 12), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    Badges.instance.seen([_seenKey]);
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    try {
      final m = await Api.messages(widget.kind, ref: widget.ref, other: widget.other);
      if (!mounted) return;
      final grew = m.length != _msgs.length;
      setState(() {
        _msgs = m;
        _loading = false;
        _error = null;
      });
      if (grew) {
        Badges.instance.seen([_seenKey]);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        });
      }
    } catch (e) {
      if (mounted && !quiet) setState(() {
        _loading = false;
        _error = errorText(e);
      });
    }
  }

  Future<void> _addPhoto() async {
    if (_pending.length >= 5) return;
    final p = await pickPhoto(context);
    if (p != null) setState(() => _pending.add(p));
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty && _pending.isEmpty) return;
    setState(() => _sending = true);
    try {
      final photos = await Api.uploadPhotos(widget.me, 'messages', _pending);
      await Api.sendMessage(widget.kind, ref: widget.ref, other: widget.other, body: body, photos: photos);
      _text.clear();
      _pending.clear();
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              setState(() => _headerVersion++);
              await _load();
            },
            child: ListView(controller: _scroll, padding: const EdgeInsets.all(12), children: [
              if (widget.header != null)
                KeyedSubtree(
                  key: ValueKey(_headerVersion),
                  child: widget.header!(context, () => setState(() => _headerVersion++)),
                ),
              if (widget.header != null) const SectionTitle('Discussion'),
              if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
              if (_error != null) Text(_error!, style: TextStyle(color: fc.debt)),
              if (!_loading && _msgs.isEmpty && _error == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Muted('Aucun message pour l\'instant. Écrivez le premier.', align: TextAlign.center),
                ),
              ..._msgs.map((m) => _Bubble(m: m, mine: m['sender_id'] == widget.me.id)),
            ]),
          ),
        ),
        if (_pending.isNotEmpty)
          SizedBox(
            height: 70,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
              for (var i = 0; i < _pending.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 6, top: 4),
                  child: Stack(children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(_pending[i].bytes, width: 60, height: 60, fit: BoxFit.cover),
                    ),
                    Positioned(
                      right: 0,
                      top: 0,
                      child: InkWell(
                        onTap: () => setState(() => _pending.removeAt(i)),
                        child: const Icon(Icons.cancel, size: 18, color: Colors.white),
                      ),
                    ),
                  ]),
                ),
            ]),
          ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: fc.border))),
            child: Row(children: [
              IconButton(
                tooltip: 'Ajouter une photo',
                icon: Icon(Icons.add_a_photo_outlined, color: fc.gold),
                onPressed: _sending ? null : _addPhoto,
              ),
              Expanded(
                child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Écrire un message…',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Envoyer',
                icon: _sending
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(Icons.send, color: fc.gold),
                onPressed: _sending ? null : _send,
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  final Map<String, dynamic> m;
  final bool mine;
  const _Bubble({required this.m, required this.mine});
  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final at = DateTime.parse(m['created_at'] as String).toLocal();
    final photos = photosOf(m);
    final body = (m['body'] as String?) ?? '';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: mine ? fc.gold.withValues(alpha: 0.16) : fc.surface,
          border: Border.all(color: mine ? fc.gold.withValues(alpha: 0.5) : fc.border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (!mine)
            Text('${m['sender_name']} · ${roleName(m['sender_role'] as String)}',
                style: TextStyle(color: fc.gold, fontSize: 12, fontWeight: FontWeight.w600)),
          if (body.isNotEmpty) Text(body),
          if (photos.isNotEmpty) ...[const SizedBox(height: 6), PhotosView(photos, size: 90)],
          const SizedBox(height: 2),
          Muted('${dateShort(at)} · ${timeOf(m['created_at'] as String)}', size: 10),
        ]),
      ),
    );
  }
}

/// Onglet « Messages » : personnes avec qui on peut discuter.
class ChatContactsScreen extends StatelessWidget {
  final Profile me;
  const ChatContactsScreen({super.key, required this.me});
  @override
  Widget build(BuildContext context) => AsyncList<List<Map<String, dynamic>>>(
        load: Api.chatContacts,
        builder: (context, rows, reload) {
          if (rows.isEmpty) {
            return ListView(children: const [
              EmptyState(
                icon: Icons.chat_bubble_outline,
                title: 'Personne à qui écrire pour l\'instant',
                body: 'Vos responsables et votre équipe apparaîtront ici.',
              ),
            ]);
          }
          return ListView(padding: const EdgeInsets.all(16), children: [
            ...rows.map((c) {
              final unread = (c['unread'] as num?)?.toInt() ?? 0;
              final name = c['full_name'] as String;
              final parts = name.trim().split(RegExp(r'\s+'));
              final initials = parts.take(2).map((p) => p.isEmpty ? '' : p[0].toUpperCase()).join();
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Tile(
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ThreadScreen(me: me, kind: 'chat', other: c['id'] as String, title: name),
                      ),
                    );
                    reload();
                  },
                  child: Row(children: [
                    Avatar(initials),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(name, style: TextStyle(fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.w600)),
                        Muted(c['last_body'] != null && (c['last_body'] as String).isNotEmpty
                            ? c['last_body'] as String
                            : roleName(c['role'] as String)),
                      ]),
                    ),
                    CountDot(unread),
                  ]),
                ),
              );
            }),
          ]);
        },
      );
}
