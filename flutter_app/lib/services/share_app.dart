import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../l10n/tongue.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/ios_ui.dart';
import '../screens/modals.dart';
import '../widgets/words.dart';

/// Hands My Bike on: as a link that downloads by itself, or as the app itself.
Future<void> shareMyBike(BuildContext context, String server) =>
    showBikeSheet<void>(context, 'Share My Bike',
        _Ways(link: '$server/get?l=${Tongue.code.value}'));

class _Ways extends StatefulWidget {
  final String link;
  const _Ways({required this.link});

  @override
  State<_Ways> createState() => _WaysState();
}

class _WaysState extends State<_Ways> {
  static const _phone = MethodChannel('com.mybike.my_bike/updater');
  bool _busy = false;

  Future<void> _link() async {
    await Share.share(
        '${tr('My Bike: petrol, trips, service and papers of your bike in one app.')}\n${widget.link}');
    if (mounted) Navigator.pop(context);
  }

  Future<void> _file() async {
    setState(() => _busy = true);
    String? path;
    try {
      path = (await _phone.invokeMapMethod<String, dynamic>('ownFile'))?['path']
          as String?;
    } catch (_) {}
    if (!mounted) return;
    setState(() => _busy = false);
    if (path == null) {
      showSnack(context, 'The app file could not be read. Share the link.',
          error: true);
      return;
    }
    await Share.shareXFiles(
        [XFile(path, mimeType: 'application/vnd.android.package-archive')]);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Section(children: [
          RowTile(
              icon: CupertinoIcons.link,
              title: 'Send the link',
              subtitle:
                  'The download starts by itself when it is opened, and the page shows how to install.',
              chevron: true,
              onTap: _link),
          RowTile(
              icon: CupertinoIcons.device_phone_portrait,
              title: 'Send the app itself',
              subtitle:
                  'With Quick Share to a phone next to you, or as a file. No download from the internet.',
              trailing: _busy ? const CupertinoActivityIndicator() : null,
              chevron: !_busy,
              onTap: _busy ? null : _file),
        ]),
        Text(own(widget.link.split('?').first),
            textAlign: TextAlign.center,
            style:
                TextStyle(fontSize: Type.small, color: context.palette.muted)),
      ]);
}
