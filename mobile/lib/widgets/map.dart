import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../util/format.dart';

/// Raster tiles. OpenStreetMap's own tiles need no key but are for light
/// use only; for launch, point this at Mapbox or MapTiler with
/// --dart-define=MAP_TILES=https://...{z}/{x}/{y}...?key=...
const tileUrl = String.fromEnvironment('MAP_TILES', defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');

/// Centre of the launch zone.
const cocody = LatLng(5.355, -3.98);

LatLng zoneCenter(String name) {
  final z = zoneNamed(name);
  return LatLng(z.lat, z.lng);
}

/// The launch-zone neighbourhood nearest to a point, for the address chip.
String nearestZone(LatLng p) {
  const d = Distance();
  var best = zones.first;
  for (final z in zones) {
    if (d(p, LatLng(z.lat, z.lng)) < d(p, LatLng(best.lat, best.lng))) best = z;
  }
  return best.name;
}

/// Full-bleed map used behind every sheet.
class MicroMap extends StatelessWidget {
  const MicroMap({
    super.key,
    required this.center,
    this.zoom = 14,
    this.controller,
    this.markers = const [],
    this.circles = const [],
    this.onMoved,
    this.interactive = true,
  });

  final LatLng center;
  final double zoom;
  final MapController? controller;
  final List<Marker> markers;
  final List<CircleMarker> circles;
  final bool interactive;

  /// Called with the new centre once the user stops moving the map.
  final void Function(LatLng center)? onMoved;

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: center,
        initialZoom: zoom,
        interactionOptions: InteractionOptions(
          flags: interactive ? InteractiveFlag.all & ~InteractiveFlag.rotate : InteractiveFlag.none,
        ),
        onMapEvent: onMoved == null
            ? null
            : (e) {
                if (e is MapEventMoveEnd || e is MapEventFlingAnimationEnd) onMoved!(e.camera.center);
              },
      ),
      children: [
        TileLayer(
          urlTemplate: tileUrl,
          userAgentPackageName: 'ci.microjob.microjob',
          retinaMode: RetinaMode.isHighDensity(context),
        ),
        if (circles.isNotEmpty) CircleLayer(circles: circles),
        MarkerLayer(markers: markers),
        SimpleAttributionLayer(alignment: Alignment.topRight, builder: (_) => const Text('© OpenStreetMap')),
      ],
    );
  }
}

/// "You are here" dot.
Marker meMarker(LatLng p) => Marker(
  point: p,
  width: 24,
  height: 24,
  child: Builder(
    builder: (context) => Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 4),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
      ),
    ),
  ),
);

/// The job's place: a pin whose tip sits on the point.
Marker jobMarker(LatLng p, {bool pulse = false}) => Marker(
  point: p,
  width: pulse ? 160 : 48,
  height: pulse ? 160 : 48,
  alignment: pulse ? Alignment.center : Alignment.topCenter,
  child: pulse ? const PulsingPin() : const JobPin(),
);

/// The assigned worker on the move.
Marker workerMarker(LatLng p) => Marker(
  point: p,
  width: 44,
  height: 44,
  child: Builder(
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return Container(
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
        ),
        child: Icon(Icons.handyman, color: scheme.onInverseSurface, size: 20),
      );
    },
  ),
);

class JobPin extends StatelessWidget {
  const JobPin({super.key, this.size = 48});
  final double size;

  @override
  Widget build(BuildContext context) => Icon(
    Icons.location_on,
    size: size,
    color: Theme.of(context).colorScheme.primary,
    shadows: const [Shadow(color: Colors.black38, blurRadius: 6)],
  );
}

/// Expanding rings around the job while workers are being searched.
class PulsingPin extends StatefulWidget {
  const PulsingPin({super.key});

  @override
  State<PulsingPin> createState() => _PulsingPinState();
}

class _PulsingPinState extends State<PulsingPin> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) => Stack(
        alignment: Alignment.center,
        children: [
          for (final phase in [0.0, 0.5])
            Builder(
              builder: (context) {
                final t = (c.value + phase) % 1;
                return Container(
                  width: 160 * t,
                  height: 160 * t,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color.withValues(alpha: 0.3 * (1 - t)),
                  ),
                );
              },
            ),
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 4),
            ),
          ),
        ],
      ),
    );
  }
}
