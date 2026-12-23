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
import 'profile_screen.dart';

/// Worker home, like a driver app: the map around you, a big online
/// switch, and new requests that slide up with a countdown.
class WorkerHome extends StatefulWidget {
  const WorkerHome({super.key});

  @override
  State<WorkerHome> createState() => _WorkerHomeState();
}

class _WorkerHomeState extends State<WorkerHome> {
  final map = MapController();
  List<Job> nearby = [];
  List<Job> missions = [];
  Job? request; // the request card on screen
  final seen = <String>{};
  bool busy = false;
  StreamSubscription? sub;

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    load(firstLoad: true);
    sub = s.events.listen((e) {
      if (e.type == 'notification' && e.data['kind'] == 'job_nearby' && e.data['job_id'] != null) {
        showRequest(e.data['job_id'] as String);
      }
      if (e.type == 'job') load();
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  Future<void> load({bool firstLoad = false}) async {
    final s = context.read<Session>();
    try {
      final m = await s.api.missions('active');
      final online = s.user!.worker?.available == true;
      final n = online && s.user!.latitude != null ? await s.api.availableJobs() : <Job>[];
      if (!mounted) return;
      setState(() => (missions = m, nearby = n));
      if (firstLoad) seen.addAll(n.map((j) => j.id));
      if (request != null && !n.any((j) => j.id == request!.id)) setState(() => request = null);
    } catch (e) {
      // Later reloads run on every realtime event; report only the first failure.
      if (firstLoad && mounted) toast(context, e);
    }
  }

  Future<void> showRequest(String jobId) async {
    if (seen.contains(jobId) || missions.isNotEmpty) return;
    seen.add(jobId);
    try {
      final j = await context.read<Session>().api.job(jobId);
      if (mounted && j.isOpen) setState(() => request = j);
    } catch (_) {}
  }

  Future<void> setOnline(bool online, {bool gps = false}) async {
    final s = context.read<Session>();
    setState(() => busy = true);
    try {
      double? lat, lng;
      String? zone;
      if (gps) {
        final p = await currentPosition();
        (lat, lng) = (p.latitude, p.longitude);
      } else if (s.user!.latitude == null) {
        final z = zoneNamed(s.user!.zone);
        (lat, lng, zone) = (z.lat, z.lng, z.name);
      }
      s.setUser(await s.api.setAvailability(online, lat: lat, lng: lng, zone: zone));
      if (lat != null) map.move(LatLng(lat, lng!), 14);
      await load();
    } catch (e) {
      if (mounted) toast(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> open(Job j) async {
    setState(() => request = null);
    await Navigator.push(context, MaterialPageRoute(builder: (_) => JobDetailScreen(jobId: j.id)));
    load();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final u = s.user!;
    final w = u.worker!;
    final scheme = Theme.of(context).colorScheme;
    final here = u.latitude != null ? LatLng(u.latitude!, u.longitude!) : zoneCenter(u.zone);
    final online = w.available;

    return MapSheetLayout(
      background: MicroMap(
        controller: map,
        center: here,
        zoom: 13,
        markers: [meMarker(here)],
        circles: [
          if (online)
            CircleMarker(
              point: here,
              radius: w.radiusKm * 1000,
              useRadiusInMeter: true,
              color: scheme.primary.withValues(alpha: 0.08),
              borderColor: scheme.primary.withValues(alpha: 0.4),
              borderStrokeWidth: 1.5,
            ),
        ],
      ),
      topLeft: FloatingCircleButton(icon: Icons.menu, tooltip: 'Menu', onPressed: () => Scaffold.of(context).openDrawer()),
      topCenter: MapChip(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 10, color: online ? onlineColor : scheme.outline),
            const SizedBox(width: Gap.s),
            Text(online ? 'En ligne' : 'Hors ligne', style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
      topRight: FloatingCircleButton(
        icon: Icons.notifications_outlined,
        tooltip: 'Notifications',
        badge: s.unread,
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
      ),
      aboveSheet: request == null
          ? Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.all(Gap.m),
                child: FloatingCircleButton(
                  icon: Icons.my_location,
                  tooltip: 'Ma position',
                  onPressed: () => setOnline(online, gps: true),
                ),
              ),
            )
          : Padding(
              padding: const EdgeInsets.all(Gap.m),
              child: _RequestCard(
                key: ValueKey(request!.id),
                job: request!,
                onOpen: () => open(request!),
                onDismiss: () => setState(() => request = null),
              ),
            ),
      sheet: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final m in missions) ...[
            Material(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(Radii.tile),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.tile)),
                leading: const Icon(Icons.handyman),
                title: Text(
                  m.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('${statusLabel[m.status] ?? m.status} · ${m.client.firstName} · ${fcfa(m.price)}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(m),
              ),
            ),
            const SizedBox(height: Gap.m),
          ],
          if (w.skills.isEmpty) ...[
            Text('Ajoutez vos compétences pour recevoir des jobs.', style: TextStyle(color: scheme.error)),
            TextButton(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WorkerSetupScreen())),
              child: const Text('Mes compétences'),
            ),
          ],
          if (online) ...[
            Text(
              nearby.isEmpty ? 'Aucun job autour de vous pour l\'instant' : '${nearby.length} job(s) autour de vous',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            Text('${u.zone} · rayon ${km(w.radiusKm)}', style: TextStyle(color: scheme.onSurfaceVariant)),
            for (final j in nearby.take(5))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Text(j.categoryIcon, style: const TextStyle(fontSize: 24)),
                title: Text(j.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text([if (j.distanceKm != null) km(j.distanceKm), when(j.scheduledAt)].join(' · ')),
                trailing: Text(
                  j.pricingMode == 'offers' ? 'Proposez votre prix' : fcfa(j.budget),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                onTap: () => open(j),
              ),
            const SizedBox(height: Gap.m),
            OutlinedButton(onPressed: busy ? null : () => setOnline(false), child: const Text('Passer hors ligne')),
          ] else ...[
            Text('Vous êtes hors ligne', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            Text('Passez en ligne pour recevoir les jobs proches.', style: TextStyle(color: scheme.onSurfaceVariant)),
            const SizedBox(height: Gap.l),
            FilledButton(onPressed: busy ? null : () => setOnline(true), child: const Text('Passer en ligne')),
          ],
        ],
      ),
    );
  }
}

/// New request sliding up, with a 30-second countdown.
class _RequestCard extends StatefulWidget {
  const _RequestCard({super.key, required this.job, required this.onOpen, required this.onDismiss});
  final Job job;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  State<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<_RequestCard> with SingleTickerProviderStateMixin {
  static const seconds = 30;
  late final AnimationController timer =
      AnimationController(
          vsync: this,
          duration: const Duration(seconds: seconds),
        )
        ..forward().whenComplete(() {
          if (mounted) widget.onDismiss();
        });
  bool busy = false;

  @override
  void dispose() {
    timer.dispose();
    super.dispose();
  }

  Future<void> accept() async {
    final api = context.read<Session>().api;
    setState(() => busy = true);
    try {
      await api.accept(widget.job.id);
      widget.onOpen();
    } catch (e) {
      if (mounted) toast(context, e);
      widget.onDismiss();
    }
  }

  Future<void> decline() async {
    widget.onDismiss();
    await context.read<Session>().api.decline(widget.job.id).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final j = widget.job;
    final scheme = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 250),
      builder: (context, t, child) => Transform.translate(offset: Offset(0, 80 * t), child: child),
      child: Material(
        elevation: 10,
        shadowColor: Colors.black45,
        borderRadius: BorderRadius.circular(Radii.sheet),
        color: scheme.surface,
        child: Padding(
          padding: const EdgeInsets.all(Gap.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    '🔥 Nouveau job',
                    style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: 32,
                    height: 32,
                    child: AnimatedBuilder(
                      animation: timer,
                      builder: (context, _) => Stack(
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(value: 1 - timer.value, strokeWidth: 3),
                          Text('${(seconds * (1 - timer.value)).ceil()}', style: const TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gap.s),
              Text(
                '${j.categoryIcon} ${j.title}',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: Gap.xs),
              Text(
                ['📍 ${j.zone}', if (j.distanceKm != null) '📏 ${km(j.distanceKm)}', '⏱ ${when(j.scheduledAt)}'].join('   '),
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: Gap.s),
              Text(
                j.pricingMode == 'offers' ? 'Proposez votre prix' : fcfa(j.budget),
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: Gap.m),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(onPressed: busy ? null : decline, child: const Text('Refuser')),
                  ),
                  const SizedBox(width: Gap.s),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: busy ? null : (j.pricingMode == 'fixed' ? accept : widget.onOpen),
                      child: Text(j.pricingMode == 'fixed' ? 'Accepter' : 'Voir & proposer'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
