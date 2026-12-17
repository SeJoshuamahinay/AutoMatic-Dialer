import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:uuid/uuid.dart';
import 'package:lenderly_dialer/commons/services/offline_visit_queue.dart';
import 'package:lenderly_dialer/commons/widgets/visit_sync_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:lenderly_dialer/commons/services/api_client.dart';
import 'package:lenderly_dialer/commons/services/shared_prefs_storage_service.dart';
import 'package:lenderly_dialer/views/visitation_request_view.dart';

/// Pick a destination, see the road route and gas payout, start driving,
/// then confirm arrival (Symphony checks the GPS is within 100 m).
class DriveView extends StatefulWidget {
  const DriveView({super.key});

  @override
  State<DriveView> createState() => _DriveViewState();
}

class _DriveViewState extends State<DriveView>
    with SingleTickerProviderStateMixin {
  // Drives the pulse ring around the blue dot; local animation only, so it needs no connection.
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat();

  static const _accent = Color(0xFF0F3D3E);
  static const _base = '/api/lenderly/dialer/drives';
  static const _detail = TextStyle(fontSize: 10, color: Color(0xFF64748B));

  final _map = MapController();
  int? _userId;
  LatLng? _origin;
  LatLng? _destination;
  List<LatLng> _route = const [];
  Map<String, dynamic>? _estimate;
  // The drive's client_uuid (or a numeric id from an older saved drive). Symphony accepts either.
  String? _driveRef;
  // Who or what the pin is for: {label, borrower_id?, loan_id?}. Null for a bare map tap.
  Map<String, dynamic>? _target;
  // Street address of the pin, looked up from its lat/lng.
  String? _address;
  List<dynamic>? _borrowers;
  bool _busy = true;
  int _request = 0;
  // Nearby borrowers on the map: shown or hidden by a button, within a radius of where the collector is.
  bool _showNearby = false;
  double _radiusKm = 5;
  List<Map<String, dynamic>> _nearby = const [];
  int _notLocated = 0;
  bool _loadingNearby = false;
  Timer? _nearbyDebounce;

  // Which way the phone is facing, in degrees from north; null until the compass answers (or has none).
  double? _heading;
  StreamSubscription<CompassEvent>? _compass;

  // Live position: the dot follows the phone; while `_follow` the map stays centred on it.
  StreamSubscription<Position>? _gps;
  bool _follow = false;

  // Turn-by-turn: the route's manoeuvres (from OSRM), which one is coming up, and the route totals.
  List<Map<String, dynamic>> _steps = const [];
  int _stepIdx = 0;
  LatLng? _driveFrom;
  double _routeM = 0;
  double _routeS = 0;

  // While driving the map turns so the way you face is up, like Google Maps; the compass button switches back to north-up.
  bool _headingUp = true;
  Color get _fabBg => _driveRef != null ? const Color(0xFF111111) : Colors.white;
  Color get _fabFg => _driveRef != null ? Colors.white : _accent;
  bool get _rotated => _driveRef != null && _headingUp && _follow;

  // The search box is a floating icon that expands over the map.
  bool _searchOpen = false;
  LatLng? _nearbyFrom;

  // rate_per_km + osrm_url from Symphony, fetched once.
  Map<String, dynamic>? _config;

  // The open drive survives the app being killed while Google Maps is in front.
  String get _prefsKey => 'active_drive_$_userId';

  @override
  void initState() {
    super.initState();
    _init();
    _compass = FlutterCompass.events?.listen((e) {
      final h = e.heading;
      if (h == null || !mounted) return;
      // While moving, the direction of travel (GPS) wins; the compass is for standing still.
      final gpsAt = _gpsHeadingAt;
      if (gpsAt != null && DateTime.now().difference(gpsAt) < const Duration(seconds: 4)) return;
      _applyHeading(h);
    });
  }

  // Direction of travel from GPS, for phones with no compass (emulators) and for when moving.
  DateTime? _gpsHeadingAt;
  LatLng? _lastFix;

  /// Redraw only on a visible turn, so the map is not rebuilt for sensor noise.
  void _applyHeading(double h) {
    final d = _heading == null ? 360.0 : ((h - _heading!).abs() % 360);
    if (d <= 3 || d >= 357) return;
    setState(() => _heading = h);
    if (_rotated) {
      _map.rotate(-h);
      if (_origin != null) _followCentre(_origin!);
    }
  }

  /// Zoom buttons. Keeps the current centre, so a locked map stays locked on you.
  void _zoomBy(double step) {
    final cam = _map.camera;
    _map.move(cam.center, (cam.zoom + step).clamp(3.0, 19.0));
  }

  /// Google Maps' Re-center: lock the map back onto you, close up, turned to your heading.
  void _recenter() {
    final here = _origin;
    if (here == null) return;
    setState(() => _follow = true);
    if (_headingUp && _heading != null) _map.rotate(-_heading!);
    _followCentre(here, zoom: 18);
  }

  /// Keeps the map centred on [here], so your icon stays in the middle of the screen.
  void _followCentre(LatLng here, {double? zoom}) => _map.move(here, zoom ?? _map.camera.zoom);

  @override
  void dispose() {
    _compass?.cancel();
    _gps?.cancel();
    _pulse.dispose();
    _nearbyDebounce?.cancel();
    _map.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    await _guard(() async {
      _userId = (await SharedPrefsStorageService.getUserSession())?.userId;
      if (_userId == null) throw Exception('User session missing. Please log in again.');
      await _loadSaved();

      final saved = (await SharedPreferences.getInstance()).getString(
        _prefsKey,
      );
      if (saved != null) _applyDrive(jsonDecode(saved) as Map<String, dynamic>);

      _origin = await _currentLocation();

      final prefs = await SharedPreferences.getInstance();
      _showNearby = prefs.getBool('drive_nearby_show') ?? false;
      _radiusKm = (prefs.getDouble('drive_nearby_radius') ?? 5).clamp(1.0, 100.0);
      if (_showNearby) unawaited(_loadNearby());
      _startLive();
    });
  }

  // Permission is already granted by the first fix, so this only listens.
  void _startLive() {
    _gps?.cancel();
    _gps =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 5,
          ),
        ).listen((p) {
          if (p.isMocked || !mounted) return;
          final here = LatLng(p.latitude, p.longitude);
          final prev = _lastFix;
          if (p.speed > 1 && p.heading >= 0) {
            _gpsHeadingAt = DateTime.now();
            _applyHeading(p.heading);
            _lastFix = here;
          } else if (prev != null &&
              Geolocator.distanceBetween(prev.latitude, prev.longitude, here.latitude, here.longitude) > 4) {
            // No usable course from the phone: work it out from the last two fixes.
            _gpsHeadingAt = DateTime.now();
            _applyHeading((Geolocator.bearingBetween(prev.latitude, prev.longitude, here.latitude, here.longitude) + 360) % 360);
            _lastFix = here;
          } else {
            _lastFix ??= here;
          }
          if (_driveRef != null) _advanceStep(here);
          setState(() => _origin = here);
          if (_follow) _followCentre(here);
          // Refresh nearby borrowers after moving about half a km, not on every fix.
          final from = _nearbyFrom;
          if (_showNearby &&
              !_loadingNearby &&
              from != null &&
              Geolocator.distanceBetween(
                    from.latitude,
                    from.longitude,
                    here.latitude,
                    here.longitude,
                  ) >
                  500) {
            unawaited(_loadNearby());
          }
        }, onError: (_) {});
  }

  Future<LatLng> _currentLocation() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw Exception('Turn on location (GPS) and try again.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw Exception('Location permission is required.');
    }
    final position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
      timeLimit: const Duration(seconds: 20),
    );
    if (position.isMocked) throw Exception('Mock location detected. Turn it off and try again.');
    return LatLng(position.latitude, position.longitude);
  }

  Future<void> _guard(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      _snack(e.toString().replaceFirst('Exception: ', ''), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Preview only, straight from OSRM for speed. Symphony recomputes km and pay at Start Driving.
  Future<Map<String, dynamic>> _preview() async {
    if (_config == null) {
      final response = await ApiClient.get('$_base/config');
      if (response.statusCode != 200) {
        throw Exception(
          'Could not load drive settings (HTTP ${response.statusCode})',
        );
      }
      _config =
          (jsonDecode(response.body) as Map<String, dynamic>)['data']
              as Map<String, dynamic>;
    }
    final uri = Uri.parse(
      '${_config!['osrm_url']}/route/v1/driving/'
      '${_origin!.longitude},${_origin!.latitude};${_destination!.longitude},${_destination!.latitude}'
      '?overview=full&geometries=geojson&steps=true',
    );
    Map<String, dynamic> json;
    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      json = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw Exception('Route service is unavailable. Try again.');
    }
    if (json['code'] == 'NoRoute') throw Exception('No road route found to that location.');
    if (json['code'] != 'Ok') throw Exception('Route service is unavailable. Try again.');

    final route =
        (json['routes'] as List<dynamic>).first as Map<String, dynamic>;
    final km = ((route['distance'] as num) / 10).round() / 100;
    return {
      'distance_km': km,
      'duration_min': ((route['duration'] as num) / 60).round(),
      'gas_cost': km * (_config!['rate_per_km'] as num),
      'geometry': route['geometry'],
      'route_m': (route['distance'] as num).toDouble(),
      'route_s': (route['duration'] as num).toDouble(),
      // Compact manoeuvre list: type, modifier, street, bearing after, where, and metres until the next one.
      'steps': [
        for (final leg in route['legs'] as List<dynamic>)
          for (final st in (leg['steps'] as List<dynamic>))
            {
              't': st['maneuver']['type'],
              'm': st['maneuver']['modifier'],
              'n': st['name'],
              'b': st['maneuver']['bearing_after'],
              'lat': (st['maneuver']['location'][1] as num).toDouble(),
              'lng': (st['maneuver']['location'][0] as num).toDouble(),
              'd': (st['distance'] as num).toDouble(),
            },
      ],
    };
  }

  Map<String, dynamic> _trip() => {
    'origin_lat': _origin!.latitude,
    'origin_lng': _origin!.longitude,
    'dest_lat': _destination!.latitude,
    'dest_lng': _destination!.longitude,
  };

  List<LatLng> _points(Map<String, dynamic>? geometry) => [
    for (final c in (geometry?['coordinates'] as List<dynamic>? ?? const []))
      LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
  ];

  void _applyDrive(Map<String, dynamic> drive) {
    _driveRef = (drive['client_uuid'] ?? drive['id']).toString();
    _target = drive['target'] as Map<String, dynamic>?;
    _address = drive['address'] as String?;
    _destination = LatLng(
      (drive['dest_lat'] as num).toDouble(),
      (drive['dest_lng'] as num).toDouble(),
    );
    _route = _points(drive['geometry'] as Map<String, dynamic>?);
    _estimate = drive;
    _steps = [
      for (final st in (drive['steps'] as List<dynamic>? ?? const [])) Map<String, dynamic>.from(st as Map),
    ];
    _stepIdx = 0;
    _driveFrom = _origin;
    _routeM = ((drive['route_m'] ?? 0) as num).toDouble();
    _routeS = ((drive['route_s'] ?? 0) as num).toDouble();
  }

  // ---- turn-by-turn helpers -------------------------------------------------

  LatLng _stepAt(int i) => LatLng((_steps[i]['lat'] as num).toDouble(), (_steps[i]['lng'] as num).toDouble());

  double _metres(LatLng a, LatLng b) => Geolocator.distanceBetween(a.latitude, a.longitude, b.latitude, b.longitude);

  /// Moves on to the next manoeuvre once the current one is behind us.
  void _advanceStep(LatLng here) {
    if (_steps.length < 2) return;
    final from = _driveFrom;
    if (from == null) {
      // A drive restored after the app restarted: pick up at the manoeuvre nearest to where we are.
      _driveFrom = here;
      var best = 0;
      for (var i = 1; i < _steps.length; i++) {
        if (_metres(here, _stepAt(i)) < _metres(here, _stepAt(best))) best = i;
      }
      _stepIdx = best;
      return;
    }
    if (_stepIdx == 0) {
      if (_metres(here, from) > 40) _stepIdx = 1;
      return;
    }
    while (_stepIdx < _steps.length - 1 && _metres(here, _stepAt(_stepIdx)) < 30) {
      _stepIdx++;
    }
  }

  static const _compassNames = ['north', 'northeast', 'east', 'southeast', 'south', 'southwest', 'west', 'northwest'];

  String _stepText(Map<String, dynamic> st) {
    final type = st['t'] as String?;
    final mod = st['m'] as String?;
    final name = (st['n'] as String?)?.trim() ?? '';
    final onto = name.isEmpty ? '' : ' onto $name';
    if (type == 'arrive') return 'Arrive at destination';
    if (type == 'depart') {
      final b = ((st['b'] ?? 0) as num).toDouble();
      return 'Head ${_compassNames[((b + 22.5) % 360 ~/ 45)]}${name.isEmpty ? '' : ' on $name'}';
    }
    if (type == 'roundabout' || type == 'rotary') return 'Take the roundabout$onto';
    return switch (mod) {
      'left' => 'Turn left$onto',
      'right' => 'Turn right$onto',
      'slight left' => 'Keep left$onto',
      'slight right' => 'Keep right$onto',
      'sharp left' => 'Sharp left$onto',
      'sharp right' => 'Sharp right$onto',
      'uturn' => 'Make a U-turn',
      _ => 'Continue straight$onto',
    };
  }

  IconData _stepIcon(Map<String, dynamic> st) {
    final type = st['t'] as String?;
    if (type == 'arrive') return Icons.flag_rounded;
    if (type == 'roundabout' || type == 'rotary') return Icons.roundabout_left;
    return switch (st['m'] as String?) {
      'left' => Icons.turn_left,
      'right' => Icons.turn_right,
      'slight left' => Icons.turn_slight_left,
      'slight right' => Icons.turn_slight_right,
      'sharp left' => Icons.turn_sharp_left,
      'sharp right' => Icons.turn_sharp_right,
      'uturn' => Icons.u_turn_left,
      _ => Icons.straight,
    };
  }

  String _fmtDist(double m) => m < 1000 ? '${(m / 10).round() * 10} m' : '${(m / 1000).toStringAsFixed(1)} km';

  /// Metres left to the destination, along the route when we have it.
  double _remainingM(LatLng here) {
    if (_steps.isEmpty) return _destination == null ? 0 : _metres(here, _destination!);
    var m = _metres(here, _stepAt(_stepIdx));
    for (var i = _stepIdx; i < _steps.length; i++) {
      m += (_steps[i]['d'] as num).toDouble();
    }
    return m;
  }

  Future<void> _pick(LatLng point) async {
    if (_driveRef != null) return;
    final request = ++_request;
    setState(() {
      _destination = point;
      _address = null;
      _estimate = null;
      _route = const [];
    });
    // Runs beside the route preview; a failed lookup just leaves the address blank.
    _addressAt(point).then((address) {
      if (mounted && request == _request) setState(() => _address = address);
    });
    await _guard(() async {
      _origin = await _currentLocation();
      if (request != _request) return;
      final data = await _preview();
      if (request != _request) return; // a newer tap won
      _estimate = data;
      _route = _points(data['geometry'] as Map<String, dynamic>?);
    });
    // Zoom out so the whole trip is on screen: you, the route, and the destination.
    final here = _origin;
    if (mounted && request == _request && here != null) {
      setState(() => _follow = false);
      _map.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints([here, point, ..._route]),
          padding: const EdgeInsets.fromLTRB(40, 110, 40, 60),
          maxZoom: 17,
        ),
      );
    }
  }

  // A bare tap drops an old place-search label (it no longer matches the pin); a borrower stays the target.
  void _tap(LatLng point) {
    if (_driveRef != null) return;
    if (_target?['borrower_id'] == null) _target = null;
    _pick(point);
  }

  /// [googleMaps]: also hand the trip to Google Maps for turn-by-turn. Otherwise the drive runs on this map, following the phone's GPS.
  Future<void> _start({bool googleMaps = false}) => _guard(() async {
    _origin = await _currentLocation();
    var label = (_target?['label'] ?? _address) as String?;
    if (label != null && label.length > 250) label = label.substring(0, 250);

    // Saved on the phone first; it reaches Symphony now, or later if the connection is slow or gone.
    final ref = const Uuid().v4();
    final item = await OfflineVisitQueue.instance.enqueueJson(
      endpoint: _base,
      id: ref,
      title: (_target?['label'] ?? label ?? 'Drive') as String,
      subtitle: 'Start driving',
      body: {
        'user_id': _userId,
        ..._trip(),
        if (label != null) 'destination_label': label,
        'client_uuid': ref,
        'started_at': DateTime.now().toUtc().toIso8601String(),
        if (_target?['loan_id'] != null) 'loan_id': _target!['loan_id'],
      },
    );
    if (item.status == QueuedVisitStatus.failed) throw Exception(item.error ?? 'Could not start the drive.');

    final Map<String, dynamic> drive;
    if (item.status == QueuedVisitStatus.synced && item.result != null) {
      drive = {
        ...item.result!,
        'geometry': _estimate?['geometry'],
        'steps': _estimate?['steps'],
        'route_m': _estimate?['route_m'],
        'route_s': _estimate?['route_s'],
      };
      final shown = (_estimate?['gas_cost'] as num?)?.toStringAsFixed(2);
      final locked = (drive['gas_cost'] as num).toStringAsFixed(2);
      if (shown != locked) _snack('Gas pay locked at ₱$locked.');
    } else {
      // Offline: the drive runs from the phone. Km and pay are worked out and locked when it syncs.
      drive = {
        'client_uuid': ref,
        'dest_lat': _destination!.latitude,
        'dest_lng': _destination!.longitude,
        'geometry': _estimate?['geometry'],
        'steps': _estimate?['steps'],
        'route_m': _estimate?['route_m'],
        'route_s': _estimate?['route_s'],
        'distance_km': _estimate?['distance_km'],
        'duration_min': _estimate?['duration_min'],
        'gas_cost': _estimate?['gas_cost'],
      };
      _snack(
        'No connection. Drive saved on this phone and will sync automatically.',
      );
    }
    drive['target'] = _target;
    drive['address'] = _address;
    _applyDrive(drive);
    await (await SharedPreferences.getInstance()).setString(
      _prefsKey,
      jsonEncode(drive),
    );
    if (googleMaps) {
      await _navigate();
    } else {
      // In-app: the map follows the rider, close up.
      _follow = true;
      if (_headingUp && _heading != null) _map.rotate(-_heading!);
      _followCentre(_origin!, zoom: 18);
    }
  });

  Future<void> _navigate() async {
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&travelmode=two-wheeler'
      '&destination=${_destination!.latitude},${_destination!.longitude}',
    );
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      _snack('Could not open Google Maps.', isError: true);
    }
  }

  Future<void> _arrive() => _guard(() async {
    final here = await _currentLocation();
    _origin = here;
    // Same 100 m rule Symphony applies, so it also answers while offline.
    final meters = Geolocator.distanceBetween(
      here.latitude,
      here.longitude,
      _destination!.latitude,
      _destination!.longitude,
    );
    if (meters > 100) {
      throw Exception(
        'You are ${meters.round()} m from the destination. Move within 100 m and try again.',
      );
    }
    final item = await OfflineVisitQueue.instance.enqueueJson(
      endpoint: '$_base/$_driveRef/arrive',
      parentId: _driveRef,
      title: (_target?['label'] ?? _address ?? 'Drive') as String,
      subtitle: 'Arrived',
      body: {
        'user_id': _userId,
        'latitude': here.latitude,
        'longitude': here.longitude,
        'arrived_at': DateTime.now().toUtc().toIso8601String(),
      },
    );
    if (item.status == QueuedVisitStatus.failed) throw Exception(item.error ?? 'Arrival was not accepted.');
    if (item.status == QueuedVisitStatus.pending) {
      _snack(
        'No connection. Arrival saved on this phone and will confirm automatically.',
      );
    }
    final target = _target;
    await _clear();
    _snack('Arrival confirmed. Please file the visitation form.');
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VisitationRequestView(
          borrowerId: target?['borrower_id'] as int?,
          borrowerName: target?['borrower_id'] != null
              ? target!['label'] as String?
              : null,
          loanId: target?['loan_id'] as int?,
        ),
      ),
    );
  });

  Future<void> _setNearby(bool on) async {
    setState(() => _showNearby = on);
    (await SharedPreferences.getInstance()).setBool('drive_nearby_show', on);
    if (on) await _loadNearby();
  }

  void _setRadius(double km, {bool commit = false}) {
    setState(() => _radiusKm = km);
    _nearbyDebounce?.cancel();
    if (commit) {
      SharedPreferences.getInstance().then(
        (p) => p.setDouble('drive_nearby_radius', km),
      );
    }
    _nearbyDebounce = Timer(const Duration(milliseconds: 500), _loadNearby);
  }

  /// The collector's own borrowers whose address is on the map within the radius of where they are.
  Future<void> _loadNearby() async {
    final here = _origin;
    if (here == null || _userId == null) return;
    _nearbyFrom = here;
    setState(() => _loadingNearby = true);
    try {
      final response = await ApiClient.get(
        '$_base/nearby?user_id=$_userId&lat=${here.latitude}&lng=${here.longitude}&radius_km=$_radiusKm',
      );
      if (response.statusCode != 200) throw Exception('HTTP ${response.statusCode}');
      final data =
          (jsonDecode(response.body) as Map<String, dynamic>)['data']
              as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _nearby = (data['borrowers'] as List<dynamic>)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _notLocated = (data['not_located'] ?? 0) as int;
      });
    } catch (_) {
      _snack('Could not load nearby borrowers.', isError: true);
    } finally {
      if (mounted) setState(() => _loadingNearby = false);
    }
  }

  static const _precisionLabel = {
    'address': 'Exact address',
    'barangay': 'Approximate: barangay level',
    'city': 'Approximate: city only',
  };

  Color _precisionColor(String? p) => switch (p) {
    'address' => const Color(0xFF0F9D58),
    'barangay' => const Color(0xFFF59E0B),
    _ => const Color(0xFFEA580C),
  };

  Future<void> _showBorrowerPin(Map<String, dynamic> b) async {
    final precision = b['precision'] as String?;
    final canDrive = _driveRef == null;
    final go = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${b['name']}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if ('${b['address']}'.isNotEmpty)
                Text('${b['address']}', style: _detail),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.circle,
                    size: 12,
                    color: _precisionColor(precision),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${_precisionLabel[precision] ?? 'Location'} · ${(b['distance_km'] as num).toStringAsFixed(1)} km away',
                  ),
                ],
              ),
              if (precision != 'address')
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'The pin is a best guess. Tap the map to place the exact house.',
                    style: _detail,
                  ),
                ),
              const SizedBox(height: 12),
              if (canDrive)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(46),
                  ),
                  onPressed: () => Navigator.of(sheet).pop(true),
                  icon: const Icon(Icons.navigation_rounded),
                  label: const Text('Drive here'),
                ),
            ],
          ),
        ),
      ),
    );
    if (go != true || !mounted) return;
    _target = {
      'label': b['name'],
      'borrower_id': b['borrower_id'],
      'loan_id': b['loan_id'],
    };
    final point = LatLng(
      (b['lat'] as num).toDouble(),
      (b['lng'] as num).toDouble(),
    );
    _map.move(point, 15);
    if (precision != 'address') _snack('Approximate pin. Tap the map if the house is somewhere else.');
    await _pick(point);
  }

  // Saved places live on this phone, per user. Nothing goes to Symphony.
  List<Map<String, dynamic>> _saved = [];

  String get _savedKey => 'drive_saved_places_$_userId';

  Future<void> _loadSaved() async {
    final raw = (await SharedPreferences.getInstance()).getString(_savedKey);
    _saved = raw == null
        ? []
        : [for (final e in jsonDecode(raw) as List<dynamic>) Map<String, dynamic>.from(e as Map)];
  }

  Future<void> _storeSaved() async =>
      (await SharedPreferences.getInstance()).setString(_savedKey, jsonEncode(_saved));

  IconData _savedIcon(String name) => switch (name.toLowerCase()) {
        'home' => Icons.home_rounded,
        'work' => Icons.work_rounded,
        _ => Icons.star_rounded,
      };

  /// The list of saved places; tapping one sets it as the destination.
  Future<void> _openSaved() async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, update) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.5),
            child: _saved.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No saved places yet. Choose a destination, then tap the star on the "Going to" card.', textAlign: TextAlign.center),
                  )
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final place in _saved)
                        ListTile(
                          dense: true,
                          leading: Icon(_savedIcon('${place['name']}'), color: _accent),
                          title: Text('${place['name']}'),
                          subtitle: Text(
                            [if ((place['address'] as String?)?.isNotEmpty ?? false) place['address'], _coords(place)].join('\n'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 10),
                          ),
                          trailing: IconButton(
                            tooltip: 'Remove',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              _saved.remove(place);
                              await _storeSaved();
                              update(() {});
                            },
                          ),
                          onTap: () => Navigator.of(sheet).pop(place),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await _useSaved(picked);
  }

  /// Sets a saved place as the destination (list or quick chip).
  Future<void> _useSaved(Map<String, dynamic> place) async {
    if (_driveRef != null) return;
    _target = {'label': place['name']};
    final point = LatLng((place['lat'] as num).toDouble(), (place['lng'] as num).toDouble());
    _map.move(point, 15);
    await _pick(point);
  }

  String _coords(Map<String, dynamic> p) =>
      '${(p['lat'] as num).toStringAsFixed(6)}, ${(p['lng'] as num).toStringAsFixed(6)}';

  /// Names the chosen destination: quick Home / Work chips, or any name.
  Future<void> _savePlace() async {
    final dest = _destination;
    if (dest == null) return;
    var name = '';
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(sheet).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Save place as', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            Text(
              'Pin: ${dest.latitude.toStringAsFixed(6)}, ${dest.longitude.toStringAsFixed(6)}',
              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              for (final n in const ['Home', 'Work'])
                ActionChip(avatar: Icon(_savedIcon(n), size: 16), label: Text(n), onPressed: () => Navigator.of(sheet).pop(n)),
            ]),
            const SizedBox(height: 8),
            TextField(
              decoration: const InputDecoration(isDense: true, hintText: 'Or type a name', border: OutlineInputBorder()),
              textInputAction: TextInputAction.done,
              onChanged: (v) => name = v,
              onSubmitted: (v) => Navigator.of(sheet).pop(v),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => Navigator.of(sheet).pop(name), child: const Text('Save')),
            ),
          ],
        ),
      ),
    );
    final label = chosen?.trim() ?? '';
    if (label.isEmpty || !mounted) return;
    // Same name replaces the old place, so "Home" always means one spot.
    _saved.removeWhere((p) => '${p['name']}'.toLowerCase() == label.toLowerCase());
    _saved.insert(0, {'name': label, 'lat': dest.latitude, 'lng': dest.longitude, 'address': _address});
    await _storeSaved();
    _snack('Saved "$label".');
  }

  // Where the collector is right now, by name (barangay and city), to list the borrowers around them first.
  Set<String> _myBarangay = {};
  String? _myCity;
  LatLng? _areaFrom;

  static String _norm(Object? v) => '$v'
      .toUpperCase()
      .replaceAll(RegExp(r'\b(BARANGAY|BRGY\.?|BGY\.?|CITY OF|CITY|MUNICIPALITY OF|MUNICIPALITY)\b'), '')
      .replaceAll(RegExp(r'[^A-Z0-9 ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Reverse-geocodes the phone's position (once per ~1 km moved). Offline or failed: the list just stays alphabetical.
  Future<void> _loadMyArea() async {
    final here = _origin;
    if (here == null) return;
    final from = _areaFrom;
    if (from != null && Geolocator.distanceBetween(from.latitude, from.longitude, here.latitude, here.longitude) < 1000) return;
    try {
      final response = await http.get(
        Uri.https('nominatim.openstreetmap.org', '/reverse', {
          'lat': '${here.latitude}', 'lon': '${here.longitude}', 'format': 'jsonv2', 'zoom': '16', 'addressdetails': '1',
        }),
        headers: {'User-Agent': 'lenderly_dialer'},
      ).timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return;
      final a = ((jsonDecode(response.body) as Map<String, dynamic>)['address'] ?? const {}) as Map<String, dynamic>;
      _myBarangay = {
        for (final k in ['suburb', 'village', 'neighbourhood', 'quarter', 'city_district'])
          if (a[k] != null && _norm(a[k]).isNotEmpty) _norm(a[k]),
      };
      final city = a['city'] ?? a['town'] ?? a['municipality'] ?? a['county'];
      _myCity = city == null ? null : _norm(city);
      _areaFrom = here;
    } catch (_) {}
  }

  /// 0 = same barangay as the collector, 1 = same city, 2 = elsewhere.
  int _areaRank(dynamic b) {
    final brgy = _norm(b['barangay']);
    final city = _norm(b['city']);
    if (brgy.isNotEmpty && _myBarangay.any((m) => m == brgy || m.contains(brgy) || brgy.contains(m))) return 0;
    if (city.isNotEmpty && _myCity != null && (city == _myCity || city.contains(_myCity!) || _myCity!.contains(city))) return 1;
    return 2;
  }

  Future<void> _pickBorrower() async {
    if (_borrowers == null) {
      await _guard(() async {
        final response = await ApiClient.get(
          '$_base/borrowers?user_id=$_userId',
        );
        if (response.statusCode != 200) {
          throw Exception(
            'Could not load your accounts (HTTP ${response.statusCode})',
          );
        }
        _borrowers =
            (jsonDecode(response.body) as Map<String, dynamic>)['data']
                as List<dynamic>;
      });
    }
    await _loadMyArea();
    final all = _borrowers == null ? null : ([..._borrowers!]..sort((a, b) {
            final r = _areaRank(a).compareTo(_areaRank(b));
            return r != 0 ? r : '${a['name']}'.compareTo('${b['name']}');
          }));
    if (all == null || !mounted) return;
    final nearYou = [if (_myBarangay.isNotEmpty) _myBarangay.first, if (_myCity != null) _myCity!].join(', ');

    var query = '';
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, update) {
          final rows = all
              .where(
                (b) => '${b['name']} ${b['address']}'.toLowerCase().contains(
                  query.toLowerCase(),
                ),
              )
              .toList();
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sheet).viewInsets.bottom,
            ),
            child: SizedBox(
              height: MediaQuery.of(sheet).size.height * 0.6,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search your borrowers',
                      ),
                      onChanged: (v) => update(() => query = v),
                    ),
                  ),
                  if (nearYou.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text('You are in $nearYou. Borrowers here come first.', style: _detail),
                      ),
                    ),
                  Expanded(
                    child: rows.isEmpty
                        ? const Center(
                            child: Text('No assigned borrowers found.'),
                          )
                        : ListView.builder(
                            itemCount: rows.length,
                            itemBuilder: (_, i) => ListTile(
                              title: Text('${rows[i]['name']}'),
                              subtitle: Text('${rows[i]['address']}'),
                              leading: switch (_areaRank(rows[i])) {
                                0 => const Tooltip(message: 'Same barangay', child: Icon(Icons.my_location, color: Color(0xFF0F9D58), size: 18)),
                                1 => const Tooltip(message: 'Same city', child: Icon(Icons.location_city, color: Color(0xFFF59E0B), size: 18)),
                                _ => null,
                              },
                              trailing: rows[i]['lat'] != null
                                  ? const Icon(
                                      Icons.location_on,
                                      color: Colors.red,
                                    )
                                  : null,
                              onTap: () => Navigator.of(
                                sheet,
                              ).pop(rows[i] as Map<String, dynamic>),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (picked == null || !mounted) return;

    _target = {
      'label': picked['name'],
      'borrower_id': picked['borrower_id'],
      'loan_id': picked['loan_id'],
    };
    if (picked['lat'] != null && picked['lng'] != null) {
      final point = LatLng(
        (picked['lat'] as num).toDouble(),
        (picked['lng'] as num).toDouble(),
      );
      _map.move(point, 15);
      _snack('Check the pin. Tap the map if the house is somewhere else.');
      await _pick(point);
      return;
    }

    setState(() {
      _destination = null;
      _estimate = null;
      _route = const [];
    });
    final places = await _findPlaces(picked['address'] as String);
    if (places.isNotEmpty) _map.move(_placePoint(places.first), 14);
    _snack(
      "This address isn't on the map yet. Search nearby or tap the house.",
    );
  }

  // shortcut: public Nominatim, search on submit only (its policy bans autocomplete); self-host or buy geocoding for heavy use.
  Future<List<dynamic>> _findPlaces(String query) async {
    if (query.trim().isEmpty) return const [];
    try {
      final response = await http
          .get(
            Uri.https('nominatim.openstreetmap.org', '/search', {
              'q': query,
              'format': 'jsonv2',
              'countrycodes': 'ph',
              'limit': '6',
            }),
            headers: {'User-Agent': 'lenderly_dialer'},
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) return jsonDecode(response.body) as List<dynamic>;
    } catch (_) {}
    _snack('Place search failed. You can still tap the map.', isError: true);
    return const [];
  }

  Future<String?> _addressAt(LatLng point) async {
    try {
      final response = await http
          .get(
            Uri.https('nominatim.openstreetmap.org', '/reverse', {
              'lat': '${point.latitude}',
              'lon': '${point.longitude}',
              'format': 'jsonv2',
              'zoom': '18',
            }),
            headers: {'User-Agent': 'lenderly_dialer'},
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        return (jsonDecode(response.body)
                as Map<String, dynamic>)['display_name']
            as String?;
      }
    } catch (_) {}
    return null;
  }

  LatLng _placePoint(dynamic place) => LatLng(
    double.parse(place['lat'] as String),
    double.parse(place['lon'] as String),
  );

  Future<void> _search(String query) async {
    final places = await _findPlaces(query);
    if (!mounted) return;
    if (places.isEmpty) {
      _snack('No place found. Try a nearby landmark, or tap the map.');
      return;
    }
    final picked = await showModalBottomSheet<dynamic>(
      context: context,
      builder: (sheet) => ListView(
        shrinkWrap: true,
        children: [
          for (final p in places)
            ListTile(
              leading: const Icon(Icons.place_outlined),
              title: Text('${p['display_name']}'),
              onTap: () => Navigator.of(sheet).pop(p),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    // A borrower picked first stays the target; the search only finds their house.
    if (_target?['borrower_id'] == null) {
      final name = '${picked['display_name']}';
      _target = {'label': name.length > 250 ? name.substring(0, 250) : name};
    }
    final point = _placePoint(picked);
    _map.move(point, 16);
    await _pick(point);
  }

  Future<void> _locateMe() => _guard(() async {
    final here = await _currentLocation();
    _origin = here;
    setState(() => _follow = true);
    if (_rotated && _heading != null) _map.rotate(-_heading!);
    _followCentre(here, zoom: 16);
    if (_showNearby) unawaited(_loadNearby());
  });

  /// Abandons the running drive: Symphony marks it cancelled (now, or when the phone is back online), then the screen resets.
  Future<void> _cancelRide() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Cancel this ride?'),
        content: const Text('The drive is marked cancelled and no gas pay is earned for it.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Keep driving')),
          TextButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Cancel ride')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _guard(() async {
      final ref = _driveRef;
      if (ref != null) {
        await OfflineVisitQueue.instance.enqueueJson(
          endpoint: '$_base/$ref/cancel',
          parentId: ref,
          title: (_target?['label'] ?? _address ?? 'Drive') as String,
          subtitle: 'Cancelled',
          body: {'user_id': _userId},
        );
      }
      await _clear();
      _snack('Ride cancelled.');
    });
  }

  Future<void> _clear() async {
    await (await SharedPreferences.getInstance()).remove(_prefsKey);
    _map.rotate(0);
    _steps = const [];
    _stepIdx = 0;
    _driveRef = null;
    _target = null;
    _address = null;
    _destination = null;
    _estimate = null;
    _route = const [];
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final origin = _origin;
    return Scaffold(
      // While driving the screen is the map itself, like a navigation app: banner on top, bar below.
      appBar: _driveRef != null
          ? null
          : AppBar(
              title: const Text('Drive'),
              backgroundColor: _accent,
              foregroundColor: Colors.white,
            ),
      body: origin == null
          ? Center(
              child: _busy
                  ? const CircularProgressIndicator()
                  : ElevatedButton(
                      onPressed: _init,
                      child: const Text('Retry location'),
                    ),
            )
          : Column(
              children: [
                if (_driveRef == null && (_target != null || _destination != null))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 2, 4, 2),
                    child: Row(children: [
                      Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Going to: ${_target?['label'] ?? _address ?? 'Dropped pin'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
                        ),
                        if (_target != null && _address != null)
                          Text(
                            _address!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 8, color: Color(0xFF64748B)),
                          ),
                        if (_destination != null)
                          Text(
                            '${_destination!.latitude.toStringAsFixed(6)}, ${_destination!.longitude.toStringAsFixed(6)}',
                            style: const TextStyle(fontSize: 8, color: Color(0xFF64748B)),
                          ),
                      ],
                    )),
                      if (_destination != null)
                        IconButton(
                          tooltip: 'Save place',
                          visualDensity: VisualDensity.compact,
                          iconSize: 20,
                          onPressed: _busy ? null : _savePlace,
                          icon: const Icon(Icons.star_border_rounded, color: Color(0xFFF59E0B)),
                        ),
                    ]),
                  ),
                Expanded(
                  child: FlutterMap(
                    mapController: _map,
                    options: MapOptions(
                      initialCenter: origin,
                      initialZoom: 14,
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                      onTap: (_, point) => _busy ? null : _tap(point),
                      // Dragging the map by hand stops following, like Google Maps.
                      onPositionChanged: (_, byGesture) {
                        if (byGesture && _follow) {
                          setState(() => _follow = false);
                          // While driving the map keeps its turn; Re-center brings the lock back.
                          if (_driveRef == null && _map.camera.rotation != 0) _map.rotate(0);
                        }
                      },
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'lenderly_dialer',
                      ),
                      if (_route.isNotEmpty)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: _route,
                              strokeWidth: 5,
                              color: const Color(0xFF1677FF),
                            ),
                          ],
                        ),
                      if (_showNearby)
                        CircleLayer(
                          circles: [
                            CircleMarker(
                              point: origin,
                              radius: _radiusKm * 1000,
                              useRadiusInMeter: true,
                              color: const Color(
                                0xFF1677FF,
                              ).withValues(alpha: 0.08),
                              borderColor: const Color(
                                0xFF1677FF,
                              ).withValues(alpha: 0.5),
                              borderStrokeWidth: 1.5,
                            ),
                          ],
                        ),
                      if (_showNearby)
                        MarkerLayer(
                          markers: [
                            for (final b in _nearby)
                              Marker(
                                rotate: true,
                                point: LatLng(
                                  (b['lat'] as num).toDouble(),
                                  (b['lng'] as num).toDouble(),
                                ),
                                width: 36,
                                height: 36,
                                child: GestureDetector(
                                  onTap: () => _showBorrowerPin(b),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.white,
                                      border: Border.all(
                                        color: _precisionColor(
                                          b['precision'] as String?,
                                        ),
                                        width: 3,
                                      ),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Colors.black26,
                                          blurRadius: 4,
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      Icons.home_rounded,
                                      size: 18,
                                      color: _precisionColor(
                                        b['precision'] as String?,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: origin,
                            rotate: true,
                            width: 72,
                            height: 72,
                            child: Stack(alignment: Alignment.center, children: [
                              CustomPaint(size: const Size(72, 72), painter: _MyLocationPainter(_rotated ? 0 : _heading, _pulse, showDot: _driveRef == null)),
                              // While driving, the dot becomes a navigation arrow: forward is up while the map is turned, else it follows the heading.
                              if (_driveRef != null)
                                Transform.rotate(
                                  angle: (_rotated ? 0 : (_heading ?? 0)) * math.pi / 180,
                                  child: const Icon(
                                    Icons.navigation,
                                    size: 46,
                                    color: Color(0xFF1A73E8),
                                    shadows: [Shadow(color: Colors.white, blurRadius: 8), Shadow(color: Colors.black54, blurRadius: 4)],
                                  ),
                                ),
                            ]),
                          ),
                          if (_destination != null)
                            Marker(
                              point: _destination!,
                              rotate: true,
                              width: 44,
                              height: 44,
                              alignment: Alignment.topCenter,
                              child: const Icon(
                                Icons.location_on,
                                color: Colors.red,
                                size: 44,
                              ),
                            ),
                        ],
                      ),
                      if (_driveRef != null) _navBanner(origin),
                      // Zoom buttons, bottom left.
                      Align(
                        alignment: Alignment.bottomLeft,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(12, 12, 12, _driveRef != null ? 16 : 36),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FloatingActionButton.small(
                                heroTag: null,
                                tooltip: 'Zoom in',
                                shape: const CircleBorder(),
                                backgroundColor: _fabBg,
                                foregroundColor: _fabFg,
                                onPressed: () => _zoomBy(1),
                                child: const Icon(Icons.add),
                              ),
                              const SizedBox(height: 8),
                              FloatingActionButton.small(
                                heroTag: null,
                                tooltip: 'Zoom out',
                                shape: const CircleBorder(),
                                backgroundColor: _fabBg,
                                foregroundColor: _fabFg,
                                onPressed: () => _zoomBy(-1),
                                child: const Icon(Icons.remove),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Panned away while driving: a Re-center pill brings the lock back, like Google Maps.
                      if (_driveRef != null && !_follow)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: const Color(0xFF1A73E8),
                                elevation: 4,
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                                textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                              ),
                              onPressed: _recenter,
                              icon: const Icon(Icons.navigation, size: 18),
                              label: const Text('Re-center'),
                            ),
                          ),
                        ),
                      if (_searchOpen && _driveRef == null)
                        Align(
                          alignment: Alignment.topCenter,
                          child: Card(
                            margin: const EdgeInsets.all(8),
                            child: Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      autofocus: true,
                                      enabled: !_busy,
                                      style: const TextStyle(fontSize: 13),
                                      textInputAction: TextInputAction.search,
                                      onSubmitted: (q) {
                                        setState(() => _searchOpen = false);
                                        _search(q);
                                      },
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        border: InputBorder.none,
                                        hintText: 'Search a place or landmark',
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Saved places',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _busy
                                        ? null
                                        : () {
                                            setState(() => _searchOpen = false);
                                            _openSaved();
                                          },
                                    icon: const Icon(Icons.star_rounded, color: Color(0xFFF59E0B)),
                                  ),
                                  IconButton(
                                    tooltip: 'My borrowers',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: _busy
                                        ? null
                                        : () {
                                            setState(() => _searchOpen = false);
                                            _pickBorrower();
                                          },
                                    icon: Icon(Icons.people_alt_rounded, color: _accent),
                                  ),
                                  IconButton(
                                    tooltip: 'Close search',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => setState(() => _searchOpen = false),
                                    icon: const Icon(Icons.close),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (_showNearby)
                        Align(
                          alignment: Alignment.topCenter,
                          child: Card(
                            margin: EdgeInsets.fromLTRB(8, _driveRef != null ? 150 : (_searchOpen ? 60 : 8), 8, 8),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(10, 2, 0, 0),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          _loadingNearby
                                              ? 'Looking for borrowers…'
                                              : '${_nearby.length} borrower${_nearby.length == 1 ? '' : 's'} within ${_radiusKm.toStringAsFixed(_radiusKm % 1 == 0 ? 0 : 1)} km',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Hide nearby borrowers',
                                        visualDensity: VisualDensity.compact,
                                        iconSize: 18,
                                        icon: const Icon(Icons.close),
                                        onPressed: () => _setNearby(false),
                                      ),
                                    ],
                                  ),
                                  SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 2,
                                      overlayShape:
                                          const RoundSliderOverlayShape(
                                            overlayRadius: 12,
                                          ),
                                      thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 7,
                                      ),
                                    ),
                                    child: Slider(
                                      min: 1,
                                      max: 100,
                                      divisions: 99,
                                      value: _radiusKm,
                                      label:
                                          '${_radiusKm.toStringAsFixed(1)} km',
                                      onChanged: (v) => _setRadius(v),
                                      onChangeEnd: (v) =>
                                          _setRadius(v, commit: true),
                                    ),
                                  ),
                                  if (_notLocated > 0)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 4,
                                        right: 8,
                                      ),
                                      child: Text(
                                        '$_notLocated not on the map yet.',
                                        style: _detail,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      Align(
                        alignment: Alignment.bottomRight,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 36),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_driveRef != null) ...[
                                FloatingActionButton.small(
                                  heroTag: null,
                                  tooltip: 'Open in Google Maps',
                                  shape: const CircleBorder(),
                                  backgroundColor: _fabBg,
                                  foregroundColor: _fabFg,
                                  onPressed: _navigate,
                                  child: const Icon(Icons.map_rounded),
                                ),
                                const SizedBox(height: 8),
                                FloatingActionButton.small(
                                  heroTag: null,
                                  tooltip: _headingUp ? 'Facing up. Tap for north-up' : 'North-up. Tap to face up',
                                  shape: const CircleBorder(),
                                  backgroundColor: _headingUp ? _accent : _fabBg,
                                  foregroundColor: _headingUp ? Colors.white : _fabFg,
                                  onPressed: () {
                                    setState(() => _headingUp = !_headingUp);
                                    if (_headingUp && _follow && _heading != null) {
                                      _map.rotate(-_heading!);
                                    } else {
                                      _map.rotate(0);
                                    }
                                  },
                                  child: const Icon(Icons.explore),
                                ),
                                const SizedBox(height: 8),
                              ],
                              if (_driveRef == null) ...[
                                FloatingActionButton.small(
                                  heroTag: null,
                                  tooltip: 'Search a place or borrower',
                                  shape: const CircleBorder(),
                                  backgroundColor: _searchOpen ? _accent : _fabBg,
                                  foregroundColor: _searchOpen ? Colors.white : _fabFg,
                                  onPressed: _busy ? null : () => setState(() => _searchOpen = !_searchOpen),
                                  child: const Icon(Icons.search),
                                ),
                                const SizedBox(height: 8),
                              ],
                              // Show or hide my borrowers near me.
                              FloatingActionButton.small(
                                heroTag: null,
                                tooltip: _showNearby
                                    ? 'Hide nearby borrowers'
                                    : 'Show nearby borrowers',
                                shape: const CircleBorder(),
                                backgroundColor: _showNearby
                                    ? _accent
                                    : _fabBg,
                                foregroundColor: _showNearby
                                    ? Colors.white
                                    : _fabFg,
                                onPressed: _busy
                                    ? null
                                    : () => _setNearby(!_showNearby),
                                child: Icon(
                                  _loadingNearby
                                      ? Icons.hourglass_top_rounded
                                      : Icons.person_pin_circle_outlined,
                                ),
                              ),
                              const SizedBox(height: 8),
                              // My visitation case logs, with their sync status.
                              ListenableBuilder(
                                listenable: OfflineVisitQueue.instance,
                                builder: (context, _) => FloatingActionButton.small(
                                  heroTag: null,
                                  tooltip: 'My visit logs',
                                  shape: const CircleBorder(),
                                  backgroundColor: _fabBg,
                                  foregroundColor: _fabFg,
                                  onPressed: () => showVisitSyncPanel(context),
                                  child: Badge(
                                    isLabelVisible:
                                        OfflineVisitQueue
                                            .instance
                                            .unsyncedCount >
                                        0,
                                    label: Text(
                                      '${OfflineVisitQueue.instance.unsyncedCount}',
                                    ),
                                    child: const Icon(Icons.list_alt),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              FloatingActionButton.small(
                                shape: const CircleBorder(),
                                tooltip: _follow
                                    ? 'Following you'
                                    : 'Follow my location',
                                backgroundColor: _follow
                                    ? const Color(0xFF1A73E8)
                                    : _fabBg,
                                foregroundColor: _follow
                                    ? Colors.white
                                    : (_driveRef != null ? Colors.white : const Color(0xFF1A73E8)),
                                onPressed: _driveRef != null
                                    ? _recenter
                                    : _busy
                                    ? null
                                    : (_follow
                                          ? () =>
                                                setState(() => _follow = false)
                                          : _locateMe),
                                child: Icon(
                                  _follow
                                      ? Icons.my_location
                                      : Icons.location_searching,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
      bottomNavigationBar: origin == null
          ? null
          : SafeArea(top: false, child: _panel()),
    );
  }

  Widget _panel() {
    if (_driveRef != null) return _drivingBar();
    final e = _estimate;
    final style = ElevatedButton.styleFrom(
      backgroundColor: _accent,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(32),
      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      padding: const EdgeInsets.symmetric(vertical: 2),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (e == null && _destination == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text(
                  'Tap the map to choose where you are going.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11),
                ),
                if (_saved.isNotEmpty)
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(top: 4),
                      children: [
                        for (final place in _saved)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              visualDensity: VisualDensity.compact,
                              avatar: Icon(_savedIcon('${place['name']}'), size: 14, color: _accent),
                              label: Text('${place['name']}', style: const TextStyle(fontSize: 11)),
                              onPressed: _busy ? null : () => _useSaved(place),
                            ),
                          ),
                      ],
                    ),
                  ),
              ]),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _stat(
                    'Distance',
                    e?['distance_km'] == null ? '—' : '${e!['distance_km']} km',
                  ),
                  _stat(
                    'Time',
                    e?['duration_min'] == null
                        ? '—'
                        : '${e!['duration_min']} min',
                  ),
                  _stat(
                    'Gas pay',
                    e?['gas_cost'] == null
                        ? '—'
                        : '₱${(e!['gas_cost'] as num).toStringAsFixed(2)}',
                  ),
                ],
              ),
            ),
            if (e == null)
              const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: Text(
                  'Estimate unavailable (no connection). You can still start; km and pay are worked out when it syncs.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 9, color: Color(0xFF64748B)),
                ),
              ),
            Row(children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: style,
                      onPressed: _busy ? null : () => _start(),
                      icon: const Icon(Icons.two_wheeler),
                      label: const Text('Start Driving'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(32),
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      onPressed: _busy ? null : () => _start(googleMaps: true),
                      icon: const Icon(Icons.map_outlined),
                      label: const Text('Use Google Maps'),
                    ),
                  ),
                ])
          ],
        ],
      ),
    );
  }

  /// Top card like Google Maps: arrow, distance to the next manoeuvre, what to do, and a "Then" hint.
  Widget _navBanner(LatLng here) {
    final hasSteps = _steps.isNotEmpty;
    final st = hasSteps ? _steps[_stepIdx] : null;
    final toNext = hasSteps && _stepIdx > 0 ? _metres(here, _stepAt(_stepIdx)) : null;
    final label = (_target?['label'] ?? _address ?? 'destination') as String;
    final text = st != null ? _stepText(st) : 'Head to $label';
    final next = hasSteps && _stepIdx + 1 < _steps.length ? _steps[_stepIdx + 1] : null;
    const teal = Color(0xFF00605A);

    return Align(
      alignment: Alignment.topCenter,
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(10, 8, 10, 0),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: BoxDecoration(
                color: teal,
                borderRadius: BorderRadius.vertical(top: const Radius.circular(18), bottom: Radius.circular(next == null ? 18 : 0)),
                boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 8)],
              ),
              child: Row(
                children: [
                  Icon(st != null ? _stepIcon(st) : Icons.straight, color: Colors.white, size: 44),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (toNext != null)
                          Text(_fmtDist(toNext), style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700)),
                        Text(
                          text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white, fontSize: toNext != null ? 16 : 26, fontWeight: toNext != null ? FontWeight.w500 : FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (next != null)
              Container(
                margin: const EdgeInsets.only(left: 10),
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                decoration: const BoxDecoration(
                  color: Color(0xFF004A45),
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Then', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 10),
                    Icon(_stepIcon(next), color: Colors.white, size: 26),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Dark bottom bar like Google Maps: close, minutes left, distance and arrival time, and the arrive button.
  Widget _drivingBar() {
    final here = _origin;
    final left = here == null ? 0.0 : _remainingM(here);
    final mins = _routeM > 0 && _routeS > 0 ? math.max(1, (_routeS * (left / _routeM) / 60).round()) : null;
    final eta = mins == null ? null : DateFormat('h:mm a').format(DateTime.now().add(Duration(minutes: mins)));

    Widget round(IconData icon, VoidCallback? onTap, {Color? fill, String? tip}) => Tooltip(
          message: tip ?? '',
          child: InkResponse(
            onTap: onTap,
            child: Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: fill,
                border: fill == null ? Border.all(color: Colors.white54, width: 1.5) : null,
              ),
              child: Icon(icon, color: Colors.white, size: 28),
            ),
          ),
        );

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF111111),
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 8),
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  round(Icons.close, _busy ? null : _cancelRide, tip: 'Cancel ride'),
                  Expanded(
                    child: Column(
                      children: [
                        Text(mins == null ? _fmtDist(left) : '$mins min',
                            style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w600)),
                        Text(
                          mins == null ? 'Straight line' : '${_fmtDist(left)}  •  $eta',
                          style: const TextStyle(color: Colors.white70, fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                  round(Icons.check_rounded, _busy ? null : _arrive, fill: const Color(0xFF1A73E8), tip: "I've arrived"),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value) => Column(
    children: [
      Text(
        value,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
      ),
      Text(
        label,
        style: const TextStyle(fontSize: 9, color: Color(0xFF64748B)),
      ),
    ],
  );
}

/// A blue dot with a white ring, like Google Maps. When the compass answers, a beam shows which way you face.
class _MyLocationPainter extends CustomPainter {
  _MyLocationPainter(this.heading, this.pulse, {this.showDot = true}) : super(repaint: pulse);
  final bool showDot;
  final double? heading;
  final Animation<double> pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const blue = Color(0xFF1A73E8);
    if (heading != null) {
      final r = size.width / 2;
      final a = (heading! - 90) * math.pi / 180; // 0 deg = north = up
      final beam = ui.Path()
        ..moveTo(c.dx, c.dy)
        ..arcTo(Rect.fromCircle(center: c, radius: r), a - 0.5, 1.0, false)
        ..close();
      canvas.drawPath(
        beam,
        Paint()
          ..shader = RadialGradient(
            colors: [blue.withValues(alpha: 0.55), blue.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
    // Ring that grows and fades, then repeats.
    canvas.drawCircle(
      c,
      9 + 27 * pulse.value,
      Paint()..color = blue.withValues(alpha: 0.3 * (1 - pulse.value)),
    );
    canvas.drawCircle(c, 16, Paint()..color = blue.withValues(alpha: 0.15));
    if (!showDot) return;
    canvas.drawCircle(c, 9, Paint()..color = Colors.white);
    canvas.drawCircle(c, 6.5, Paint()..color = blue);
  }

  @override
  bool shouldRepaint(_MyLocationPainter old) => old.heading != heading || old.showDot != showDot;
}
