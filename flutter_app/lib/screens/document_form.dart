import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:image_picker/image_picker.dart';
import 'package:printing/printing.dart';
import 'package:uuid/uuid.dart';
import '../data/local_db.dart';
import '../data/photo_store.dart';
import '../l10n/app_localizations.dart';
import '../l10n/strings.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../services/ai_consent.dart';
import '../services/app_lock.dart';
import '../services/consents.dart';
import '../services/ocr_service.dart';
import '../services/sync_engine.dart';
import '../services/updater_service.dart';
import '../state/bike_store.dart';
import '../theme.dart';
import '../utils.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';
import 'camera_screen.dart';
import 'garage_sheets.dart' show pickDay;
import 'modals.dart';
import 'plan_screens.dart' show allow;
import 'transaction_screen.dart' show PhotoScreen, StoredPhoto;

const _docTypes = {
  'RC': 'Registration (RC)',
  'PUC': 'Pollution (PUC)',
  'INSURANCE': 'Insurance',
  'LICENSE': 'Driving licence',
  'INVOICE': 'Invoice',
  'WARRANTY': 'Warranty',
  'OTHER': 'Other',
};

/// A newer PUC takes the place of the older by itself, and so does any of
/// these when the older has run out (the server sees to it). While it still
/// runs it is asked, because two insurances can stand side by side.
const _askedAbout = {'INSURANCE', 'RC'};

/// Adds a document, replaces [renew] with its renewed version, or corrects
/// [change].
Future<void> openDocumentSheet(BuildContext context, BikeStore store,
    {Map<String, dynamic>? renew, Map<String, dynamic>? change}) async {
  if (store.bike == null) return;
  if (change == null &&
      (!await allow(context, store.plans, 'documents') || !context.mounted)) {
    return;
  }
  final said = await showBikeSheet<String>(
      context,
      change != null
          ? 'Change'
          : renew == null
              ? 'Add document'
              : 'Renew ${renew['title']}',
      _DocumentForm(store: store, renew: renew, change: change));
  if (said != null && context.mounted) showSnack(context, said);
}

class _DocumentForm extends StatefulWidget {
  final BikeStore store;
  final Map<String, dynamic>? renew, change;
  const _DocumentForm({required this.store, this.renew, this.change});

  @override
  State<_DocumentForm> createState() => _DocumentFormState();
}

class _DocumentFormState extends State<_DocumentForm> {
  BikeStore get store => widget.store;
  Map<String, dynamic>? get renew => widget.renew;
  Map<String, dynamic>? get change => widget.change;
  Map<String, dynamic>? get _from => change ?? renew;

  late String _type = _docTypes.containsKey(_from?['doc_type'])
      ? '${_from!['doc_type']}'
      : (_from == null ? 'PUC' : 'OTHER');
  late final _title = TextEditingController(text: '${_from?['title'] ?? ''}');
  late final _number =
      TextEditingController(text: '${_from?['doc_number'] ?? ''}');
  late final _expiry =
      TextEditingController(text: '${change?['expiry_date'] ?? ''}');
  late final _cost = TextEditingController(
      text: ((change?['cost_paise'] as num?) ?? 0) > 0
          ? _plain((change!['cost_paise'] as num) / 100)
          : '');
  static String _plain(num v) =>
      v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);

  /// One id for this form, so that pressing twice is still one document.
  final _entry = const Uuid().v4();

  /// The paper itself. It goes with the entry, which waits for it if it must,
  /// so it cannot be left behind.
  PendingFile? _paper;
  PaperRead _read = const PaperRead();
  String? _message;
  bool _reading = false, _busy = false, _typeChosen = false;

  /// Rises when a reading is no longer wanted.
  int _run = 0;

  @override
  void initState() {
    super.initState();
    // From Home the papers may not have been looked at yet.
    unawaited(store.load(DataSection.garage));
  }

  @override
  void dispose() {
    for (final c in [_title, _number, _expiry, _cost]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _photo() async {
    await AiConsent.ask(context);
    if (!mounted) return;
    await _take(await takePhoto(context, hint: 'Keep the whole paper in view'));
  }

  Future<void> _gallery() async {
    if (!await _may()) return;
    AppLock.excuseOnce();
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 2000, imageQuality: 85);
    await _take(x == null ? null : File(x.path));
  }

  Future<void> _pdf() async {
    if (!await _may()) return;
    AppLock.excuseOnce();
    final r = await UpdaterService.pickPdf();
    if (!mounted) return;
    if (r.problem != null) showSnack(context, r.problem!, error: true);
    await _take(r.file);
  }

  Future<bool> _may() async {
    if (!await Consents.need('photos') || !mounted) return false;
    await AiConsent.ask(context);
    return mounted;
  }

  Future<void> _take(File? f) async {
    if (f == null || !mounted) return;
    final run = ++_run;
    setState(() {
      _paper = PendingFile(
          const Uuid().v4(), f.path, 'doc', store.bike?['id']?.toString());
      _reading = true;
      _message = null;
    });
    final r = await OcrService.scanDocument(f, store.api);
    if (!mounted || run != _run) return;
    // What was typed by hand stays.
    void fill(TextEditingController c, String? v) {
      if (v != null && c.text.trim().isEmpty) c.text = v;
    }

    setState(() {
      _read = r;
      _reading = false;
      _message = r.message;
      if (!_typeChosen && _from == null && _docTypes.containsKey(r.type)) {
        _type = r.type!;
      }
      fill(_title, r.title);
      fill(_number, r.number);
      fill(_expiry, r.expires);
      fill(_cost, r.cost == null || r.cost == 0 ? null : _plain(r.cost!));
    });
  }

  void _drop() => setState(() {
        _run++;
        _paper = null;
        _reading = false;
        _message = null;
        _read = const PaperRead();
      });

  /// The one this takes the place of. Null when both stay, false when the
  /// person has thought better of it.
  Future<Object?> _older() async {
    if (change != null) return null;
    if (renew != null) return renew!['id'];
    if (!_askedAbout.contains(_type)) return null;
    final same = [
      for (final d in store.docs)
        if (d is Map &&
            d['is_current'] == 1 &&
            d['doc_type'] == _type &&
            d['bike_id'] == store.bike?['id'] &&
            // What has run out makes room without a question, once the date
            // of the new one is known.
            (_expiry.text.isEmpty ||
                d['expiry_date'] == null ||
                '${d['expiry_date']}'.compareTo(Fmt.todayYmd()) >= 0))
          d
    ];
    if (same.isEmpty) return null;
    final d = same.first;
    final both = await showCupertinoDialog<String>(
        context: context,
        barrierDismissible: true,
        builder: (ctx) => CupertinoAlertDialog(
                title: const Text('Is this the new one?'),
                content: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(d['expiry_date'] == null
                        ? 'There is already one: ${d['title']}.'
                        : 'There is already one: ${d['title']}, valid until ${Fmt.date(d['expiry_date'])}.')),
                actions: [
                  CupertinoDialogAction(
                      isDefaultAction: true,
                      onPressed: () => Navigator.pop(ctx, 'new'),
                      child: const Text('Yes, it takes its place')),
                  CupertinoDialogAction(
                      onPressed: () => Navigator.pop(ctx, 'both'),
                      child: const Text('Keep both')),
                ]));
    return both == 'new'
        ? d['id']
        : both == 'both'
            ? null
            : false;
  }

  Future<void> _save() async {
    if (_busy || _reading) return;
    final older = await _older();
    if (older == false || !mounted) return;
    setState(() => _busy = true);
    final l = AppLocalizations.of(context), paper = _paper;
    final r = await store.sync.submit(
        id: _entry,
        type: 'document',
        method: change == null ? 'POST' : 'PUT',
        path: change == null
            ? '/api/documents'
            : '/api/documents/${change!['id']}',
        files: [
          if (paper != null) paper
        ],
        body: {
          'bike_id': store.bike?['id'],
          'doc_type': _type,
          'title': _title.text.trim().isEmpty
              ? _docTypes[_type]
              : _title.text.trim(),
          'doc_number': _number.text.trim(),
          'expiry_date': _expiry.text.isEmpty ? null : _expiry.text,
          'cost': _cost.text.trim().isEmpty
              ? '0'
              : AppStrings.normalizeDigits(_cost.text.trim()),
          if (paper != null) 'file_key': paper.token,
          if (_read.vehicle != null) 'vehicle_number_detected': _read.vehicle,
          if (_read.issuer != null) 'issuer': _read.issuer,
          if (_read.issued != null) 'issue_date': _read.issued,
          if (_read.validFrom != null) 'valid_from': _read.validFrom,
          if (older != null) 'renew_from_id': older,
        });
    if (!mounted) return;
    if (!r.ok) {
      setState(() => _busy = false);
      return showSnack(context, r.error, error: true);
    }
    unawaited(store.refreshGarage());
    Navigator.pop(
        context,
        r.kept
            ? 'Saved on this phone. It will sync when you are online.'
            : l.savedMsg);
  }

  Widget _way(IconData icon, String label, VoidCallback go) => Expanded(
        child: OutlinedButton(
          onPressed: _busy || _reading ? null : go,
          style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              minimumSize: const Size(48, 72)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 23),
            const SizedBox(height: 5),
            Text(label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: const TextStyle(fontSize: Type.small)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = context.palette, l = AppLocalizations.of(context), paper = _paper;
    final pdf = paper?.path.toLowerCase().endsWith('.pdf') == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (paper == null)
        Row(children: [
          _way(CupertinoIcons.camera, 'Take photo', _photo),
          const SizedBox(width: 8),
          _way(CupertinoIcons.photo, 'Gallery', _gallery),
          const SizedBox(width: 8),
          _way(CupertinoIcons.doc_text, 'PDF file', _pdf),
        ])
      else
        Panel(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 54,
                height: 54,
                child: pdf
                    ? ColoredBox(
                        color: p.fill,
                        child: Icon(CupertinoIcons.doc_text_fill,
                            size: 26, color: p.accent))
                    : Image.file(File(paper.path),
                        fit: BoxFit.cover,
                        cacheWidth: 200,
                        errorBuilder: (_, __, ___) => ColoredBox(
                            color: p.fill,
                            child: Icon(CupertinoIcons.photo,
                                size: 24, color: p.muted))),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        _reading
                            ? 'Reading the paper'
                            : pdf
                                ? 'PDF attached'
                                : 'Photo attached',
                        style: const TextStyle(
                            fontSize: Type.body, fontWeight: FontWeight.w600)),
                    if (_message != null && _message!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(_message!,
                            style: TextStyle(
                                fontSize: Type.small,
                                height: 1.35,
                                color: p.muted)),
                      ),
                  ]),
            ),
            if (_reading)
              const Padding(
                  padding: EdgeInsets.all(14),
                  child: CupertinoActivityIndicator())
            else
              IconButton(
                  tooltip: tr('Take the file off'),
                  onPressed: _busy ? null : _drop,
                  icon: Icon(CupertinoIcons.xmark_circle_fill,
                      size: 22, color: p.muted)),
          ]),
        ),
      const SizedBox(height: 14),
      DropdownButtonFormField<String>(
        key: ValueKey(_type),
        initialValue: _type,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr('Type')),
        items: [
          for (final e in _docTypes.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value))
        ],
        onChanged: (v) => setState(() {
          _type = v ?? 'OTHER';
          _typeChosen = true;
        }),
      ),
      const SizedBox(height: 10),
      TextField(
          controller: _title,
          decoration: InputDecoration(labelText: tr('Name (optional)'))),
      const SizedBox(height: 10),
      TextField(
          controller: _number,
          decoration: InputDecoration(labelText: tr('Document number'))),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: TextField(
              controller: _expiry,
              readOnly: true,
              decoration: InputDecoration(labelText: tr('Expiry date')),
              onTap: () => pickDay(context, _expiry, daysAhead: 180)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
              controller: _cost,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('Cost (₹)'))),
        ),
      ]),
      const SizedBox(height: 14),
      FilledButton(
          onPressed: _busy || _reading ? null : _save,
          child: Text(_busy
              ? l.savingDots
              : _reading
                  ? 'Reading the paper'
                  : l.saveDocument)),
      if (_reading)
        TextButton(
            onPressed: () => setState(() {
                  _run++;
                  _reading = false;
                  _message = 'File attached. Fill it in yourself.';
                }),
            child: const Text('Do not wait, I fill it in myself')),
    ]);
  }
}

/// One paper: what it says, the paper itself, and what can be done with it.
class DocumentScreen extends StatelessWidget {
  final BikeStore store;
  final String id;
  const DocumentScreen({super.key, required this.store, required this.id});

  Future<void> _delete(BuildContext context, Map d) async {
    if (!await confirmDialog(context,
            title: 'Delete this document?',
            message: '${d['title']}',
            action: 'Delete',
            destructive: true) ||
        !context.mounted) {
      return;
    }
    final r = await store.sync.submit(
        id: const Uuid().v4(),
        type: 'document',
        method: 'DELETE',
        path: '/api/documents/$id',
        body: const {});
    if (!context.mounted) return;
    if (!r.ok) return showSnack(context, r.error, error: true);
    Navigator.pop(context);
    unawaited(store.refreshGarage());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final d = store.docs.whereType<Map<String, dynamic>>().firstWhere(
            (x) => x['id'] == id,
            orElse: () => const <String, dynamic>{});
        if (d.isEmpty) {
          return const AppPage(title: 'Document', children: [LoadingBlock()]);
        }
        final file = '${d['file_key'] ?? ''}';
        final comp = (d['computed'] as Map?) ?? const {};
        String? word(String k) =>
            '${d[k] ?? ''}'.isEmpty ? null : own('${d[k]}');
        final facts = <(String, String?)>[
          ('Type', _docTypes[d['doc_type']] ?? word('doc_type')),
          ('Document number', word('doc_number')),
          ('Vehicle number', word('vehicle_number_detected')),
          ('Issued by', word('issuer')),
          (
            'Date of issue',
            d['issue_date'] == null ? null : Fmt.date(d['issue_date'])
          ),
          (
            'Expiry date',
            d['expiry_date'] == null ? 'Not known' : Fmt.date(d['expiry_date'])
          ),
          (
            'Cost',
            ((d['cost_paise'] as num?) ?? 0) > 0
                ? Fmt.rs(d['cost_paise'] as num?)
                : null
          ),
        ];
        return AppPage(title: own('${d['title']}'), children: [
          if ('${comp['label'] ?? ''}'.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text('${comp['label']}',
                  style: TextStyle(
                      fontSize: Type.body, color: context.palette.muted)),
            ),
          if (file.endsWith('.pdf'))
            Section(children: [
              RowTile(
                  icon: CupertinoIcons.doc_text_fill,
                  title: 'Open the PDF',
                  chevron: true,
                  onTap: () => Navigator.of(context, rootNavigator: true).push(
                      CupertinoPageRoute<void>(
                          builder: (_) => PdfScreen(
                              store: store, id: file, title: '${d['title']}'))))
            ])
          else if (file.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Semantics(
                button: true,
                label: tr('Open photo'),
                child: GestureDetector(
                  onTap: () => Navigator.of(context, rootNavigator: true).push(
                      CupertinoPageRoute<void>(
                          builder: (_) => PhotoScreen(store: store, id: file))),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: SizedBox(
                        height: 230,
                        child: StoredPhoto(
                            store: store, id: file, fit: BoxFit.cover)),
                  ),
                ),
              ),
            ),
          Section(children: [
            for (final (k, v) in facts)
              if (v != null) RowTile(title: k, value: v)
          ]),
          Section(children: [
            RowTile(
                icon: CupertinoIcons.pencil,
                title: file.isEmpty
                    ? 'Add the paper or change something'
                    : 'Change',
                chevron: true,
                onTap: () => openDocumentSheet(context, store, change: d)),
            if (d['is_current'] == 1)
              RowTile(
                  icon: CupertinoIcons.arrow_2_circlepath,
                  title: 'Add the renewed one',
                  chevron: true,
                  onTap: () => openDocumentSheet(context, store, renew: d)),
            RowTile(
                title: 'Delete',
                destructive: true,
                onTap: () => _delete(context, d)),
          ]),
        ]);
      });
}

/// A PDF that is kept in My Bike.
class PdfScreen extends StatelessWidget {
  final BikeStore store;
  final String id, title;
  const PdfScreen(
      {super.key, required this.store, required this.id, required this.title});

  Future<Uint8List> _bytes() async {
    final owner = LocalDb.owner, kept = await PhotoStore.find(owner, id);
    if (kept != null) return kept.readAsBytes();
    final b = await store.api.photo(id);
    unawaited(PhotoStore.keep(owner, id, b));
    return b;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(own(title))),
        body: PdfPreview(
          build: (_) => _bytes(),
          canChangeOrientation: false,
          canChangePageFormat: false,
          canDebug: false,
          pdfFileName: '$title.pdf',
          loadingWidget: const CupertinoActivityIndicator(radius: 13),
          onError: (context, _) => const Center(
              child: Text('The file could not be opened.',
                  textAlign: TextAlign.center)),
        ),
      );
}
