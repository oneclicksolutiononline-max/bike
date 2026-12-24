import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../guide/book.dart';
import '../guide/whats_new.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/book_file.dart';
import '../theme.dart';
import '../widgets/ios_ui.dart';
import '../widgets/motion.dart';
import '../widgets/words.dart';
import 'modals.dart';

/// What My Bike is and how everything in it works: the booklet.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  String _lang = Book.usual;
  Book? _book;
  String _version = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load(_lang));
  }

  Future<void> _load(String lang) async {
    final b = await Book.load(lang);
    if (_version.isEmpty) {
      try {
        _version = (await PackageInfo.fromPlatform()).version;
      } catch (_) {
        // The booklet is read all the same.
      }
    }
    if (mounted) {
      setState(() {
        _lang = lang;
        _book = b;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette, b = _book;
    if (b == null) {
      return const AppPage(title: 'About My Bike', children: [LoadingBlock()]);
    }
    return AppPage(title: 'About My Bike', children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: ColoredBox(
          color: const Color(0xFF1B1D21),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: Image.asset('assets/bike/icon.webp',
                        width: 38, height: 38)),
                const Spacer(),
                Text(own(b.names['by']!),
                    style: const TextStyle(
                        fontSize: Type.small,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
              ]),
              Center(
                  child: Image.asset('assets/bike/bike.webp',
                      height: 170, fit: BoxFit.contain)),
              const SizedBox(height: 12),
              Text(own(b.names['sub']!),
                  style: const TextStyle(
                      fontSize: Type.title,
                      height: 1.25,
                      letterSpacing: -.7,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
              const SizedBox(height: 4),
              Text(own(b.names['promise']!),
                  style: const TextStyle(
                      fontSize: Type.label,
                      height: 1.45,
                      color: Color(0xFFC3CAD0))),
              const SizedBox(height: 10),
              Text(own(b.names['made']!.replaceFirst('{}', _version)),
                  style: const TextStyle(
                      fontSize: Type.small, color: Color(0xFFC3CAD0))),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 14),
      BookLanguages(now: _lang, onPick: _load),
      const SizedBox(height: 10),
      FilledButton.icon(
          onPressed: () => showBikeSheet<void>(
              context,
              'Print or save the booklet',
              _Print(lang: _lang, version: _version)),
          icon: const Icon(CupertinoIcons.printer, size: 20),
          label: const Text('Print or save the booklet')),
      const SizedBox(height: 18),
      for (final c in b.chapters)
        Section(header: own(c.title), children: [
          for (final t in c.topics)
            RowTile(
                title: own(t.title),
                chevron: true,
                onTap: () => pushPage(
                    context,
                    own(t.title),
                    BookPage(
                        book: b,
                        at: b.topics.indexOf(t),
                        key: ValueKey(t.id)))),
        ]),
      Section(header: own(b.names['new']!), children: [
        for (final l in WhatsNew.lines) RowTile(title: own(b.word(l))),
      ]),
      Text('${own(b.names['by']!)}\nMy Bike $_version',
          textAlign: TextAlign.center,
          style:
              TextStyle(fontSize: Type.caption, height: 1.5, color: p.muted)),
    ]);
  }
}

/// The three languages of the booklet, whatever the app speaks.
class BookLanguages extends StatelessWidget {
  final String now;
  final ValueChanged<String> onPick;
  const BookLanguages({super.key, required this.now, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
          color: p.surface, borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        for (final MapEntry(:key, :value) in Book.languages.entries)
          Expanded(
            child: Semantics(
              button: true,
              selected: key == now,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onPick(key),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  constraints: const BoxConstraints(minHeight: 44),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                      color: key == now ? p.text : p.text.withValues(alpha: 0),
                      borderRadius: BorderRadius.circular(15)),
                  child: FittedBox(
                    child: Text(own(value),
                        style: TextStyle(
                            fontSize: Type.label,
                            fontWeight: FontWeight.w600,
                            color: key == now ? p.bg : p.text)),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// One topic: what it is, how it is done, and how it looks.
class BookPage extends StatefulWidget {
  final Book book;
  final int at;
  const BookPage({super.key, required this.book, required this.at});

  @override
  State<BookPage> createState() => _BookPageState();
}

class _BookPageState extends State<BookPage> {
  final _scroll = ScrollController();
  late int _at = widget.at;

  Book get book => widget.book;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _go(int to) {
    setState(() => _at = to);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Widget _said(String text, TextStyle style, Color key) =>
      Text.rich(TextSpan(style: style, children: [
        for (final x in book.pieces(text))
          TextSpan(
              text: own(x.text),
              style: x.key
                  ? TextStyle(color: key, fontWeight: FontWeight.w700)
                  : null)
      ]));

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = book.topics[_at];
    final last = _at == book.topics.length - 1;
    const text = TextStyle(fontSize: Type.body, height: 1.5);
    return AppPage(title: own(t.title), controller: _scroll, children: [
      Text(own('${t.chapter} · ${_at + 1} / ${book.topics.length}'),
          style: TextStyle(fontSize: Type.small, color: p.muted)),
      const SizedBox(height: 10),
      _said(t.about, text, p.accent),
      const SizedBox(height: 16),
      if (t.pictures.isNotEmpty) BookPictures(t.pictures, key: ValueKey(t.id)),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
        child: Text(own(book.over(t)),
            style: const TextStyle(
                fontSize: Type.section,
                letterSpacing: -.4,
                fontWeight: FontWeight.w700)),
      ),
      Panel(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: Column(children: [
          for (final (i, s) in t.steps.indexed) ...[
            if (i > 0) Divider(height: 1, color: p.separator),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 13),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                        color: BikeColors.primary, shape: BoxShape.circle),
                    child: Text(own('${i + 1}'),
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(
                            fontSize: Type.small,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1A0A03)))),
                const SizedBox(width: 13),
                Expanded(child: _said(s, text, p.accent)),
              ]),
            ),
          ],
        ]),
      ),
      if (t.tip.isNotEmpty)
        Panel(
          color: const Color(0xFF1B1D21),
          padding: const EdgeInsets.all(18),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(own(book.names['tip']!),
                style: const TextStyle(
                    fontSize: Type.small,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFFF9C70))),
            const SizedBox(height: 4),
            _said(t.tip, text.copyWith(color: Colors.white), Colors.white),
          ]),
        ),
      const SizedBox(height: 8),
      Row(children: [
        if (_at > 0)
          Expanded(
              child: OutlinedButton(
                  onPressed: () => _go(_at - 1),
                  child: const Text('Previous'))),
        if (_at > 0 && !last) const SizedBox(width: 10),
        if (!last)
          Expanded(
              child: FilledButton(
                  onPressed: () => _go(_at + 1), child: const Text('Next'))),
      ]),
    ]);
  }
}

/// The real screens, in the frame of a phone. A tap shows one as large as the
/// screen.
class BookPictures extends StatelessWidget {
  final List<String> pictures;
  const BookPictures(this.pictures, {super.key});

  Widget _phone(String path, double width) => Container(
        width: width,
        padding: EdgeInsets.all(width * .025),
        decoration: BoxDecoration(
            color: const Color(0xFF0F1316),
            borderRadius: BorderRadius.circular(width * .1)),
        child: ClipRRect(
            borderRadius: BorderRadius.circular(width * .08),
            child: AspectRatio(
                aspectRatio: 620 / 1343,
                child: Image.asset(path, fit: BoxFit.cover))),
      );

  void _open(BuildContext context, int first) =>
      Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
          opaque: false,
          barrierColor: Colors.black87,
          transitionsBuilder: (_, a, __, child) =>
              FadeTransition(opacity: a, child: child),
          pageBuilder: (context, _, __) => GestureDetector(
                onTap: () => Navigator.pop(context),
                child: SafeArea(
                  minimum: const EdgeInsets.all(16),
                  child: Center(
                      child: InteractiveViewer(
                          maxScale: 4,
                          child: LayoutBuilder(builder: (_, box) {
                            final w = (box.maxHeight * 620 / 1343)
                                .clamp(120.0, box.maxWidth);
                            return Center(child: _phone(pictures[first], w));
                          }))),
                ),
              )));

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(24)),
        child: LayoutBuilder(builder: (context, box) {
          final n = pictures.length;
          final w = ((box.maxWidth - 14 * (n - 1)) / n).clamp(80.0, 230.0);
          return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final (i, x) in pictures.indexed) ...[
              if (i > 0) const SizedBox(width: 14),
              Pressable(
                  label: 'Show the picture large',
                  onTap: () => _open(context, i),
                  child: _phone(x, w.toDouble())),
            ],
          ]);
        }),
      );
}

/// Which language, upright or across, and then to the printer or a file.
class _Print extends StatefulWidget {
  final String lang, version;
  const _Print({required this.lang, required this.version});

  @override
  State<_Print> createState() => _PrintState();
}

class _PrintState extends State<_Print> {
  late String _lang = widget.lang;
  bool _across = false, _busy = false;

  Future<void> _with(Future<void> Function(File file) use) async {
    if (_busy) return;
    setState(() => _busy = true);
    final f =
        await BookFile.fetch(_lang, across: _across, version: widget.version);
    if (!mounted) return;
    setState(() => _busy = false);
    if (f == null) {
      return showSnack(context,
          'The booklet could not be fetched. Check the internet and try again.',
          error: true);
    }
    try {
      await use(f);
    } catch (_) {
      if (mounted) {
        showSnack(context, 'That did not work. Try again.', error: true);
      }
    }
  }

  Future<void> _print(File f) => Printing.layoutPdf(
      name: BookFile.name(_lang, across: _across),
      format: _across ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
      onLayout: (_) => f.readAsBytes());

  Future<void> _share(File f) =>
      Share.shareXFiles([XFile(f.path, mimeType: 'application/pdf')]);

  Widget _way(BuildContext context, String label, bool across) {
    final p = context.palette, on = across == _across;
    return Expanded(
      child: Pressable(
        label: label,
        onTap: () => setState(() => _across = across),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
          decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  width: 2, color: on ? p.accent : Colors.transparent)),
          child: Column(children: [
            SizedBox(
              height: 74,
              child: Center(
                child: Container(
                  width: across ? 74 : 52,
                  height: across ? 52 : 74,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: const Color(0xFFB9C0C7))),
                  child: Flex(
                      direction: across ? Axis.horizontal : Axis.vertical,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                            flex: 3,
                            child: ColoredBox(
                                color:
                                    BikeColors.primary.withValues(alpha: .85))),
                        const SizedBox(width: 5, height: 5),
                        const Expanded(
                            flex: 2,
                            child: ColoredBox(color: Color(0xFFD9DEE3))),
                      ]),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: Type.label, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget head(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: const TextStyle(
                fontSize: Type.body, fontWeight: FontWeight.w700)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      head('Language'),
      BookLanguages(now: _lang, onPick: (l) => setState(() => _lang = l)),
      const SizedBox(height: 18),
      head('Page (A4)'),
      Row(children: [
        _way(context, 'Portrait', false),
        const SizedBox(width: 11),
        _way(context, 'Landscape', true),
      ]),
      const SizedBox(height: 20),
      FilledButton.icon(
          onPressed: _busy ? null : () => _with(_print),
          icon: _busy
              ? const CupertinoActivityIndicator()
              : const Icon(CupertinoIcons.printer, size: 20),
          label: const Text('Print')),
      const SizedBox(height: 10),
      OutlinedButton.icon(
          onPressed: _busy ? null : () => _with(_share),
          icon: const Icon(CupertinoIcons.share, size: 20),
          label: const Text('Save or send as PDF')),
      const SizedBox(height: 14),
      Text(
          'The file is fetched once, about 5 MB. It is always the booklet of your version.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: Type.small, height: 1.45, color: p.muted)),
    ]);
  }
}
