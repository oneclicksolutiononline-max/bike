import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:image/image.dart' as im;
import 'package:path_provider/path_provider.dart';
import '../widgets/ios_ui.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

/// Lets the person move, zoom and turn [photo] inside a frame, and returns the
/// framed part, or null after Back. [ratio] is width over height.
Future<File?> cropPhoto(BuildContext context, File photo,
        {bool circle = false, double ratio = 1, int width = 900}) =>
    Navigator.of(context, rootNavigator: true).push<File>(CupertinoPageRoute(
        fullscreenDialog: true,
        builder: (_) => CropScreen(
            photo: photo, circle: circle, ratio: ratio, width: width)));

/// Where the photo lies relative to the frame.
class CropView {
  final Size image;
  final Size frame;
  int turns = 0;
  double zoom = 1;
  Offset shift = Offset.zero;
  CropView(this.image, this.frame);

  Size get _turned => turns.isOdd ? image.flipped : image;

  /// Screen points per photo pixel. At zoom 1 the photo just fills the frame.
  double get scale =>
      zoom *
      math.max(frame.width / _turned.width, frame.height / _turned.height);

  /// The frame never shows anything outside the photo.
  void settle() {
    zoom = zoom.clamp(1.0, 6.0);
    final x = math.max(0.0, (_turned.width * scale - frame.width) / 2);
    final y = math.max(0.0, (_turned.height * scale - frame.height) / 2);
    shift = Offset(shift.dx.clamp(-x, x), shift.dy.clamp(-y, y));
  }

  void turn() {
    turns = (turns + 1) % 4;
    shift = Offset(-shift.dy, shift.dx);
    settle();
  }

  void paint(Canvas canvas, Offset centre, double k, ui.Image img) {
    canvas
      ..save()
      ..translate(centre.dx + shift.dx * k, centre.dy + shift.dy * k)
      ..rotate(turns * math.pi / 2)
      ..scale(scale * k)
      ..drawImage(img, Offset(-img.width / 2, -img.height / 2),
          Paint()..filterQuality = FilterQuality.medium)
      ..restore();
  }
}

class CropScreen extends StatefulWidget {
  final File photo;
  final bool circle;
  final double ratio;
  final int width;
  const CropScreen(
      {super.key,
      required this.photo,
      required this.circle,
      required this.ratio,
      required this.width});

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  ui.Image? _img;
  CropView? _view;
  bool _failed = false;
  bool _busy = false;
  double _zoom0 = 1;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final codec = await ui.instantiateImageCodec(
          await widget.photo.readAsBytes(),
          targetWidth: 1800,
          allowUpscaling: false);
      final img = (await codec.getNextFrame()).image;
      if (mounted) setState(() => _img = img);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _img?.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final img = _img, view = _view;
    if (img == null || view == null || _busy) return;
    setState(() => _busy = true);
    try {
      final w = widget.width, h = (widget.width / widget.ratio).round();
      final rec = ui.PictureRecorder();
      view.paint(Canvas(rec), Offset(w / 2, h / 2), w / view.frame.width, img);
      final out = await rec.endRecording().toImage(w, h);
      final raw = await out.toByteData();
      out.dispose();
      final jpg = await compute(
          _encode, (bytes: raw!.buffer.asUint8List(), w: w, h: h));
      final f = File(
          '${(await getTemporaryDirectory()).path}/crop_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await f.writeAsBytes(jpg);
      if (mounted) Navigator.pop(context, f);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showSnack(context, 'The photo could not be saved.', error: true);
    }
  }

  static Uint8List _encode(({Uint8List bytes, int w, int h}) r) => im.encodeJpg(
      im.Image.fromBytes(
          width: r.w, height: r.h, bytes: r.bytes.buffer, numChannels: 4),
      quality: 88);

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: SafeArea(
            child: Column(children: [
              Row(children: [
                _icon(CupertinoIcons.xmark, 'Close',
                    () => Navigator.maybePop(context)),
                const Expanded(
                  child: Text('Move and zoom',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: Type.heading,
                          fontWeight: FontWeight.w600)),
                ),
                _icon(CupertinoIcons.rotate_right, 'Turn the photo', () {
                  HapticFeedback.selectionClick();
                  setState(() => _view?.turn());
                }),
              ]),
              Expanded(
                child: _failed
                    ? const Center(
                        child: Text('This photo cannot be opened.',
                            style: TextStyle(
                                color: Colors.white70, fontSize: Type.body)))
                    : _img == null
                        ? const CupertinoActivityIndicator(
                            color: Colors.white, radius: 14)
                        : LayoutBuilder(
                            builder: (_, box) => _editor(box.biggest)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                      onPressed: _img == null || _busy ? null : _save,
                      child: Text(_busy ? 'Saving' : 'Use photo')),
                ),
              ),
            ]),
          ),
        ),
      );

  Widget _icon(IconData i, String label, VoidCallback onTap) => IconButton(
      tooltip: tr(label),
      padding: const EdgeInsets.all(16),
      onPressed: onTap,
      icon: Icon(i, color: Colors.white, size: 23));

  Widget _editor(Size area) {
    final img = _img!;
    final w = math.min(area.width - 32, (area.height - 24) * widget.ratio);
    final frame = Size(w, w / widget.ratio);
    var v = _view;
    if (v == null || v.frame != frame) {
      v = _view =
          CropView(Size(img.width.toDouble(), img.height.toDouble()), frame)
            ..turns = v?.turns ?? 0
            ..zoom = v?.zoom ?? 1
            ..settle();
    }
    final view = v;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onScaleStart: (_) => _zoom0 = view.zoom,
      onScaleUpdate: (d) => setState(() {
        final before = view.zoom;
        view
          ..zoom = (_zoom0 * d.scale).clamp(1.0, 6.0)
          // Zooms around the fingers.
          ..shift =
              (view.shift - (d.localFocalPoint - area.center(Offset.zero))) *
                      (view.zoom / before) +
                  (d.localFocalPoint - area.center(Offset.zero)) +
                  d.focalPointDelta
          ..settle();
      }),
      onDoubleTap: () => setState(() => view
        ..zoom = view.zoom > 1.5 ? 1 : 2.4
        ..settle()),
      child: ClipRect(
        child: CustomPaint(
            size: area, painter: _CropPainter(img, view, widget.circle)),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  final ui.Image img;
  final CropView view;
  final bool circle;
  _CropPainter(this.img, this.view, this.circle);

  @override
  void paint(Canvas canvas, Size size) {
    final o = size.center(Offset.zero);
    view.paint(canvas, o, 1, img);
    final frame = Rect.fromCenter(
        center: o, width: view.frame.width, height: view.frame.height);
    final shape = Path();
    circle
        ? shape.addOval(frame)
        : shape.addRRect(
            RRect.fromRectAndRadius(frame, const Radius.circular(24)));
    canvas
      ..drawPath(
          Path.combine(PathOperation.difference,
              Path()..addRect(Offset.zero & size), shape),
          Paint()..color = const Color(0xB3000000))
      ..drawPath(
          shape,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = Colors.white);
  }

  @override
  bool shouldRepaint(_CropPainter old) => true;
}
