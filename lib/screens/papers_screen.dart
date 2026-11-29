import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'profile_setup.dart';

/// « Papiers » : carte d'identité, permis et autres documents d'une personne.
/// Le chauffeur peut les montrer en grand (contrôle de police).
class PapersScreen extends StatelessWidget {
  final Profile member, viewer;
  const PapersScreen({super.key, required this.member, required this.viewer});

  bool get _isMe => member.id == viewer.id;

  @override
  Widget build(BuildContext context) => AsyncList<(Profile, List<Map<String, dynamic>>)>(
        load: () async => (await Api.profile(member.id), await Api.documents(member.id)),
        builder: (context, data, reload) {
          final (m, docs) = data;
          final fc = context.fc;
          final contracts = docs.where((d) => d['category'] == 'contrat').toList();
          final others = docs.where((d) => d['category'] != 'contrat').toList();
          final canEditContract = viewer.isManager && !_isMe;
          Future<void> openDoc([Map<String, dynamic>? d, String category = 'autre']) async {
            final cat = (d?['category'] as String?) ?? category;
            if (cat == 'contrat' && !canEditContract) {
              final photos = d == null ? <PhotoRef>[] : photosOf(d);
              if (photos.isNotEmpty) {
                await Navigator.push(context,
                    MaterialPageRoute(builder: (_) => PhotoViewer(photos: photos, title: d!['name'] as String)));
              }
              return;
            }
            final ok = await Navigator.push<bool>(context,
                MaterialPageRoute(builder: (_) => DocumentForm(member: m, by: viewer, doc: d, category: cat)));
            if (ok == true) reload();
          }

          Widget docTile(Map<String, dynamic> d) {
            final photos = photosOf(d);
            final contract = d['category'] == 'contrat';
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Tile(
                onTap: () => openDoc(d),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(contract ? Icons.handshake_outlined : Icons.description_outlined, color: fc.gold),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(d['name'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (d['number'] != null) Text('N° ${d['number']}', style: TextStyle(color: fc.gold)),
                      ]),
                    ),
                    Icon(contract && !canEditContract ? Icons.visibility_outlined : Icons.edit_outlined,
                        color: fc.muted, size: 18),
                  ]),
                  if (photos.isNotEmpty) ...[const SizedBox(height: 8), PhotosView(photos, size: 56)],
                ]),
              ),
            );
          }

          Widget idCard(String title, String? number, String? path, IconData icon) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Tile(
                  onTap: path == null
                      ? null
                      : () => Navigator.push(context,
                          MaterialPageRoute(builder: (_) => PhotoViewer(photos: [PhotoRef(path, 'camera')], title: title))),
                  child: Row(children: [
                    Icon(icon, color: fc.gold, size: 30),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (number != null) Text('N° $number', style: TextStyle(color: fc.gold)),
                        Muted(path == null ? 'Pas encore fourni' : 'Toucher pour afficher en grand'),
                      ]),
                    ),
                    if (path != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(width: 70, height: 48, child: PhotosView([PhotoRef(path, 'camera')], size: 48)),
                      ),
                  ]),
                ),
              );

          return ListView(padding: const EdgeInsets.all(16), children: [
            if (m.isDriver) ...[
              const SectionTitle('Pièces principales'),
              idCard('Carte d\'identité', m.idNumber, m.idPhotoPath, Icons.badge_outlined),
              idCard('Permis de conduire', null, m.licensePhotoPath, Icons.directions_car_outlined),
              if (_isMe)
                TextButton.icon(
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Modifier mes informations et pièces'),
                  onPressed: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => ProfileSetupScreen(me: m)));
                    reload();
                  },
                ),
            ],
            if (m.isDriver) ...[
              SectionTitle('Contrat (${contracts.length})',
                  trailing: canEditContract
                      ? TextButton.icon(
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Déposer'),
                          onPressed: () => openDoc(null, 'contrat'),
                        )
                      : null),
              if (contracts.isEmpty) const Muted('Aucun contrat déposé pour l\'instant.'),
              ...contracts.map(docTile),
            ],
            SectionTitle('Autres documents (${others.length})',
                trailing: TextButton.icon(
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Ajouter'),
                  onPressed: () => openDoc(),
                )),
            if (others.isEmpty)
              const EmptyState(
                icon: Icons.folder_open_outlined,
                title: 'Aucun autre document',
                body: 'Assurance, attestation, carte de transport… Ajoutez-en autant qu\'il faut.',
              ),
            ...others.map(docTile),
            const AppFooter(),
          ]);
        },
      );
}

/// Ajouter ou modifier un document : nom, numéro (facultatif), photos.
class DocumentForm extends StatefulWidget {
  final Profile member, by;
  final Map<String, dynamic>? doc;
  final String category;
  const DocumentForm({super.key, required this.member, required this.by, this.doc, this.category = 'autre'});
  @override
  State<DocumentForm> createState() => _DocumentFormState();
}

class _DocumentFormState extends State<DocumentForm> {
  late final _name = TextEditingController(text: widget.doc?['name'] as String? ?? '');
  late final _number = TextEditingController(text: widget.doc?['number'] as String? ?? '');
  late List<PhotoRef> _kept = widget.doc == null ? [] : photosOf(widget.doc!);
  List<PickedPhoto> _new = [];
  final _form = GlobalKey<FormState>();
  bool _busy = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_kept.isEmpty && _new.isEmpty) {
      showError(context, 'Ajoutez au moins une photo du document.');
      return;
    }
    setState(() => _busy = true);
    try {
      final added = await Api.uploadPhotos(widget.by, 'documents', _new);
      await Api.saveDocument(
        id: widget.doc?['id'] as String?,
        member: widget.member,
        name: _name.text.trim(),
        number: _number.text.trim().isEmpty ? null : _number.text.trim(),
        photos: [..._kept, ...added],
        category: widget.category,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Supprimer ce document ?'),
        content: Text(_name.text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await Api.deleteDocument(widget.doc!['id'] as String);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.category == 'contrat' ? 'Contrat' : (widget.doc == null ? 'Nouveau document' : 'Document')),
          actions: [
            if (widget.doc != null)
              IconButton(tooltip: 'Supprimer', icon: const Icon(Icons.delete_outline), onPressed: _delete),
          ],
        ),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Nom du document', hintText: 'Carte de transport'),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Entrez le nom du document' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _number,
              decoration: const InputDecoration(labelText: 'Numéro (facultatif)'),
            ),
            if (_kept.isNotEmpty) ...[
              const SectionTitle('Photos enregistrées'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (var i = 0; i < _kept.length; i++)
                  Stack(children: [
                    PhotosView([_kept[i]], size: 72),
                    Positioned(
                      right: 0,
                      top: 0,
                      child: InkWell(
                        onTap: () => setState(() => _kept.removeAt(i)),
                        child: Container(
                          decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                          padding: const EdgeInsets.all(2),
                          child: const Icon(Icons.close, size: 16, color: Colors.white),
                        ),
                      ),
                    ),
                  ]),
              ]),
            ],
            const SizedBox(height: 12),
            MultiPhotoField(
              label: 'Ajouter des photos (recto, verso…)',
              max: 5,
              onChanged: (p) => _new = p,
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Envoi…' : 'Enregistrer')),
          ]),
        ),
      );
}
