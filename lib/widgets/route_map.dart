import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme.dart';
import '../walk_route.dart';

/// Free and needs no key, but OpenStreetMap may turn an app away that uses it
/// heavily: https://operations.osmfoundation.org/policies/tiles/. To change
/// to a paid map, change this and the credit below.
const _tiles = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
final _credit = Uri.parse('https://www.openstreetmap.org/copyright');

const _routeColor = Color(0xFF1C64D1);

/// The whole route drawn on a street map. Without a connection the line still
/// shows, on a plain background.
class RouteMap extends StatefulWidget {
  const RouteMap(this.route, {super.key, this.still = false, this.tiles});

  final WalkRoute route;

  /// Can't be moved by hand, and keeps the whole route in view as it grows.
  final bool still;

  /// For tests, which have no internet.
  final TileProvider? tiles;

  @override
  State<RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<RouteMap> {
  final _map = MapController();
  bool _ready = false;
  int _shown = 0;

  static int _count(WalkRoute r) => r.lines.fold(0, (n, l) => n + l.length);

  CameraFit _fit(List<List<LatLng>> lines) => CameraFit.coordinates(
    coordinates: [for (final l in lines) ...l],
    padding: const EdgeInsets.all(32),
    maxZoom: 17,
  );

  @override
  void initState() {
    super.initState();
    _shown = _count(widget.route);
  }

  @override
  void didUpdateWidget(RouteMap old) {
    super.didUpdateWidget(old);
    final count = _count(widget.route);
    if (count == _shown) return;
    _shown = count;
    if (!widget.still) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _ready) _map.fitCamera(_fit(widget.route.lines));
    });
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.route.lines;
    return Semantics(
      label: 'Map of the route, ${describeRoute(widget.route)}',
      child: FlutterMap(
        mapController: _map,
        options: MapOptions(
          initialCameraFit: _fit(lines),
          maxZoom: 19,
          backgroundColor: const Color(0xFFE2E4E8),
          onMapReady: () => _ready = true,
          interactionOptions: InteractionOptions(
            flags: widget.still
                ? InteractiveFlag.none
                : InteractiveFlag.all & ~InteractiveFlag.rotate,
          ),
        ),
        children: [
          TileLayer(
            urlTemplate: _tiles,
            maxNativeZoom: 19,
            userAgentPackageName: 'ke.co.gymcoach.app',
            tileProvider:
                widget.tiles ?? NetworkTileProvider(silenceExceptions: true),
          ),
          PolylineLayer(
            polylines: [
              for (final l in lines)
                Polyline(
                  points: l,
                  strokeWidth: 5,
                  color: _routeColor,
                  borderStrokeWidth: 2,
                  borderColor: Colors.white,
                ),
            ],
          ),
          MarkerLayer(
            markers: [
              _dot(lines.first.first, const Color(0xFF1F9D55)),
              _dot(lines.last.last, const Color(0xFFD62F2F)),
            ],
          ),
          Align(
            alignment: Alignment.bottomRight,
            child: GestureDetector(
              onTap: () =>
                  launchUrl(_credit, mode: LaunchMode.externalApplication),
              child: Container(
                color: Colors.white70,
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                child: const Text(
                  '© OpenStreetMap contributors',
                  style: TextStyle(fontSize: 11, color: ink),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Green where the walk started, red where it ended.
  static Marker _dot(LatLng at, Color color) => Marker(
    point: at,
    width: 18,
    height: 18,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
      ),
    ),
  );
}
