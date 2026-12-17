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
      // Redraw only on a visible turn, so the map is not rebuilt for sensor noise.
      final d = _heading == null ? 360.0 : ((h - _heading!).abs() % 360);
      if (d > 3 && d < 357) setState(() => _heading = h);
    });
  }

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

      final saved = (await SharedPreferences.getInstance()).getString(
        _prefsKey,
      );
      if (saved != null) _applyDrive(jsonDecode(saved) as Map<String, dynamic>);

      _origin = await _currentLocation();

      final prefs = await SharedPreferences.getInstance();
      _showNearby = prefs.getBool('drive_nearby_show') ?? false;
      _radiusKm = prefs.getDouble('drive_nearby_radius') ?? 5;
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
          setState(() => _origin = here);
          if (_follow) _map.move(here, _map.camera.zoom);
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
      '?overview=full&geometries=geojson',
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
      drive = {...item.result!, 'geometry': _estimate?['geometry']};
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
      _map.move(_origin!, 17);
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
    final all = _borrowers;
    if (all == null || !mounted) return;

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
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search your borrowers',
                      ),
                      onChanged: (v) => update(() => query = v),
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
    _map.move(here, 16);
    setState(() => _follow = true);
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
      appBar: AppBar(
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
                if (_target != null || _destination != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 2),
                    child: Column(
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
                    ),
                  ),
                Expanded(
                  child: FlutterMap(
                    mapController: _map,
                    options: MapOptions(
                      initialCenter: origin,
                      initialZoom: 14,
                      onTap: (_, point) => _busy ? null : _tap(point),
                      // Dragging the map by hand stops following, like Google Maps.
                      onPositionChanged: (_, byGesture) {
                        if (byGesture && _follow) setState(() => _follow = false);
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
                            width: 72,
                            height: 72,
                            child: Stack(alignment: Alignment.center, children: [
                              CustomPaint(size: const Size(72, 72), painter: _MyLocationPainter(_heading, _pulse, showDot: _driveRef == null)),
                              // While driving, the dot becomes a motorcycle.
                              if (_driveRef != null)
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1A73E8),
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white, width: 2.5),
                                    boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4)],
                                  ),
                                  child: const Icon(Icons.two_wheeler, color: Colors.white, size: 20),
                                ),
                            ]),
                          ),
                          if (_destination != null)
                            Marker(
                              point: _destination!,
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
                            margin: EdgeInsets.fromLTRB(8, _searchOpen && _driveRef == null ? 60 : 8, 8, 8),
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
                                      min: 0.5,
                                      max: 25,
                                      divisions: 49,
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
                              if (_driveRef == null) ...[
                                FloatingActionButton.small(
                                  heroTag: null,
                                  tooltip: 'Search a place or borrower',
                                  shape: const CircleBorder(),
                                  backgroundColor: _searchOpen ? _accent : Colors.white,
                                  foregroundColor: _searchOpen ? Colors.white : _accent,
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
                                    : Colors.white,
                                foregroundColor: _showNearby
                                    ? Colors.white
                                    : _accent,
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
                                  backgroundColor: Colors.white,
                                  foregroundColor: _accent,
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
                                    : Colors.white,
                                foregroundColor: _follow
                                    ? Colors.white
                                    : const Color(0xFF1A73E8),
                                onPressed: _busy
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
    final e = _estimate;
    final driving = _driveRef != null;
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
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Text(
                'Tap the map to choose where you are going.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11),
              ),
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
            if (e == null && !driving)
              const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: Text(
                  'Estimate unavailable (no connection). You can still start; km and pay are worked out when it syncs.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 9, color: Color(0xFF64748B)),
                ),
              ),
            if (!driving)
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
            else ...[
              ElevatedButton.icon(
                style: style,
                onPressed: _busy ? null : _arrive,
                icon: const Icon(Icons.where_to_vote_rounded),
                label: const Text("I've Arrived"),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: style.copyWith(backgroundColor: const WidgetStatePropertyAll(Color(0xFF1A73E8))),
                      onPressed: _navigate,
                      icon: const Icon(Icons.map_rounded, size: 18),
                      label: const Text('Open Google Maps'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: style.copyWith(backgroundColor: WidgetStatePropertyAll(Colors.red.shade600)),
                      onPressed: _busy ? null : _cancelRide,
                      icon: const Icon(Icons.cancel_rounded, size: 18),
                      label: const Text('Cancel ride'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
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
