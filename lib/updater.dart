import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'config.dart';

class UpdateInfo {
  final String version;
  final int build;
  final int minBuild;
  final String apkUrl;
  final String notes;
  final bool mandatory;
  const UpdateInfo(this.version, this.build, this.minBuild, this.apkUrl, this.notes, this.mandatory);
}

/// Mise à jour hors Play Store : lit version.json publié avec chaque APK.
class Updater {
  static bool _shownThisSession = false;

  static Future<UpdateInfo?> check() async {
    if (Config.updateUrl.isEmpty) return null;
    try {
      final r = await http
          .get(Uri.parse('${Config.updateUrl}?t=${DateTime.now().millisecondsSinceEpoch}'))
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final current = await currentBuild();
      final build = (j['build'] as num).toInt();
      final minBuild = ((j['min_build'] ?? 0) as num).toInt();
      if (build <= current) return null;
      return UpdateInfo(
        j['version'].toString(),
        build,
        minBuild,
        await _apkFor(j),
        (j['notes'] ?? '') as String,
        current < minBuild,
      );
    } catch (_) {
      return null;
    }
  }

  /// Numéro de build installé. Les APK par processeur ajoutent 1000, 2000… : on les retire.
  static Future<int> currentBuild() async =>
      (int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0) % 1000;

  /// Choisit l'APK le plus léger compatible avec le processeur du téléphone.
  static Future<String> _apkFor(Map<String, dynamic> j) async {
    final fallback = j['apk_url'] as String;
    final apks = j['apks'];
    if (apks is! Map || !Platform.isAndroid) return fallback;
    try {
      final abis = (await DeviceInfoPlugin().androidInfo).supportedAbis;
      for (final abi in abis) {
        final url = apks[abi];
        if (url is String) return url;
      }
    } catch (_) {}
    return (apks['universal'] as String?) ?? fallback;
  }

  /// Vérifie au démarrage et propose la mise à jour (obligatoire ou non).
  static Future<void> checkAndPrompt(BuildContext context, {bool manual = false}) async {
    if (_shownThisSession && !manual) return;
    final info = await check();
    if (!context.mounted) return;
    if (info == null) {
      if (manual) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Vous avez déjà la dernière version.')));
      }
      return;
    }
    _shownThisSession = true;
    await showDialog(
      context: context,
      barrierDismissible: !info.mandatory,
      builder: (_) => _UpdateDialog(info),
    );
  }

  static Future<void> downloadAndInstall(UpdateInfo u, void Function(double) onProgress) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/flotte-${u.build}.apk');
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(u.apkUrl)));
      if (res.statusCode != 200) throw 'Téléchargement impossible (${res.statusCode})';
      final total = res.contentLength ?? 0;
      final sink = file.openWrite();
      var got = 0;
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress(got / total);
      }
      await sink.close();
    } finally {
      client.close();
    }
    await OpenFilex.open(file.path, type: 'application/vnd.android.package-archive');
  }
}

class _UpdateDialog extends StatefulWidget {
  final UpdateInfo info;
  const _UpdateDialog(this.info);
  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  double? progress;
  String? error;

  Future<void> _go() async {
    setState(() {
      progress = 0;
      error = null;
    });
    try {
      await Updater.downloadAndInstall(widget.info, (p) => setState(() => progress = p));
      if (mounted && !widget.info.mandatory) Navigator.pop(context);
    } catch (e) {
      setState(() {
        progress = null;
        error = 'Échec : $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.info;
    return PopScope(
      canPop: !i.mandatory,
      child: AlertDialog(
        title: Text(i.mandatory ? 'Mise à jour obligatoire' : 'Nouvelle version ${i.version}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (i.mandatory) const Text('Cette version est nécessaire pour continuer à utiliser Flotte.\n'),
            if (i.notes.isNotEmpty) Text(i.notes),
            if (progress != null) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: progress == 0 ? null : progress),
              const SizedBox(height: 6),
              Text('${((progress ?? 0) * 100).round()} %'),
            ],
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 12),
            const Text(
              'Android vous demandera de confirmer l\'installation. '
              'La première fois, autorisez Flotte à installer des applications.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          if (!i.mandatory)
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Plus tard')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(120, 44)),
            onPressed: progress != null ? null : _go,
            child: const Text('Mettre à jour'),
          ),
        ],
      ),
    );
  }
}
