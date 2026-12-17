import 'dart:convert';

import 'package:uuid/uuid.dart';
import 'package:lenderly_dialer/commons/services/offline_visit_queue.dart';
import 'package:lenderly_dialer/commons/widgets/visit_sync_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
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

class _DriveViewState extends State<DriveView> {
  static const _accent = Color(0xFF0F3D3E);
  static const _base = '/api/lenderly/dialer/drives';
  static const _detail = TextStyle(fontSize: 12, color: Color(0xFF64748B));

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
  // rate_per_km + osrm_url from Symphony, fetched once.
  Map<String, dynamic>? _config;

  // The open drive survives the app being killed while Google Maps is in front.
  String get _prefsKey => 'active_drive_$_userId';

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    await _guard(() async {
      _userId = (await SharedPrefsStorageService.getUserSession())?.userId;
      if (_userId == null) throw Exception('User session missing. Please log in again.');

      final saved = (await SharedPreferences.getInstance()).getString(_prefsKey);
      if (saved != null) _applyDrive(jsonDecode(saved) as Map<String, dynamic>);

      _origin = await _currentLocation();
    });
  }

  Future<LatLng> _currentLocation() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw Exception('Turn on location (GPS) and try again.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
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
      if (response.statusCode != 200) throw Exception('Could not load drive settings (HTTP ${response.statusCode})');
      _config = (jsonDecode(response.body) as Map<String, dynamic>)['data'] as Map<String, dynamic>;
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

    final route = (json['routes'] as List<dynamic>).first as Map<String, dynamic>;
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
    _destination = LatLng((drive['dest_lat'] as num).toDouble(), (drive['dest_lng'] as num).toDouble());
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

  Future<void> _start() => _guard(() async {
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
          _snack('No connection. Drive saved on this phone and will sync automatically.');
        }
        drive['target'] = _target;
        drive['address'] = _address;
        _applyDrive(drive);
        await (await SharedPreferences.getInstance()).setString(_prefsKey, jsonEncode(drive));
        await _navigate();
      });

  Future<void> _navigate() async {
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&travelmode=driving'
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
        final meters = Geolocator.distanceBetween(here.latitude, here.longitude, _destination!.latitude, _destination!.longitude);
        if (meters > 100) {
          throw Exception('You are ${meters.round()} m from the destination. Move within 100 m and try again.');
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
        if (item.status == QueuedVisitStatus.pending) _snack('No connection. Arrival saved on this phone and will confirm automatically.');
        final target = _target;
        await _clear();
        _snack('Arrival confirmed. Please file the visitation form.');
        if (!mounted) return;
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => VisitationRequestView(
            borrowerId: target?['borrower_id'] as int?,
            borrowerName: target?['borrower_id'] != null ? target!['label'] as String? : null,
            loanId: target?['loan_id'] as int?,
          ),
        ));
      });

  Future<void> _pickBorrower() async {
    if (_borrowers == null) {
      await _guard(() async {
        final response = await ApiClient.get('$_base/borrowers?user_id=$_userId');
        if (response.statusCode != 200) throw Exception('Could not load your accounts (HTTP ${response.statusCode})');
        _borrowers = (jsonDecode(response.body) as Map<String, dynamic>)['data'] as List<dynamic>;
      });
    }
    final all = _borrowers;
    if (all == null || !mounted) return;

    var query = '';
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(builder: (sheet, update) {
        final rows = all
            .where((b) => '${b['name']} ${b['address']}'.toLowerCase().contains(query.toLowerCase()))
            .toList();
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(sheet).viewInsets.bottom),
          child: SizedBox(
            height: MediaQuery.of(sheet).size.height * 0.6,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search your borrowers'),
                  onChanged: (v) => update(() => query = v),
                ),
              ),
              Expanded(
                child: rows.isEmpty
                    ? const Center(child: Text('No assigned borrowers found.'))
                    : ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (_, i) => ListTile(
                          title: Text('${rows[i]['name']}'),
                          subtitle: Text('${rows[i]['address']}'),
                          trailing: rows[i]['lat'] != null ? const Icon(Icons.location_on, color: Colors.red) : null,
                          onTap: () => Navigator.of(sheet).pop(rows[i] as Map<String, dynamic>),
                        ),
                      ),
              ),
            ]),
          ),
        );
      }),
    );
    if (picked == null || !mounted) return;

    _target = {'label': picked['name'], 'borrower_id': picked['borrower_id'], 'loan_id': picked['loan_id']};
    if (picked['lat'] != null && picked['lng'] != null) {
      final point = LatLng((picked['lat'] as num).toDouble(), (picked['lng'] as num).toDouble());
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
    _snack("This address isn't on the map yet. Search nearby or tap the house.");
  }

  // shortcut: public Nominatim, search on submit only (its policy bans autocomplete); self-host or buy geocoding for heavy use.
  Future<List<dynamic>> _findPlaces(String query) async {
    if (query.trim().isEmpty) return const [];
    try {
      final response = await http.get(
        Uri.https('nominatim.openstreetmap.org', '/search', {
          'q': query, 'format': 'jsonv2', 'countrycodes': 'ph', 'limit': '6',
        }),
        headers: {'User-Agent': 'lenderly_dialer'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) return jsonDecode(response.body) as List<dynamic>;
    } catch (_) {}
    _snack('Place search failed. You can still tap the map.', isError: true);
    return const [];
  }

  Future<String?> _addressAt(LatLng point) async {
    try {
      final response = await http.get(
        Uri.https('nominatim.openstreetmap.org', '/reverse', {
          'lat': '${point.latitude}', 'lon': '${point.longitude}', 'format': 'jsonv2', 'zoom': '18',
        }),
        headers: {'User-Agent': 'lenderly_dialer'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        return (jsonDecode(response.body) as Map<String, dynamic>)['display_name'] as String?;
      }
    } catch (_) {}
    return null;
  }

  LatLng _placePoint(dynamic place) => LatLng(double.parse(place['lat'] as String), double.parse(place['lon'] as String));

  Future<void> _search(String query) async {
    final places = await _findPlaces(query);
    if (!mounted) return;
    if (places.isEmpty) {
      _snack('No place found. Try a nearby landmark, or tap the map.');
      return;
    }
    final picked = await showModalBottomSheet<dynamic>(
      context: context,
      builder: (sheet) => ListView(shrinkWrap: true, children: [
        for (final p in places)
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: Text('${p['display_name']}'),
            onTap: () => Navigator.of(sheet).pop(p),
          ),
      ]),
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
      });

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
      SnackBar(content: Text(msg), backgroundColor: isError ? Colors.red.shade700 : null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final origin = _origin;
    return Scaffold(
      appBar: AppBar(title: const Text('Drive'), backgroundColor: _accent, foregroundColor: Colors.white),
      body: origin == null
          ? Center(
              child: _busy
                  ? const CircularProgressIndicator()
                  : ElevatedButton(onPressed: _init, child: const Text('Retry location')),
            )
          : Column(children: [
              if (_driveRef == null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(children: [
                    Expanded(
                      child: TextField(
                        enabled: !_busy,
                        textInputAction: TextInputAction.search,
                        onSubmitted: _search,
                        decoration: const InputDecoration(
                          isDense: true,
                          prefixIcon: Icon(Icons.search),
                          hintText: 'Search a place or landmark',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: 'My borrowers',
                      style: IconButton.styleFrom(backgroundColor: _accent),
                      onPressed: _busy ? null : _pickBorrower,
                      icon: const Icon(Icons.people_alt_rounded),
                    ),
                  ]),
                ),
              if (_target != null || _destination != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      'Going to: ${_target?['label'] ?? _address ?? 'Dropped pin'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (_target != null && _address != null)
                      Text(_address!, maxLines: 2, overflow: TextOverflow.ellipsis, style: _detail),
                    if (_destination != null)
                      Text(
                        '${_destination!.latitude.toStringAsFixed(6)}, ${_destination!.longitude.toStringAsFixed(6)}',
                        style: _detail,
                      ),
                  ]),
                ),
              Expanded(child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: origin,
                initialZoom: 14,
                onTap: (_, point) => _busy ? null : _tap(point),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'lenderly_dialer',
                ),
                if (_route.isNotEmpty)
                  PolylineLayer(polylines: [Polyline(points: _route, strokeWidth: 5, color: const Color(0xFF1677FF))]),
                MarkerLayer(markers: [
                  Marker(point: origin, child: const Icon(Icons.my_location, color: Color(0xFF0F9D58), size: 28)),
                  if (_destination != null)
                    Marker(
                      point: _destination!,
                      width: 44,
                      height: 44,
                      alignment: Alignment.topCenter,
                      child: const Icon(Icons.location_on, color: Colors.red, size: 44),
                    ),
                ]),
                Align(
                  alignment: Alignment.bottomRight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 36),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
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
                            isLabelVisible: OfflineVisitQueue.instance.unsyncedCount > 0,
                            label: Text('${OfflineVisitQueue.instance.unsyncedCount}'),
                            child: const Icon(Icons.list_alt),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton.small(
                        tooltip: 'My location',
                        shape: const CircleBorder(),
                        backgroundColor: Colors.white,
                        foregroundColor: _accent,
                        onPressed: _busy ? null : _locateMe,
                        child: const Icon(Icons.my_location),
                      ),
                    ]),
                  ),
                ),
              ],
            )),
            ]),
      bottomNavigationBar: origin == null ? null : SafeArea(top: false, child: _panel()),
    );
  }

  Widget _panel() {
    final e = _estimate;
    final driving = _driveRef != null;
    final style = ElevatedButton.styleFrom(
      backgroundColor: _accent,
      foregroundColor: Colors.white,
      minimumSize: const Size.fromHeight(46),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (e == null && _destination == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Tap the map to choose where you are going.', textAlign: TextAlign.center),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _stat('Distance', e?['distance_km'] == null ? '—' : '${e!['distance_km']} km'),
                  _stat('Time', e?['duration_min'] == null ? '—' : '${e!['duration_min']} min'),
                  _stat('Gas pay', e?['gas_cost'] == null ? '—' : '₱${(e!['gas_cost'] as num).toStringAsFixed(2)}'),
                ],
              ),
            ),
            if (e == null && !driving)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Estimate unavailable (no connection). You can still start; km and pay are worked out when it syncs.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ),
            if (!driving)
              ElevatedButton.icon(
                style: style,
                onPressed: _busy ? null : _start,
                icon: const Icon(Icons.navigation_rounded),
                label: const Text('Start Driving'),
              )
            else ...[
              ElevatedButton.icon(
                style: style,
                onPressed: _busy ? null : _arrive,
                icon: const Icon(Icons.where_to_vote_rounded),
                label: const Text("I've Arrived"),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(onPressed: _navigate, child: const Text('Open Google Maps')),
                  TextButton(onPressed: _busy ? null : () => _guard(_clear), child: const Text('Choose another place')),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _stat(String label, String value) => Column(children: [
        Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
      ]);
}
