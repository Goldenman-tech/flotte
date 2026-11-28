import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'api.dart';
import 'config.dart';
import 'format.dart';
import 'theme.dart';

/// Logo FLOTTE (volant doré + nom espacé).
class FlotteLogo extends StatelessWidget {
  final bool big;
  const FlotteLogo({super.key, this.big = false});
  @override
  Widget build(BuildContext context) {
    final g = context.fc.gold;
    if (!big) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.trip_origin, color: g, size: 20),
        const SizedBox(width: 6),
        Text('FLOTTE', style: TextStyle(color: g, letterSpacing: 3, fontWeight: FontWeight.w600, fontSize: 16)),
      ]);
    }
    return Column(children: [
      Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: g, width: 2),
        ),
        child: Icon(Icons.local_taxi_outlined, color: g, size: 40),
      ),
      const SizedBox(height: 14),
      Text('FLOTTE', style: TextStyle(color: g, letterSpacing: 6, fontWeight: FontWeight.w600, fontSize: 26)),
      const SizedBox(height: 4),
      Text('Gestion de flotte taxi', style: TextStyle(color: context.fc.muted)),
    ]);
  }
}

/// « Application de Goldenman Technologies · Mise à jour 2026 · v1.0.0 »
class AppFooter extends StatelessWidget {
  const AppFooter({super.key});
  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: 11, color: context.fc.muted, height: 1.5);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: FutureBuilder<PackageInfo>(
        future: PackageInfo.fromPlatform(),
        builder: (_, s) => Text(
          'Application de ${Config.company}\nMise à jour ${Config.buildYear}'
          '${s.hasData ? ' · v${s.data!.version}' : ''}',
          textAlign: TextAlign.center,
          style: style,
        ),
      ),
    );
  }
}

/// Carte à bord fin.
class Tile extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? borderColor;
  final VoidCallback? onTap;
  const Tile({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.borderColor, this.onTap});
  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Material(
      color: fc.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor ?? fc.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
  }
}

/// Gros bouton carré icône + texte (actions du chauffeur).
class ActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  const ActionTile({super.key, required this.icon, required this.label, required this.onTap, this.color});
  @override
  Widget build(BuildContext context) {
    final c = color ?? context.fc.gold;
    return Tile(
      onTap: onTap,
      borderColor: color?.withValues(alpha: 0.5),
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
      child: Column(children: [
        Icon(icon, color: c, size: 30),
        const SizedBox(height: 8),
        Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w500)),
      ]),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 20, 2, 8),
        child: Row(children: [
          Expanded(
            child: Text(text.toUpperCase(),
                style: TextStyle(color: context.fc.gold, letterSpacing: 2, fontSize: 12, fontWeight: FontWeight.w600)),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}

class Muted extends StatelessWidget {
  final String text;
  final double size;
  final TextAlign? align;
  const Muted(this.text, {super.key, this.size = 12, this.align});
  @override
  Widget build(BuildContext context) =>
      Text(text, textAlign: align, style: TextStyle(color: context.fc.muted, fontSize: size));
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  const EmptyState({super.key, required this.icon, required this.title, this.body});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
        child: Column(children: [
          Icon(icon, color: context.fc.gold, size: 36),
          const SizedBox(height: 10),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
          if (body != null) ...[const SizedBox(height: 4), Muted(body!, align: TextAlign.center, size: 13)],
        ]),
      );
}

/// Pastille de statut (en attente / validé / rejeté).
class StatusChip extends StatelessWidget {
  final String status;
  const StatusChip(this.status, {super.key});
  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final (label, color) = switch (status) {
      'validated' => ('validé', fc.ok),
      'rejected' => ('rejeté', fc.debt),
      'traite' => ('traité', fc.ok),
      'ouvert' => ('ouvert', fc.gold),
      _ => ('en attente', fc.gold),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Text(label, style: TextStyle(color: color, fontSize: 11)),
    );
  }
}

class Avatar extends StatelessWidget {
  final String initials;
  const Avatar(this.initials, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: context.fc.gold)),
        child: Text(initials, style: TextStyle(color: context.fc.gold, fontWeight: FontWeight.w600)),
      );
}

/// Champ montant (chiffres seulement).
class AmountField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  const AmountField({super.key, required this.controller, this.label = 'Montant (FCFA)'});
  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
        decoration: InputDecoration(labelText: label, suffixText: 'FCFA'),
        validator: (v) => (int.tryParse(v ?? '') ?? 0) <= 0 ? 'Entrez un montant' : null,
      );
}

/// Photo prise avec l'appareil photo de l'application uniquement (pas la galerie).
class PhotoField extends StatefulWidget {
  final String label;
  final ValueChanged<Uint8List?> onChanged;
  const PhotoField({super.key, required this.label, required this.onChanged});
  @override
  State<PhotoField> createState() => _PhotoFieldState();
}

class _PhotoFieldState extends State<PhotoField> {
  Uint8List? bytes;

  Future<void> _take() async {
    final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 60, maxWidth: 1600);
    if (x == null) return;
    final b = await x.readAsBytes();
    setState(() => bytes = b);
    widget.onChanged(b);
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Tile(
      onTap: _take,
      padding: const EdgeInsets.all(10),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 64,
            height: 64,
            child: bytes != null
                ? Image.memory(bytes!, fit: BoxFit.cover)
                : Container(color: fc.border, child: Icon(Icons.photo_camera_outlined, color: fc.gold)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.label, style: const TextStyle(fontWeight: FontWeight.w500)),
            Muted(bytes == null ? 'Toucher pour prendre la photo' : 'Toucher pour reprendre'),
          ]),
        ),
        if (bytes != null)
          IconButton(
            tooltip: 'Retirer',
            onPressed: () {
              setState(() => bytes = null);
              widget.onChanged(null);
            },
            icon: Icon(Icons.close, color: fc.muted),
          ),
      ]),
    );
  }
}

/// Bouton « Voir la photo » (lien sécurisé valable 1 h).
class PhotoButton extends StatelessWidget {
  final String? path;
  const PhotoButton(this.path, {super.key});
  @override
  Widget build(BuildContext context) {
    if (path == null) return const SizedBox.shrink();
    return TextButton.icon(
      icon: const Icon(Icons.image_outlined, size: 18),
      label: const Text('Voir la photo'),
      onPressed: () async {
        try {
          final url = await Api.photoUrl(path!);
          if (!context.mounted) return;
          showDialog(
            context: context,
            builder: (_) => Dialog(
              clipBehavior: Clip.antiAlias,
              child: InteractiveViewer(
                child: Image.network(url, fit: BoxFit.contain,
                    loadingBuilder: (c, w, p) =>
                        p == null ? w : const SizedBox(height: 240, child: Center(child: CircularProgressIndicator()))),
              ),
            ),
          );
        } catch (e) {
          if (context.mounted) showError(context, e);
        }
      },
    );
  }
}

void showError(BuildContext context, Object e) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(errorText(e)),
    backgroundColor: Theme.of(context).colorScheme.error,
  ));
}

void showOk(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// Choix d'une date (passée) avec un bouton.
class DateField extends StatelessWidget {
  final DateTime value;
  final ValueChanged<DateTime> onChanged;
  final String label;
  final DateTime? firstDate, lastDate;
  final bool empty;
  const DateField({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'Date',
    this.firstDate,
    this.lastDate,
    this.empty = false,
  });
  @override
  Widget build(BuildContext context) => Tile(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: () async {
          final d = await showDatePicker(
            context: context,
            initialDate: value,
            firstDate: firstDate ?? DateTime(2020),
            lastDate: lastDate ?? DateTime.now(),
            initialEntryMode: DatePickerEntryMode.calendarOnly,
          );
          if (d != null) onChanged(d);
        },
        child: Row(children: [
          Icon(Icons.calendar_today_outlined, color: context.fc.gold, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(empty ? '$label : à choisir' : '$label : ${dateLong(value)}')),
          Icon(Icons.edit_outlined, color: context.fc.muted, size: 18),
        ]),
      );
}

/// Liste qui se recharge en tirant vers le bas, avec gestion du chargement et des erreurs.
class AsyncList<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext, T, Future<void> Function() reload) builder;
  const AsyncList({super.key, required this.load, required this.builder});
  @override
  State<AsyncList<T>> createState() => AsyncListState<T>();
}

class AsyncListState<T> extends State<AsyncList<T>> {
  late Future<T> _future = widget.load();

  Future<void> reload() async {
    final f = widget.load();
    setState(() => _future = f);
    try {
      await f;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        color: context.fc.gold,
        onRefresh: reload,
        child: FutureBuilder<T>(
          future: _future,
          builder: (context, s) {
            if (s.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (s.hasError) {
              return ListView(children: [
                EmptyState(icon: Icons.wifi_off, title: 'Chargement impossible', body: errorText(s.error!)),
                Center(child: TextButton(onPressed: reload, child: const Text('Réessayer'))),
              ]);
            }
            return widget.builder(context, s.data as T, reload);
          },
        ),
      );
}
