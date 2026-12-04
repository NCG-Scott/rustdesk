// NCG: macOS permissions on the customer page. Without Screen Recording and
// Accessibility the technician sees nothing and cannot click, and the stock
// permission cards are on the page customers never see.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/ncg_xp.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:url_launcher/url_launcher.dart';

const _kPrivacy =
    'x-apple.systempreferences:com.apple.preference.security?Privacy_';

class NcgMacPermissions extends StatefulWidget {
  const NcgMacPermissions({Key? key}) : super(key: key);

  @override
  State<NcgMacPermissions> createState() => _NcgMacPermissionsState();
}

class _NcgMacPermissionsState extends State<NcgMacPermissions> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (isMacOS) {
      _timer = Timer.periodic(
          const Duration(seconds: 2), (_) => setState(() {}));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Widget _button(String label, String pane, VoidCallback ask) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: NcgXpButton(
            label: label,
            primary: true,
            large: true,
            onPressed: () {
              // macOS shows its own prompt only once, so open the pane too
              ask();
              launchUrl(Uri.parse('$_kPrivacy$pane'));
            }),
      );

  @override
  Widget build(BuildContext context) {
    if (!isMacOS) return const SizedBox.shrink();
    final screen = bind.mainIsCanScreenRecording(prompt: false);
    final access = bind.mainIsProcessTrusted(prompt: false);
    final input = bind.mainIsCanInputMonitoring(prompt: false);
    if (screen && access && input) return const SizedBox.shrink();
    return Column(children: [
      Text(
          translate(
              'Your Mac needs your permission first. Click each button, then turn on NCG Remote Assistance in the window that opens.'),
          textAlign: TextAlign.center,
          style: ncgText(18)),
      if (!screen)
        _button(translate('Allow screen viewing'), 'ScreenCapture',
            () => bind.mainIsCanScreenRecording(prompt: true)),
      if (!access)
        _button(translate('Allow mouse and keyboard control'), 'Accessibility',
            () => bind.mainIsProcessTrusted(prompt: true)),
      if (!input)
        _button(translate('Allow keyboard input'), 'ListenEvent',
            () => bind.mainIsCanInputMonitoring(prompt: true)),
      const SizedBox(height: 8),
      Text(
          translate(
              'If your Mac asks you to quit and reopen the program, choose Quit & Reopen.'),
          textAlign: TextAlign.center,
          style: ncgText(16)),
    ]);
  }
}
