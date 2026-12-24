import 'dart:async';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:speech_to_text/speech_to_text.dart';
import '../state/sufi_chat.dart';
import '../theme.dart';
import '../widgets/ios_ui.dart';
import '../widgets/motion.dart';
import '../widgets/shell_actions.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../services/consents.dart';
import '../services/ai_consent.dart';
import '../layout.dart';

/// Sufi's own page. A blank talk offers a few questions; they go away as soon
/// as the talk begins.
class SufiScreen extends StatefulWidget {
  final SufiChat chat;

  /// Goes to a page of the app or to the way to a place.
  final ValueChanged<SufiButtonTo> goTo;
  const SufiScreen({super.key, required this.chat, required this.goTo});

  @override
  State<SufiScreen> createState() => _SufiScreenState();
}

class _SufiScreenState extends State<SufiScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _speech = SpeechToText();
  bool _listening = false;
  int _shown = 0;

  SufiChat get chat => widget.chat;

  static const _questions = [
    (Icons.currency_rupee_rounded, 'How much did I spend this month?'),
    (CupertinoIcons.wrench, 'When is my next service?'),
    (Icons.local_gas_station_outlined, 'Take me to the nearest petrol pump'),
    (CupertinoIcons.plus_circle, 'Add ₹500 petrol for today'),
  ];

  @override
  void initState() {
    super.initState();
    chat.arrive();
    _shown = chat.messages.length;
    chat.addListener(_changed);
    if (!chat.blank) _toEnd(jump: true);
  }

  @override
  void dispose() {
    chat.removeListener(_changed);
    unawaited(_speech.cancel());
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    final n = chat.messages.length + (chat.thinking ? 1 : 0);
    if (n != _shown) _toEnd();
    _shown = n;
  }

  void _toEnd({bool jump = false}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        final end = _scroll.position.maxScrollExtent;
        jump || stillness(context)
            ? _scroll.jumpTo(end)
            : _scroll.animateTo(end,
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutCubic);
      });

  Future<void> _ask(String q) async {
    if (q.trim().isEmpty || chat.thinking) return;
    if (!await AiConsent.ask(context)) {
      if (mounted) {
        showSnack(context,
            'Sufi works with Claude AI. Switch it on in Profile to talk to her.',
            error: true);
      }
      return;
    }
    if (!mounted) return;
    if (_listening) unawaited(_mic());
    _text.clear();
    unawaited(chat.ask(q));
  }

  Future<void> _mic() async {
    if (_listening) {
      setState(() => _listening = false);
      await _speech.stop();
      return;
    }
    if (!await Consents.need('voice')) return;
    final ok = await _speech.initialize(
        onStatus: (s) {
          if (mounted && s == SpeechToText.doneStatus) {
            setState(() => _listening = false);
          }
        },
        onError: (_) => mounted ? setState(() => _listening = false) : null);
    if (!mounted) return;
    if (!ok) {
      return showSnack(context, 'Allow the microphone to talk to Sufi.',
          error: true);
    }
    setState(() => _listening = true);
    await _speech.listen(
        listenOptions: SpeechListenOptions(localeId: Tongue.speech),
        onResult: (r) => mounted && _listening
            ? setState(() => _text.value = TextEditingValue(
                text: r.recognizedWords,
                selection:
                    TextSelection.collapsed(offset: r.recognizedWords.length)))
            : null);
  }

  Future<void> _save(SufiMessage m, SufiEntry e) async {
    final error = await chat.save(m, e);
    if (error != null && mounted) showSnack(context, error, error: true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: chat,
        builder: (context, _) {
          final p = context.palette;
          return Scaffold(
            backgroundColor:
                p.isDark ? BikeColors.darkBg : const Color(0xFFF4F6F8),
            body: Stack(children: [
              if (chat.blank)
                Positioned(
                  left: -60,
                  right: -60,
                  top: 0,
                  height: 480,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                          gradient: RadialGradient(radius: .5, colors: [
                        Color(p.isDark ? 0x47FF6A2B : 0x66FF8A3D),
                        const Color(0x00FF8A3D)
                      ])),
                    ),
                  ),
                ),
              SafeArea(
                bottom: false,
                child: Column(children: [
                  _top(context),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 260),
                      child: chat.opening
                          ? const LoadingBlock()
                          : chat.blank
                              ? _blank(context)
                              : _talk(context),
                    ),
                  ),
                  _input(context),
                ]),
              ),
            ]),
          );
        },
      );

  Widget _round(BuildContext context, IconData icon, String label,
          VoidCallback? go) =>
      Material(
        color: context.palette.surface,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: IconButton(
            tooltip: tr(label),
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            onPressed: go,
            icon: Icon(icon, size: 20, color: context.palette.text)),
      );

  Widget _top(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Row(children: [
          _round(context, CupertinoIcons.xmark, 'Close',
              () => Navigator.pop(context)),
          const SizedBox(width: 52),
          const Expanded(
            child: Text('Sufi',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: Type.section,
                    letterSpacing: -.5,
                    fontWeight: FontWeight.w700)),
          ),
          AnimatedOpacity(
            opacity: chat.blank ? 0 : 1,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: chat.blank,
              child: ExcludeSemantics(
                excluding: chat.blank,
                child: _round(context, CupertinoIcons.square_pencil, 'New chat',
                    chat.begin),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _round(
              context,
              CupertinoIcons.list_bullet,
              'Chats and memory',
              () => Navigator.push(
                  context,
                  CupertinoPageRoute<void>(
                      title: 'Chats', builder: (_) => _ChatsPage(chat: chat)))),
        ]),
      );

  // ---------- Before the first question ----------
  Widget _blank(BuildContext context) {
    final p = context.palette;
    final name = chat.account['first_name'];
    return Center(
      key: const ValueKey('blank'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(children: [
          const Reveal(child: SufiOrb(size: 104)),
          const SizedBox(height: 18),
          Text(name == null ? 'I am Sufi' : 'Hello $name, I am Sufi',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: Type.title,
                  height: 1.15,
                  letterSpacing: -1.1,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text('I know your bike, trips, money and papers. Ask me anything.',
              textAlign: TextAlign.center,
              style:
                  TextStyle(fontSize: Type.label, height: 1.4, color: p.muted)),
          const SizedBox(height: 18),
          for (final (i, (icon, q)) in _questions.indexed)
            Reveal(
              index: i + 1,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Pressable(
                  onTap: () => _ask(q),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(22)),
                    child: Row(children: [
                      Icon(icon, size: 22, color: p.accent),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(q,
                            style: const TextStyle(
                                fontSize: Type.label,
                                letterSpacing: -.2,
                                fontWeight: FontWeight.w500)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  // ---------- The talk ----------
  Widget _talk(BuildContext context) => ListView(
        key: const ValueKey('talk'),
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
        children: [
          for (final m in chat.messages)
            Reveal(
                key: ObjectKey(m),
                child: m.mine ? _mine(m) : _hers(context, m)),
          if (chat.thinking) const _Thinking(),
        ],
      );

  Widget _mine(SufiMessage m) {
    final p = context.palette;
    return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Container(
        constraints:
            BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
        margin: EdgeInsets.only(bottom: m.problem == null ? 16 : 6),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: p.text,
          borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(22),
              topRight: Radius.circular(22),
              bottomLeft: Radius.circular(22),
              bottomRight: Radius.circular(6)),
        ),
        child: SelectableText(m.text,
            style: TextStyle(fontSize: Type.label, height: 1.4, color: p.bg)),
      ),
      if (m.problem != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
                child: Text(m.problem!,
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: Type.small, color: p.danger))),
            TextButton(
                onPressed: () => _ask(m.text), child: const Text('Ask again')),
          ]),
        ),
    ]);
  }

  Widget _hers(BuildContext context, SufiMessage m) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (m.text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: SelectableText(m.text,
                style: TextStyle(
                    fontSize: Type.body,
                    height: 1.5,
                    letterSpacing: -.15,
                    color: p.text)),
          ),
        for (final f in m.figures) _figures(context, f.title, f.rows),
        for (final e in m.entries) _entry(context, m, e),
        if (m.buttons.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 11),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final b in m.buttons)
                Pressable(
                  onTap: () => widget.goTo(b),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 15, vertical: 11),
                    decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(22)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(
                          b.place != null
                              ? CupertinoIcons.location_fill
                              : CupertinoIcons.arrow_up_right,
                          size: 16,
                          color: p.accent),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(b.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: Type.label,
                                fontWeight: FontWeight.w600)),
                      ),
                    ]),
                  ),
                ),
            ]),
          ),
        for (final r in m.remembered)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 11, 4, 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(CupertinoIcons.bookmark, size: 15, color: p.muted),
              const SizedBox(width: 7),
              Expanded(
                  child: Text('Remembered: $r',
                      style: TextStyle(fontSize: Type.small, color: p.muted))),
            ]),
          ),
      ]),
    );
  }

  Widget _figures(BuildContext context, String? title,
          List<({String label, String value})> rows,
          {Widget? below}) =>
      Container(
        margin: const EdgeInsets.only(top: 11),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(24)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(title,
                  style: const TextStyle(
                      fontSize: Type.body,
                      letterSpacing: -.4,
                      fontWeight: FontWeight.w700)),
            ),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                    child: Text(r.label,
                        style: TextStyle(
                            fontSize: Type.label,
                            color: context.palette.muted))),
                const SizedBox(width: 14),
                ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * .52),
                  child: Text(r.value,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                          fontSize: Type.label, fontWeight: FontWeight.w600)),
                ),
              ]),
            ),
          if (below != null) below,
        ]),
      );

  Widget _entry(BuildContext context, SufiMessage m, SufiEntry e) => _figures(
        context,
        e.title,
        e.rows,
        below: Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
          child: e.saved
              ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(CupertinoIcons.checkmark_circle_fill,
                      size: 20, color: context.palette.success),
                  const SizedBox(width: 7),
                  Text('Saved',
                      style: TextStyle(
                          fontSize: Type.body,
                          fontWeight: FontWeight.w600,
                          color: context.palette.success)),
                ])
              : FilledButton(
                  onPressed: e.busy ? null : () => _save(m, e),
                  child: Text(e.busy ? 'Saving' : 'Save')),
        ),
      );

  Widget _input(BuildContext context) {
    final p = context.palette;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 4, 16, keyboard ? 10 : 14 + MediaQuery.paddingOf(context).bottom),
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 6, 7, 6),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(29),
          boxShadow: p.isDark
              ? null
              : const [
                  BoxShadow(
                      color: Color(0x24141E28),
                      blurRadius: 26,
                      offset: Offset(0, 8))
                ],
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: TextField(
              controller: _text,
              minLines: 1,
              maxLines: 5,
              maxLength: 2000,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(fontSize: Type.body),
              decoration: InputDecoration(
                hintText: tr(_listening ? 'Listening' : 'Ask Sufi anything'),
                counterText: '',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          IconButton(
              tooltip: tr(_listening ? 'Stop listening' : 'Speak'),
              onPressed: _mic,
              icon: Icon(
                  _listening ? CupertinoIcons.stop_circle : CupertinoIcons.mic,
                  size: 23,
                  color: _listening ? p.danger : p.muted)),
          Material(
            color: BikeColors.primary,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: IconButton(
                tooltip: tr('Send'),
                constraints:
                    const BoxConstraints.tightFor(width: 46, height: 46),
                onPressed: chat.thinking ? null : () => _ask(_text.text),
                icon: Icon(CupertinoIcons.arrow_up,
                    size: 21,
                    color: chat.thinking ? Colors.white54 : Colors.white)),
          ),
        ]),
      ),
    );
  }
}

/// She is looking things up.
class _Thinking extends StatelessWidget {
  const _Thinking();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(children: [
          const SufiOrb(size: 26),
          const SizedBox(width: 11),
          Text('Sufi is looking',
              style: TextStyle(
                  fontSize: Type.label, color: context.palette.muted)),
          const SizedBox(width: 10),
          const CupertinoActivityIndicator(radius: 8),
        ]),
      );
}

/// Earlier talks, and what she remembers in every one of them.
class _ChatsPage extends StatefulWidget {
  final SufiChat chat;
  const _ChatsPage({required this.chat});

  @override
  State<_ChatsPage> createState() => _ChatsPageState();
}

class _ChatsPageState extends State<_ChatsPage> {
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final e = await widget.chat.loadList();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = e;
    });
  }

  Future<void> _do(Future<String?> work) async {
    final e = await work;
    if (e != null && mounted) showSnack(context, e, error: true);
  }

  Widget _remove(String label, VoidCallback go) => IconButton(
      tooltip: tr(label),
      onPressed: go,
      icon: Icon(CupertinoIcons.trash, size: 19, color: context.palette.muted));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.chat,
        builder: (context, _) {
          final chat = widget.chat;
          return AppPage(title: 'Chats and memory', children: [
            if (_loading)
              const LoadingBlock()
            else if (_error != null)
              LoadFailed(error: _error)
            else ...[
              Section(
                header: 'What Sufi remembers',
                footer: chat.memory.isEmpty
                    ? 'Tell her things like "remember that I ride to work on weekdays".'
                    : 'She uses this in every chat. Remove anything you like.',
                children: [
                  if (chat.memory.isEmpty)
                    const RowTile(title: 'Nothing yet')
                  else
                    for (final m in chat.memory)
                      RowTile(
                          title: own(m.fact),
                          trailing: _remove(
                              'Forget this', () => _do(chat.forget(m.id)))),
                ],
              ),
              Section(
                header: 'Earlier chats',
                children: [
                  if (chat.chats.isEmpty)
                    const RowTile(title: 'No chats yet')
                  else
                    for (final c in chat.chats)
                      RowTile(
                        title: own(c.title),
                        trailing: _remove('Delete this chat',
                            () => _do(chat.deleteChat(c.id))),
                        onTap: () {
                          Navigator.pop(context);
                          unawaited(_do(chat.open(c.id)));
                        },
                      ),
                ],
              ),
            ],
          ]);
        },
      );
}
