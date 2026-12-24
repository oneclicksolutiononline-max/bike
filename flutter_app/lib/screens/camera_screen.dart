import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../theme.dart';
import '../widgets/ios_ui.dart';
import '../services/app_lock.dart';
import '../services/consents.dart';
import '../widgets/words.dart';
import '../l10n/tongue.dart';
import '../layout.dart';

/// Takes a photo inside the app and returns it, or null after Back.
///
/// The phone's own camera app is not used: Android may close My Bike while
/// another app is in front, and the form being filled would be lost.
Future<File?> takePhoto(BuildContext context, {String hint = ''}) async {
  if (!await Consents.need('photos') || !context.mounted) return null;
  return Navigator.of(context, rootNavigator: true).push<File>(
      CupertinoPageRoute(
          fullscreenDialog: true, builder: (_) => CameraScreen(hint: hint)));
}

class CameraScreen extends StatefulWidget {
  final String hint;
  const CameraScreen({super.key, required this.hint});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  CameraController? _camera;
  bool _failed = false;
  bool _busy = false;
  bool _torch = false;
  File? _shot;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  Future<void> _open() async {
    CameraController? c;
    try {
      final all = await availableCameras();
      final back = all.firstWhere(
          (d) => d.lensDirection == CameraLensDirection.back,
          orElse: () => all.first);
      c = CameraController(back, ResolutionPreset.veryHigh, enableAudio: false);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        _camera = c;
        _failed = false;
        _torch = false;
      });
    } catch (_) {
      unawaited(c?.dispose());
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android takes the camera away in the background.
    if (state == AppLifecycleState.inactive) {
      final c = _camera;
      if (c == null) return;
      setState(() => _camera = null);
      unawaited(c.dispose());
    } else if (state == AppLifecycleState.resumed && _camera == null) {
      unawaited(_open());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera?.dispose();
    super.dispose();
  }

  Future<void> _take() async {
    final c = _camera;
    if (c == null || _busy) return;
    setState(() => _busy = true);
    try {
      final x = await c.takePicture();
      unawaited(HapticFeedback.mediumImpact());
      if (_torch) await c.setFlashMode(FlashMode.off);
      if (mounted) setState(() => _shot = File(x.path));
    } catch (_) {
      if (mounted) {
        showSnack(context, 'The photo could not be taken.', error: true);
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _gallery() async {
    AppLock.excuseOnce();
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 2000, imageQuality: 85);
    if (x != null && mounted) Navigator.pop(context, File(x.path));
  }

  Future<void> _toggleTorch() async {
    final c = _camera;
    if (c == null) return;
    try {
      await c.setFlashMode(_torch ? FlashMode.off : FlashMode.torch);
      setState(() => _torch = !_torch);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final shot = _shot;
    final c = _camera;
    return PopScope(
      // Back from the preview returns to the camera, then to the form.
      canPop: shot == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _shot = null);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: SafeArea(
            child: Column(
              children: [
                Row(
                  children: [
                    _round(CupertinoIcons.xmark, 'Close',
                        () => Navigator.maybePop(context)),
                    const Spacer(),
                    if (shot == null && c != null)
                      _round(
                          _torch
                              ? CupertinoIcons.bolt_fill
                              : CupertinoIcons.bolt_slash,
                          _torch ? 'Turn the light off' : 'Turn the light on',
                          _toggleTorch),
                  ],
                ),
                Expanded(
                  child: Center(
                    child: shot != null
                        ? Image.file(shot, fit: BoxFit.contain)
                        : c != null
                            ? CameraPreview(c)
                            : _failed
                                ? const Padding(
                                    padding: EdgeInsets.all(32),
                                    child: Text(
                                      'The camera could not be opened. Allow camera access for My Bike in Android settings, or choose a photo below.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          color: Colors.white70,
                                          fontSize: Type.label,
                                          height: 1.45),
                                    ),
                                  )
                                : const CupertinoActivityIndicator(
                                    color: Colors.white, radius: 14),
                  ),
                ),
                if (shot == null && widget.hint.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                    child: Text(widget.hint,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: Type.label)),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
                  child: shot != null ? _review(shot) : _controls(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _round(IconData icon, String label, VoidCallback onTap) => IconButton(
      tooltip: tr(label),
      padding: const EdgeInsets.all(16),
      onPressed: onTap,
      icon: Icon(icon, color: Colors.white, size: 23));

  Widget _review(File shot) => Row(children: [
        Expanded(
          child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.white12,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(64, Touch.button)),
              onPressed: () => setState(() => _shot = null),
              child: const Text('Retake')),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton(
              onPressed: () => Navigator.pop(context, shot),
              child: const Text('Use photo')),
        ),
      ]);

  Widget _controls() => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _round(CupertinoIcons.photo, 'Choose from gallery', _gallery),
          Semantics(
            button: true,
            label: tr('Take photo'),
            child: GestureDetector(
              onTap: _take,
              child: Container(
                width: 76,
                height: 76,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 4)),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: _camera == null
                          ? Colors.white24
                          : _busy
                              ? BikeColors.primary
                              : Colors.white,
                      shape: BoxShape.circle),
                ),
              ),
            ),
          ),
          const SizedBox(width: 55),
        ],
      );
}
