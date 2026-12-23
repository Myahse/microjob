import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/models.dart';
import '../state/session.dart';
import '../theme.dart';
import '../util/format.dart';
import '../widgets/common.dart';
import '../widgets/map.dart';
import '../widgets/sheet.dart';
import 'chat_screen.dart';
import 'public_profile_screen.dart';

const _active = ['ASSIGNED', 'WORKER_ON_THE_WAY', 'ARRIVED', 'STARTED', 'AWAITING_CONFIRMATION'];
const _finished = ['COMPLETED', 'PAID', 'RATED'];
const _cancellable = ['ASSIGNED', 'WORKER_ON_THE_WAY', 'ARRIVED'];

/// Minutes for a worker to cover [km] in city traffic (~20 km/h).
int etaMinutes(double km) => (km / 20 * 60).ceil().clamp(1, 120);

/// One job, ride-style: the map with the place and the worker, and a sheet
/// that changes with the job's state and the viewer's role.
class JobDetailScreen extends StatefulWidget {
  const JobDetailScreen({super.key, required this.jobId});
  final String jobId;

  @override
  State<JobDetailScreen> createState() => _JobDetailScreenState();
}

class _JobDetailScreenState extends State<JobDetailScreen> {
  final map = MapController();
  Job? job;
  String? error;
  List<Application> applications = [];
  StreamSubscription? sub;
  StreamSubscription<Position>? sharing;
  DateTime lastShare = DateTime(2000);

  @override
  void initState() {
    super.initState();
    load();
    sub = context.read<Session>().events.listen((e) {
      if ((e.type == 'job' && e.data['job_id'] == widget.jobId)) load();
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    sharing?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    final api = context.read<Session>().api;
    try {
      final j = await api.job(widget.jobId);
      var apps = <Application>[];
      if (j.myRole == 'client' && j.isOpen && j.pricingMode == 'offers') apps = await api.applications(j.id);
      if (!mounted) return;
      setState(() => (job = j, applications = apps, error = null));
      fitWorker(j);
      // The worker shares their position while heading to the client.
      final travelling = j.myRole == 'worker' && (j.status == 'ASSIGNED' || j.status == 'WORKER_ON_THE_WAY');
      if (travelling && sharing == null) startSharing();
      if (!travelling) {
        await sharing?.cancel();
        sharing = null;
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  /// Keeps both the job's place and the approaching worker in view.
  void fitWorker(Job j) {
    final a = j.assignment;
    if (j.latitude == null || a?.workerLatitude == null || !_cancellable.contains(j.status)) return;
    final points = [LatLng(j.latitude!, j.longitude!), LatLng(a!.workerLatitude!, a.workerLongitude!)];
    final h = MediaQuery.of(context).size.height;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        map.fitCamera(
          CameraFit.coordinates(
            coordinates: points,
            maxZoom: 16,
            // Leave room for the floating buttons on top and the sheet below.
            padding: EdgeInsets.fromLTRB(Gap.xl * 2, Gap.xl * 4, Gap.xl * 2, h * 0.55),
          ),
        );
      } catch (_) {
        // The map is not laid out yet; the next update fits it.
      }
    });
  }

  void startSharing() {
    final api = context.read<Session>().api;
    void send(Position p) {
      lastShare = DateTime.now();
      api.shareLocation(widget.jobId, p.latitude, p.longitude).catchError((_) {});
    }

    currentPosition()
        .then((p) {
          send(p); // at once, so the client sees the worker without waiting for movement
          sharing = Geolocator.getPositionStream(locationSettings: const LocationSettings(distanceFilter: 50)).listen((p) {
            if (DateTime.now().difference(lastShare).inSeconds >= 15) send(p);
          });
          if (mounted) setState(() {});
        })
        .catchError((_) {});
  }

  Future<void> run(Future<Object?> Function() action, {String? success}) async {
    try {
      final res = await action();
      if (res is Job && mounted) setState(() => job = res);
      await load();
      if (success != null && mounted) toast(context, success);
    } catch (e) {
      if (mounted) toast(context, e);
    }
  }

  Future<String?> ask(String title, {String hint = '', TextInputType? type}) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          keyboardType: type,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> cancel() async {
    final reason = await ask("Pourquoi annulez-vous ?", hint: 'Raison');
    if (reason != null && reason.isNotEmpty) await run(() => context.read<Session>().api.cancel(widget.jobId, reason));
  }

  Future<void> report() async {
    var type = 'not_done';
    final text = TextEditingController();
    final r = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.l + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetTitle('Signaler un problème'),
              Wrap(
                spacing: Gap.s,
                runSpacing: Gap.s,
                children: [
                  for (final e in reportTypes.entries)
                    ChoiceChip(label: Text(e.value), selected: type == e.key, onSelected: (_) => set(() => type = e.key)),
                ],
              ),
              const SizedBox(height: Gap.m),
              TextField(
                controller: text,
                maxLines: 3,
                decoration: const InputDecoration(hintText: 'Décrivez le problème'),
              ),
              const SizedBox(height: Gap.l),
              FilledButton(onPressed: () => Navigator.pop(ctx, (type, text.text)), child: const Text('Envoyer')),
            ],
          ),
        ),
      ),
    );
    if (r != null) await run(() => context.read<Session>().api.report(widget.jobId, r.$1, r.$2), success: 'Signalement envoyé');
  }

  void openChat(Job j) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => ChatScreen(jobId: j.id, title: j.title, closed: j.status == 'CANCELLED'),
    ),
  );

  void call(Job j) {
    if (j.contactPhone == null) return toast(context, 'Numéro indisponible');
    launchUrl(Uri.parse('tel:${j.contactPhone}'));
  }

  @override
  Widget build(BuildContext context) {
    final j = job;
    if (j == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: error != null ? Text(error!) : const CircularProgressIndicator()),
      );
    }
    final me = context.read<Session>().user!;
    final place = j.latitude != null ? LatLng(j.latitude!, j.longitude!) : zoneCenter(j.zone);
    final a = j.assignment;
    final workerAt = a?.workerLatitude != null && _cancellable.contains(j.status)
        ? LatLng(a!.workerLatitude!, a.workerLongitude!)
        : null;
    final mine = me.latitude != null ? LatLng(me.latitude!, me.longitude!) : null;
    final markers = [
      if (j.myRole == 'candidate' && mine != null) meMarker(mine),
      jobMarker(place, pulse: j.myRole == 'client' && j.isOpen),
      ?(workerAt == null ? null : workerMarker(workerAt)),
    ];
    final canCancel =
        (j.myRole == 'client' && (j.isOpen || _cancellable.contains(j.status))) ||
        (j.myRole == 'worker' && _cancellable.contains(j.status));
    final canReport =
        (j.myRole == 'client' || j.myRole == 'worker') &&
        (_active.contains(j.status) || _finished.contains(j.status)) &&
        !j.openReport;
    // The ⋯ menu holds only what the sheet does not already show: the client's
    // sheet has "Annuler la demande" while searching, and one round action
    // (Annuler while cancellable, Signaler after) once a worker is assigned.
    final clientActive = j.myRole == 'client' && _active.contains(j.status);
    final menuCancel = canCancel && j.myRole == 'worker';
    final menuReport = canReport && !(clientActive && !_cancellable.contains(j.status));

    return Scaffold(
      body: MapSheetLayout(
        maxSheetFraction: 0.64,
        background: MicroMap(controller: map, center: workerAt ?? place, zoom: 15, markers: markers),
        topLeft: FloatingCircleButton(icon: Icons.arrow_back, tooltip: 'Retour', onPressed: () => Navigator.pop(context)),
        topCenter: MapChip(
          child: Text(statusLabel[j.status] ?? j.status, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        topRight: menuCancel || menuReport
            ? PopupMenuButton<String>(
                onSelected: (v) => v == 'cancel' ? cancel() : report(),
                itemBuilder: (_) => [
                  if (menuCancel) const PopupMenuItem(value: 'cancel', child: Text('Annuler le job')),
                  if (menuReport) const PopupMenuItem(value: 'report', child: Text('Signaler un problème')),
                ],
                child: const IgnorePointer(
                  child: FloatingCircleButton(icon: Icons.more_horiz, onPressed: _noop),
                ),
              )
            : null,
        sheet: switch (j.myRole) {
          'client' => _clientSheet(j),
          'worker' => _workerSheet(j),
          'candidate' => _candidateSheet(j),
          _ => _summary(j),
        },
      ),
    );
  }

  // ---- client ----

  Widget _clientSheet(Job j) {
    final api = context.read<Session>().api;
    if (j.status == 'CANCELLED') return _ended(j, 'Job annulé', Icons.cancel_outlined);
    if (j.status == 'DISPUTED') {
      return _ended(
        j,
        'Litige en cours',
        Icons.gavel,
        subtitle: "L'équipe MicroJob examine la situation. Le paiement reste bloqué.",
      );
    }
    if (j.isOpen && j.pricingMode == 'offers') {
      final pending = applications.where((x) => x.status == 'pending').toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(
            pending.isEmpty ? 'En attente d\'offres…' : 'Offres reçues (${pending.length})',
            subtitle: 'Les workers proches proposent leur prix. Choisissez.',
          ),
          if (pending.isEmpty) const LinearProgressIndicator(),
          for (final o in pending) ...[
            _OfferCard(
              offer: o,
              onAccept: () => run(() => api.choose(j.id, o.id), success: '${o.worker!.firstName} arrive'),
            ),
            const SizedBox(height: Gap.s),
          ],
          const SizedBox(height: Gap.s),
          _jobSummary(j),
          const SizedBox(height: Gap.m),
          OutlinedButton(onPressed: cancel, child: const Text('Annuler la demande')),
        ],
      );
    }
    if (j.isOpen) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetTitle('Recherche d\'un worker…', subtitle: 'Les workers proches reçoivent votre demande.'),
          const LinearProgressIndicator(),
          const SizedBox(height: Gap.l),
          _jobSummary(j),
          const SizedBox(height: Gap.m),
          OutlinedButton(onPressed: cancel, child: const Text('Annuler la demande')),
        ],
      );
    }
    final w = j.worker!;
    if (_finished.contains(j.status)) {
      if (!j.reviewedByMe) {
        return _RatingPanel(
          title: 'Comment s\'est passé le job avec ${w.firstName} ?',
          person: w,
          tags: const {'Ponctuel': 'punctuality', 'Bonne communication': 'communication', 'Travail soigné': 'quality'},
          onSubmit: (body) => run(() => api.review(j.id, body), success: 'Merci pour votre évaluation'),
        );
      }
      return _ended(j, 'Job terminé', Icons.check_circle, subtitle: 'Merci ! Paiement de ${fcfa(j.price)} effectué.');
    }
    final dist = j.assignment?.workerDistanceKm;
    final headline = switch (j.status) {
      'ASSIGNED' => '${w.firstName} a accepté votre job',
      'WORKER_ON_THE_WAY' => dist != null ? '${w.firstName} arrive · ~${etaMinutes(dist)} min' : '${w.firstName} est en route',
      'ARRIVED' => '${w.firstName} est arrivé',
      'STARTED' => 'Job en cours',
      'AWAITING_CONFIRMATION' => 'Le job est terminé ?',
      _ => statusLabel[j.status] ?? j.status,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(headline, subtitle: dist != null && j.status == 'WORKER_ON_THE_WAY' ? 'À ${km(dist)} de chez vous' : j.title),
        if (j.status == 'AWAITING_CONFIRMATION') ...[
          Text('${w.firstName} indique avoir terminé. Confirmez pour lui verser ${fcfa(j.payment?.workerAmount ?? j.price)}.'),
          const SizedBox(height: Gap.m),
          FilledButton(
            onPressed: () => run(() => api.confirm(j.id), success: 'Paiement libéré'),
            child: const Text('Confirmer la fin du job'),
          ),
          const SizedBox(height: Gap.l),
        ],
        _personRow(w, subtitle: '${w.completedJobs} jobs réalisés'),
        const SizedBox(height: Gap.l),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            RoundAction(icon: Icons.call, label: 'Appeler', onPressed: () => call(j)),
            RoundAction(icon: Icons.chat_bubble_outline, label: 'Message', onPressed: () => openChat(j)),
            if (_cancellable.contains(j.status))
              RoundAction(icon: Icons.close, label: 'Annuler', danger: true, onPressed: cancel)
            else
              RoundAction(icon: Icons.flag_outlined, label: 'Signaler', danger: true, onPressed: j.openReport ? null : report),
          ],
        ),
        const SizedBox(height: Gap.l),
        _jobSummary(j),
      ],
    );
  }

  // ---- worker (assigned) ----

  Widget _workerSheet(Job j) {
    final api = context.read<Session>().api;
    if (j.status == 'CANCELLED') return _ended(j, 'Job annulé', Icons.cancel_outlined);
    if (j.status == 'DISPUTED') {
      return _ended(
        j,
        'Litige en cours',
        Icons.gavel,
        subtitle: "L'équipe MicroJob examine la situation. Le paiement reste bloqué.",
      );
    }
    if (_finished.contains(j.status)) {
      if (!j.reviewedByMe) {
        return _RatingPanel(
          title: 'Comment s\'est passé le job avec ${j.client.firstName} ?',
          person: j.client,
          tags: const {'Respectueux': 'respect', 'Bonne communication': 'communication', 'Paiement sans souci': 'payment'},
          onSubmit: (body) => run(() => api.review(j.id, body), success: 'Merci pour votre évaluation'),
        );
      }
      return _ended(
        j,
        'Job terminé',
        Icons.check_circle,
        subtitle: '+${fcfa(j.payment?.workerAmount ?? j.price)} sur votre solde',
      );
    }
    final (String label, String? next) = switch (j.status) {
      'ASSIGNED' => ('Je pars', 'WORKER_ON_THE_WAY'),
      'WORKER_ON_THE_WAY' => ('Je suis arrivé', 'ARRIVED'),
      'ARRIVED' => ('Commencer le job', 'STARTED'),
      'STARTED' => ('Job terminé', 'AWAITING_CONFIRMATION'),
      _ => ('En attente de confirmation du client', null),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(j.title, subtitle: [j.address?.isNotEmpty == true ? j.address! : j.zone, fcfa(j.price)].join(' · ')),
        _personRow(j.client, subtitle: 'Client'),
        const SizedBox(height: Gap.l),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            RoundAction(icon: Icons.call, label: 'Appeler', onPressed: () => call(j)),
            RoundAction(icon: Icons.chat_bubble_outline, label: 'Message', onPressed: () => openChat(j)),
            RoundAction(
              icon: Icons.directions,
              label: 'Itinéraire',
              onPressed: j.latitude == null
                  ? null
                  : () => launchUrl(Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${j.latitude},${j.longitude}')),
            ),
          ],
        ),
        const SizedBox(height: Gap.l),
        FilledButton(onPressed: next == null ? null : () => run(() => api.advance(j.id, next)), child: Text(label)),
        if (j.status == 'ASSIGNED')
          TextButton(
            onPressed: () => run(() => api.advance(j.id, 'STARTED')),
            child: const Text('Commencer directement (job à distance)'),
          ),
        if (sharing != null)
          Padding(
            padding: const EdgeInsets.only(top: Gap.s),
            child: Text(
              '📍 Votre position est partagée avec le client',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  // ---- worker (not assigned yet) ----

  Widget _candidateSheet(Job j) {
    final api = context.read<Session>().api;
    if (!j.isOpen) return _ended(j, 'Job attribué', Icons.info_outline, subtitle: 'Un autre worker a pris ce job.');
    final mine = j.myApplication?.status == 'pending' ? j.myApplication : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(j.title, subtitle: '${j.categoryIcon} ${j.categoryName}${j.skillName != null ? ' · ${j.skillName}' : ''}'),
        _jobSummary(j),
        if (j.description.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Gap.m),
            child: Text(j.description),
          ),
        const SizedBox(height: Gap.l),
        if (j.pricingMode == 'fixed')
          FilledButton(
            onPressed: () => run(() => api.accept(j.id), success: 'Job accepté'),
            child: Text('Accepter · ${fcfa(j.budget)}'),
          )
        else
          FilledButton(
            onPressed: () async {
              final v = await ask('Votre prix (FCFA)', type: TextInputType.number);
              final price = int.tryParse(v ?? '');
              if (price != null) await run(() => api.apply(j.id, price, ''), success: 'Offre envoyée');
            },
            child: Text(mine == null ? 'Proposer mon prix' : 'Modifier mon offre (${fcfa(mine.price)})'),
          ),
        const SizedBox(height: Gap.s),
        OutlinedButton(
          onPressed: () => run(() async {
            await api.decline(j.id);
            if (mounted) Navigator.pop(context);
            return null;
          }),
          child: const Text('Refuser'),
        ),
      ],
    );
  }

  // ---- pieces ----

  Widget _summary(Job j) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SheetTitle(j.title), _jobSummary(j)]);

  Widget _ended(Job j, String title, IconData icon, {String? subtitle}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary),
      const SizedBox(height: Gap.s),
      Center(child: SheetTitle(title, subtitle: subtitle)),
      _jobSummary(j),
    ],
  );

  Widget _personRow(PersonRef p, {String? subtitle}) => InkWell(
    borderRadius: BorderRadius.circular(Radii.tile),
    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PublicProfileScreen(userId: p.id))),
    child: Row(
      children: [
        UserAvatar(url: p.avatarUrl, name: p.firstName, radius: 26),
        const SizedBox(width: Gap.m),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p.fullName, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              Row(
                children: [
                  Stars(p.rating, p.ratingCount),
                  if (subtitle != null) Text('  ·  $subtitle', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );

  /// Place, time, price and payment state in one compact block.
  Widget _jobSummary(Job j) {
    final scheme = Theme.of(context).colorScheme;
    const payLabels = {
      'held': '🔒 Retenu',
      'released': '✅ Versé',
      'refunded': '↩️ Remboursé',
      'partially_refunded': '↩️ Partiel',
    };
    Widget row(IconData icon, String text, {String? trailing}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: Gap.xs),
      child: Row(
        children: [
          Icon(icon, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: Gap.m),
          Expanded(child: Text(text)),
          if (trailing != null) Text(trailing, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
    final price = j.pricingMode == 'offers' && j.agreedPrice == null ? 'Proposez votre prix' : fcfa(j.price);
    return Container(
      padding: const EdgeInsets.all(Gap.m),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(Radii.tile)),
      child: Column(
        children: [
          row(
            Icons.place_outlined,
            j.address?.isNotEmpty == true ? '${j.address} · ${j.zone}' : j.zone,
            trailing: j.distanceKm != null ? km(j.distanceKm) : null,
          ),
          row(Icons.schedule, '${when(j.scheduledAt)} · ${j.durationMinutes} min'),
          row(
            Icons.payments_outlined,
            j.payment == null ? 'Prix' : payLabels[j.payment!.status] ?? j.payment!.status,
            trailing: price,
          ),
        ],
      ),
    );
  }
}

void _noop() {}

class _OfferCard extends StatelessWidget {
  const _OfferCard({required this.offer, required this.onAccept});
  final Application offer;
  final VoidCallback onAccept;

  @override
  Widget build(BuildContext context) {
    final w = offer.worker!;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(Gap.m),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(Radii.tile),
      ),
      child: Row(
        children: [
          UserAvatar(url: w.avatarUrl, name: w.firstName, radius: 22),
          const SizedBox(width: Gap.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(w.fullName, style: const TextStyle(fontWeight: FontWeight.w700)),
                Row(
                  children: [
                    Stars(w.rating, w.ratingCount),
                    Text(
                      [' ', '${w.completedJobs} jobs', if (offer.distanceKm != null) km(offer.distanceKm)].join(' · '),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                if (offer.message.isNotEmpty) Text('« ${offer.message} »', maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(fcfa(offer.price), style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: Gap.xs),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: Gap.l),
                ),
                onPressed: onAccept,
                child: const Text('Accepter'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Big stars and quick tags, as at the end of a ride.
class _RatingPanel extends StatefulWidget {
  const _RatingPanel({required this.title, required this.person, required this.tags, required this.onSubmit});
  final String title;
  final PersonRef person;

  /// Tag label → review criterion it rates 5/5.
  final Map<String, String> tags;
  final Future<void> Function(Map<String, dynamic> body) onSubmit;

  @override
  State<_RatingPanel> createState() => _RatingPanelState();
}

class _RatingPanelState extends State<_RatingPanel> {
  int rating = 5;
  final picked = <String>{};
  final comment = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: UserAvatar(url: widget.person.avatarUrl, name: widget.person.firstName, radius: 32),
        ),
        const SizedBox(height: Gap.s),
        Text(
          widget.title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: Gap.s),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 1; i <= 5; i++)
              IconButton(
                onPressed: () => setState(() => rating = i),
                icon: Icon(i <= rating ? Icons.star_rounded : Icons.star_outline_rounded, color: Colors.amber, size: 44),
              ),
          ],
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: Gap.s,
          runSpacing: Gap.s,
          children: [
            for (final t in widget.tags.keys)
              FilterChip(
                label: Text(t),
                selected: picked.contains(t),
                onSelected: (on) => setState(() => on ? picked.add(t) : picked.remove(t)),
              ),
          ],
        ),
        const SizedBox(height: Gap.m),
        TextField(
          controller: comment,
          decoration: const InputDecoration(hintText: 'Un commentaire ? (optionnel)'),
        ),
        const SizedBox(height: Gap.l),
        FilledButton(
          onPressed: () =>
              widget.onSubmit({'rating': rating, 'comment': comment.text, for (final t in picked) widget.tags[t]!: 5}),
          child: const Text('Envoyer'),
        ),
      ],
    );
  }
}
