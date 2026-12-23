import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../api/models.dart';
import '../state/session.dart';
import '../theme.dart';
import '../util/format.dart';
import '../widgets/map.dart';
import '../widgets/sheet.dart';
import 'job_detail_screen.dart';
import 'notifications_screen.dart';
import 'post_job_screen.dart';

/// Client home: the map of the area, workers available around the centre,
/// and the "what do you need?" sheet.
class ClientHome extends StatefulWidget {
  const ClientHome({super.key});

  @override
  State<ClientHome> createState() => _ClientHomeState();
}

class _ClientHomeState extends State<ClientHome> {
  final map = MapController();
  List<Category> categories = [];
  List<Job> active = [];
  int? nearby;
  late LatLng center;
  StreamSubscription? sub;

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    final u = s.user!;
    center = u.latitude != null ? LatLng(u.latitude!, u.longitude!) : zoneCenter(u.zone);
    s.api
        .categories()
        .then((c) => mounted ? setState(() => categories = c) : null)
        .catchError((Object e) => mounted ? toast(context, e) : null);
    loadActive();
    countAround(center);
    sub = s.events.where((e) => e.type == 'job').listen((_) => loadActive());
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  Future<void> loadActive() async {
    try {
      final jobs = await context.read<Session>().api.myJobs('active');
      if (mounted) setState(() => active = jobs);
    } catch (_) {}
  }

  Future<void> countAround(LatLng p) async {
    try {
      final n = await context.read<Session>().api.nearbyCount(p.latitude, p.longitude, radiusKm: 3);
      if (mounted) setState(() => nearby = n);
    } catch (_) {}
  }

  Future<void> locate() async {
    try {
      final p = await currentPosition();
      final here = LatLng(p.latitude, p.longitude);
      setState(() => center = here);
      map.move(here, 15);
      countAround(here);
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  void post({int? categoryId}) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => PostJobScreen(categoryId: categoryId)));
    loadActive();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final scheme = Theme.of(context).colorScheme;
    return MapSheetLayout(
      background: MicroMap(controller: map, center: center, markers: [meMarker(center)], onMoved: countAround),
      topLeft: FloatingCircleButton(icon: Icons.menu, tooltip: 'Menu', onPressed: () => Scaffold.of(context).openDrawer()),
      topCenter: nearby == null
          ? null
          : MapChip(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 10, color: nearby! > 0 ? onlineColor : scheme.outline),
                  const SizedBox(width: Gap.s),
                  Text('$nearby workers disponibles ici', style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
            ),
      topRight: FloatingCircleButton(
        icon: Icons.notifications_outlined,
        tooltip: 'Notifications',
        badge: s.unread,
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
      ),
      aboveSheet: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.all(Gap.m),
          child: FloatingCircleButton(icon: Icons.my_location, tooltip: 'Ma position', onPressed: locate),
        ),
      ),
      sheet: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The big "where to?" field of a ride app.
          Material(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(Radii.tile),
            child: InkWell(
              borderRadius: BorderRadius.circular(Radii.tile),
              onTap: post,
              child: Padding(
                padding: const EdgeInsets.all(Gap.l),
                child: Row(
                  children: [
                    Icon(Icons.search, color: scheme.primary),
                    const SizedBox(width: Gap.m),
                    Text(
                      "De quoi avez-vous besoin ?",
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: Gap.l),
          SizedBox(
            height: 84,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: categories.length,
              separatorBuilder: (_, _) => const SizedBox(width: Gap.s),
              itemBuilder: (context, i) => ServiceTile(
                icon: categories[i].icon,
                label: categories[i].name,
                onTap: () => post(categoryId: categories[i].id),
              ),
            ),
          ),
          for (final j in active) ...[const SizedBox(height: Gap.m), _ActiveJobCard(job: j, onReturn: loadActive)],
        ],
      ),
    );
  }
}

/// A job in progress, pinned at the bottom of the home sheet.
class _ActiveJobCard extends StatelessWidget {
  const _ActiveJobCard({required this.job, required this.onReturn});
  final Job job;
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final who = job.worker == null
        ? statusLabel[job.status] ?? job.status
        : '${job.worker!.firstName} · ${statusLabel[job.status] ?? job.status}';
    return Material(
      color: scheme.primaryContainer,
      borderRadius: BorderRadius.circular(Radii.tile),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.tile)),
        leading: Text(job.categoryIcon, style: const TextStyle(fontSize: 26)),
        title: Text(
          job.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(who),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => JobDetailScreen(jobId: job.id)));
          onReturn();
        },
      ),
    );
  }
}
