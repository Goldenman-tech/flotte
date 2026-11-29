import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'api.dart';
import 'badges.dart';
import 'config.dart';
import 'format.dart';
import 'models.dart';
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
  final String? badgeKey;
  const ActionTile({super.key, required this.icon, required this.label, required this.onTap, this.color, this.badgeKey});
  @override
  Widget build(BuildContext context) {
    final c = color ?? context.fc.gold;
    return Tile(
      onTap: onTap,
      borderColor: color?.withValues(alpha: 0.5),
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
      child: Column(children: [
        BadgeIcon(icon, badgeKey: badgeKey, color: c, size: 30),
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
      'rejete' => ('rejeté', fc.debt),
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

/// Demande « Appareil photo » ou « Galerie » puis renvoie la photo choisie.
Future<PickedPhoto?> pickPhoto(BuildContext context) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: Icon(Icons.photo_camera_outlined, color: ctx.fc.gold),
          title: const Text('Appareil photo'),
          subtitle: const Text('Photo prise sur le moment'),
          onTap: () => Navigator.pop(ctx, ImageSource.camera),
        ),
        ListTile(
          leading: Icon(Icons.photo_library_outlined, color: ctx.fc.gold),
          title: const Text('Galerie'),
          subtitle: const Text('Capture d\'écran, facture déjà enregistrée…'),
          onTap: () => Navigator.pop(ctx, ImageSource.gallery),
        ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (source == null) return null;
  final x = await ImagePicker().pickImage(source: source, imageQuality: 60, maxWidth: 1600);
  if (x == null) return null;
  return PickedPhoto(await x.readAsBytes(), source == ImageSource.camera ? 'camera' : 'gallery');
}

/// Pastille « sur le moment » / « galerie » (anti-fraude).
class SourceBadge extends StatelessWidget {
  final String source;
  const SourceBadge(this.source, {super.key});
  @override
  Widget build(BuildContext context) {
    final gallery = source == 'gallery';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(6)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(gallery ? Icons.photo_library_outlined : Icons.photo_camera_outlined, size: 11, color: Colors.white),
        const SizedBox(width: 3),
        Text(gallery ? 'galerie' : 'sur le moment', style: const TextStyle(fontSize: 9, color: Colors.white)),
      ]),
    );
  }
}

/// Une seule photo (pièces d'identité) : appareil photo ou galerie.
class PhotoField extends StatefulWidget {
  final String label;
  final ValueChanged<PickedPhoto?> onChanged;
  const PhotoField({super.key, required this.label, required this.onChanged});
  @override
  State<PhotoField> createState() => _PhotoFieldState();
}

class _PhotoFieldState extends State<PhotoField> {
  PickedPhoto? photo;

  Future<void> _take() async {
    final p = await pickPhoto(context);
    if (p == null) return;
    setState(() => photo = p);
    widget.onChanged(p);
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
            child: photo != null
                ? Image.memory(photo!.bytes, fit: BoxFit.cover)
                : Container(color: fc.border, child: Icon(Icons.add_a_photo_outlined, color: fc.gold)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.label, style: const TextStyle(fontWeight: FontWeight.w500)),
            Muted(photo == null ? 'Toucher : appareil photo ou galerie' : 'Toucher pour remplacer'),
          ]),
        ),
        if (photo != null)
          IconButton(
            tooltip: 'Retirer',
            onPressed: () {
              setState(() => photo = null);
              widget.onChanged(null);
            },
            icon: Icon(Icons.close, color: fc.muted),
          ),
      ]),
    );
  }
}

/// Jusqu'à [max] photos : appareil photo ou galerie, chacune marquée de son origine.
class MultiPhotoField extends StatefulWidget {
  final String label;
  final int max;
  final ValueChanged<List<PickedPhoto>> onChanged;
  const MultiPhotoField({super.key, required this.label, required this.onChanged, this.max = 5});
  @override
  State<MultiPhotoField> createState() => _MultiPhotoFieldState();
}

class _MultiPhotoFieldState extends State<MultiPhotoField> {
  final photos = <PickedPhoto>[];

  Future<void> _add() async {
    final p = await pickPhoto(context);
    if (p == null) return;
    setState(() => photos.add(p));
    widget.onChanged(List.of(photos));
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Tile(
      padding: const EdgeInsets.all(10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(widget.label, style: const TextStyle(fontWeight: FontWeight.w500))),
          Muted('${photos.length}/${widget.max}'),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < photos.length; i++)
            Stack(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(photos[i].bytes, width: 72, height: 72, fit: BoxFit.cover),
              ),
              Positioned(left: 3, bottom: 3, child: SourceBadge(photos[i].source)),
              Positioned(
                right: 0,
                top: 0,
                child: InkWell(
                  onTap: () {
                    setState(() => photos.removeAt(i));
                    widget.onChanged(List.of(photos));
                  },
                  child: Container(
                    decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                    padding: const EdgeInsets.all(2),
                    child: const Icon(Icons.close, size: 16, color: Colors.white),
                  ),
                ),
              ),
            ]),
          if (photos.length < widget.max)
            InkWell(
              onTap: _add,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: fc.gold.withValues(alpha: 0.6)),
                ),
                child: Icon(Icons.add_a_photo_outlined, color: fc.gold),
              ),
            ),
        ]),
      ]),
    );
  }
}

/// Miniatures de photos enregistrées ; toucher pour voir en grand.
class PhotosView extends StatelessWidget {
  final List<PhotoRef> photos;
  final double size;
  const PhotosView(this.photos, {super.key, this.size = 64});
  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (var i = 0; i < photos.length; i++)
        InkWell(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => PhotoViewer(photos: photos, initial: i)),
          ),
          child: Stack(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(width: size, height: size, child: _SignedImage(photos[i].path, fit: BoxFit.cover)),
            ),
            Positioned(left: 2, bottom: 2, child: SourceBadge(photos[i].source)),
          ]),
        ),
    ]);
  }
}

class _SignedImage extends StatelessWidget {
  final String path;
  final BoxFit fit;
  const _SignedImage(this.path, {this.fit = BoxFit.contain});
  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
        future: Api.photoUrl(path),
        builder: (context, s) {
          if (!s.hasData) {
            return Container(
              color: context.fc.border,
              alignment: Alignment.center,
              child: s.hasError
                  ? Icon(Icons.broken_image_outlined, color: context.fc.muted)
                  : const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            );
          }
          return Image.network(s.data!,
              fit: fit,
              errorBuilder: (_, __, ___) => Icon(Icons.broken_image_outlined, color: context.fc.muted),
              loadingBuilder: (c, w, p) => p == null ? w : const Center(child: CircularProgressIndicator()));
        },
      );
}

/// Photos en plein écran (zoom avec deux doigts), à faire défiler.
class PhotoViewer extends StatelessWidget {
  final List<PhotoRef> photos;
  final int initial;
  final String? title;
  const PhotoViewer({super.key, required this.photos, this.initial = 0, this.title});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(title ?? 'Photos', style: const TextStyle(color: Colors.white)),
        ),
        body: PageView.builder(
          controller: PageController(initialPage: initial),
          itemCount: photos.length,
          itemBuilder: (_, i) => Stack(children: [
            Positioned.fill(child: InteractiveViewer(maxScale: 5, child: _SignedImage(photos[i].path))),
            Positioned(
              left: 12,
              bottom: 24,
              child: Transform.scale(scale: 1.6, alignment: Alignment.bottomLeft, child: SourceBadge(photos[i].source)),
            ),
          ]),
        ),
      );
}

/// Bouton « Voir la photo » (une ancienne photo seule).
class PhotoButton extends StatelessWidget {
  final String? path;
  final String label;
  const PhotoButton(this.path, {super.key, this.label = 'Voir la photo'});
  @override
  Widget build(BuildContext context) {
    if (path == null) return const SizedBox.shrink();
    return TextButton.icon(
      icon: const Icon(Icons.image_outlined, size: 18),
      label: Text(label),
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => PhotoViewer(photos: [PhotoRef(path!, 'camera')], title: label)),
      ),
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

/// Charge une donnée une seule fois (rechargée quand le widget est recréé).
class FetchOnce<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data) builder;
  const FetchOnce({super.key, required this.load, required this.builder});
  @override
  State<FetchOnce<T>> createState() => _FetchOnceState<T>();
}

class _FetchOnceState<T> extends State<FetchOnce<T>> {
  late final Future<T> _future = widget.load();
  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _future,
        builder: (context, s) {
          if (s.hasError) return Padding(padding: const EdgeInsets.all(12), child: Text(errorText(s.error!)));
          if (!s.hasData) return const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator());
          return widget.builder(context, s.data as T);
        },
      );
}
