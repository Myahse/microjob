import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../api/models.dart';
import '../state/session.dart';
import '../theme.dart';
import '../util/format.dart';
import '../widgets/map.dart';
import '../widgets/sheet.dart';
import 'job_detail_screen.dart';

/// Ordering a job like a ride: move the map under the pin to set the
/// place, fill the sheet, press Commander.
class PostJobScreen extends StatefulWidget {
  const PostJobScreen({super.key, this.categoryId});
  final int? categoryId;

  @override
  State<PostJobScreen> createState() => _PostJobScreenState();
}

class _PostJobScreenState extends State<PostJobScreen> {
  final map = MapController();
  List<Category> categories = [];
  int? categoryId;
  int? skillId;
  late LatLng place;
  late String zone;
  final title = TextEditingController();
  final description = TextEditingController();
  final address = TextEditingController();
  final budget = TextEditingController();
  DateTime? scheduledAt;
  int duration = 60;
  String mode = 'fixed';
  final photos = <String>[];
  bool busy = false;

  @override
  void initState() {
    super.initState();
    categoryId = widget.categoryId;
    final s = context.read<Session>();
    final u = s.user!;
    place = u.latitude != null ? LatLng(u.latitude!, u.longitude!) : zoneCenter(u.zone);
    zone = nearestZone(place);
    s.api
        .categories()
        .then((c) => mounted ? setState(() => categories = c) : null)
        .catchError((Object e) => mounted ? toast(context, e) : null);
    budget.addListener(() => setState(() {}));
  }

  Category? get category => categories.where((c) => c.id == categoryId).firstOrNull;

  Future<void> locate() async {
    try {
      final p = await currentPosition();
      map.move(LatLng(p.latitude, p.longitude), 16);
      setState(() => (place = LatLng(p.latitude, p.longitude), zone = nearestZone(place)));
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> pickWhen() async {
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 60)),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 18, minute: 0));
    if (t == null) return;
    setState(() => scheduledAt = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  Future<void> pickPhoto() async {
    final api = context.read<Session>().api;
    final img = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 80);
    if (img == null) return;
    try {
      final url = await api.upload(await img.readAsBytes(), img.name);
      setState(() => photos.add(url));
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<void> submit() async {
    if (categoryId == null) return toast(context, 'Choisissez un service');
    if (title.text.trim().length < 3) return toast(context, 'Dites en quelques mots ce dont vous avez besoin');
    if (mode == 'fixed' && (int.tryParse(budget.text) ?? 0) <= 0) return toast(context, 'Indiquez votre prix');
    final api = context.read<Session>().api;
    setState(() => busy = true);
    try {
      final (job, notified) = await api.createJob({
        'category_id': categoryId,
        'skill_id': skillId,
        'title': title.text,
        'description': description.text,
        'latitude': place.latitude,
        'longitude': place.longitude,
        'address': address.text,
        'zone': zone,
        'pricing_mode': mode,
        'budget': int.tryParse(budget.text) ?? 0,
        'scheduled_at': scheduledAt?.toUtc().toIso8601String(),
        'duration_minutes': duration,
        'photos': photos,
      });
      if (!mounted) return;
      toast(context, '$notified worker(s) compatible(s) notifié(s)');
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => JobDetailScreen(jobId: job.id)));
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<Session>().api;
    final scheme = Theme.of(context).colorScheme;
    final price = int.tryParse(budget.text) ?? 0;
    return Scaffold(
      body: MapSheetLayout(
        // The sheet stops at mid-screen so the map centre, under the pin, stays visible.
        maxSheetFraction: 0.48,
        background: Stack(
          children: [
            MicroMap(
              controller: map,
              center: place,
              zoom: 15,
              onMoved: (c) => setState(() => (place = c, zone = nearestZone(c))),
            ),
            // The pin stays in the middle; the map moves under it.
            IgnorePointer(
              child: Align(
                alignment: Alignment.center,
                child: Transform.translate(offset: const Offset(0, -24), child: const JobPin(size: 52)),
              ),
            ),
          ],
        ),
        topLeft: FloatingCircleButton(icon: Icons.arrow_back, tooltip: 'Retour', onPressed: () => Navigator.pop(context)),
        topCenter: MapChip(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.place, size: 18, color: scheme.primary),
              const SizedBox(width: Gap.xs),
              Text(zone, style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
        ),
        topRight: FloatingCircleButton(icon: Icons.my_location, tooltip: 'Ma position', onPressed: locate),
        sheet: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 84,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: categories.length,
                separatorBuilder: (_, _) => const SizedBox(width: Gap.s),
                itemBuilder: (context, i) => ServiceTile(
                  icon: categories[i].icon,
                  label: categories[i].name,
                  selected: categories[i].id == categoryId,
                  onTap: () => setState(() => (categoryId = categories[i].id, skillId = null)),
                ),
              ),
            ),
            if (category != null) ...[
              const SizedBox(height: Gap.m),
              Wrap(
                spacing: Gap.s,
                runSpacing: Gap.s,
                children: [
                  for (final sk in category!.skills)
                    ChoiceChip(
                      label: Text(sk.name),
                      selected: skillId == sk.id,
                      onSelected: (on) => setState(() {
                        skillId = on ? sk.id : null;
                        if (on && title.text.isEmpty) title.text = sk.name;
                      }),
                    ),
                ],
              ),
            ],
            const SizedBox(height: Gap.m),
            TextField(
              controller: title,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Titre',
                hintText: 'Ex. Installer Windows sur mon PC',
                prefixIcon: Icon(Icons.edit_outlined),
              ),
            ),
            const SizedBox(height: Gap.s),
            TextField(
              controller: description,
              maxLines: null,
              decoration: const InputDecoration(labelText: 'Détails (optionnel)', prefixIcon: Icon(Icons.notes)),
            ),
            const SizedBox(height: Gap.s),
            TextField(
              controller: address,
              decoration: const InputDecoration(
                labelText: 'Adresse exacte',
                hintText: 'Rue, résidence, repère…',
                helperText: 'Partagée uniquement avec le worker choisi',
                prefixIcon: Icon(Icons.home_outlined),
              ),
            ),
            const SizedBox(height: Gap.m),
            Wrap(
              spacing: Gap.s,
              runSpacing: Gap.s,
              children: [
                ChoiceChip(
                  avatar: const Icon(Icons.bolt, size: 18),
                  label: const Text('Dès que possible'),
                  selected: scheduledAt == null,
                  onSelected: (_) => setState(() => scheduledAt = null),
                ),
                ChoiceChip(
                  avatar: const Icon(Icons.event, size: 18),
                  label: Text(scheduledAt == null ? 'Planifier' : when(scheduledAt)),
                  selected: scheduledAt != null,
                  onSelected: (_) => pickWhen(),
                ),
                for (final m in [30, 60, 120, 240])
                  ChoiceChip(
                    label: Text(m < 60 ? '$m min' : '${m ~/ 60} h'),
                    selected: duration == m,
                    onSelected: (_) => setState(() => duration = m),
                  ),
              ],
            ),
            const SizedBox(height: Gap.m),
            // Price, as a ride app's tariff cards.
            Row(
              children: [
                Expanded(
                  child: _PriceCard(
                    selected: mode == 'fixed',
                    icon: '💰',
                    label: 'Prix fixe',
                    value: price > 0 ? fcfa(price) : 'Votre prix',
                    onTap: () => setState(() => mode = 'fixed'),
                  ),
                ),
                const SizedBox(width: Gap.s),
                Expanded(
                  child: _PriceCard(
                    selected: mode == 'offers',
                    icon: '🤝',
                    label: 'Offres',
                    value: 'Proposez votre prix',
                    onTap: () => setState(() => mode = 'offers'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.s),
            TextField(
              controller: budget,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: mode == 'fixed' ? 'Prix en FCFA' : 'Budget indicatif (optionnel)',
                prefixIcon: const Icon(Icons.payments_outlined),
                suffixText: 'FCFA',
              ),
            ),
            const SizedBox(height: Gap.s),
            SizedBox(
              height: 56,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final p in photos)
                    Padding(
                      padding: const EdgeInsets.only(right: Gap.s),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(Radii.small),
                        child: Image.network(api.media(p), width: 56, height: 56, fit: BoxFit.cover),
                      ),
                    ),
                  if (photos.length < 6)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56)),
                      onPressed: pickPhoto,
                      icon: const Icon(Icons.add_a_photo_outlined),
                      label: const Text('Photo'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: Gap.l),
            FilledButton(
              onPressed: busy ? null : submit,
              child: Text(mode == 'fixed' && price > 0 ? 'Commander · ${fcfa(price)}' : 'Commander'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PriceCard extends StatelessWidget {
  const _PriceCard({required this.selected, required this.icon, required this.label, required this.value, required this.onTap});
  final bool selected;
  final String icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(Radii.tile),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.tile),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(Gap.m),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.tile),
            border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(icon, style: const TextStyle(fontSize: 22)),
              const SizedBox(height: Gap.xs),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
