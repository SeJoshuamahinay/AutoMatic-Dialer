import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../blocs/tracking/tracking_bloc.dart';
import '../../blocs/tracking/tracking_state.dart';

/// Short drops happen during normal reconnects (socket backoff, switching
/// Wi-Fi to mobile data). Only warn once the problem has lasted this long.
const _showAfter = Duration(seconds: 10);

/// Once shown, the card stays this long, fades away, and comes back after
/// [_returnAfter] if the problem is still there.
const _visibleFor = Duration(seconds: 2);
const _returnAfter = Duration(seconds: 30);

enum _Warning { none, noInternet, noRealtimeServer }

/// Pops a persistent warning card over the whole app while the phone has no
/// internet, or has internet but is not connected to the realtime (Reverb)
/// server. It fades away after 2 s and returns every 30 s while the problem
/// lasts, and is gone for good once the connection is back. It does not block
/// the screen, so calls can still be made.
class ConnectionWarningOverlay extends StatefulWidget {
  final Widget child;

  const ConnectionWarningOverlay({super.key, required this.child});

  @override
  State<ConnectionWarningOverlay> createState() => _ConnectionWarningOverlayState();
}

class _ConnectionWarningOverlayState extends State<ConnectionWarningOverlay> {
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  bool _hasNetwork = true;
  bool _socketDown = false;
  Timer? _debounce;
  Timer? _cycle; // hides the card after 2 s, then brings it back after 30 s
  bool _visible = false;
  _Warning _shown = _Warning.none;
  // Keeps the card's text while it slides out after the warning clears.
  _Warning _lastShown = _Warning.none;

  @override
  void initState() {
    super.initState();
    Connectivity().checkConnectivity().then(_onConnectivity);
    _connectivitySub = Connectivity().onConnectivityChanged.listen(_onConnectivity);
    _socketDown = _isSocketDown(context.read<TrackingBloc>().state);
    _evaluate();
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    _debounce?.cancel();
    _cycle?.cancel();
    super.dispose();
  }

  void _onConnectivity(List<ConnectivityResult> results) {
    _hasNetwork = results.any((r) => r != ConnectivityResult.none);
    _evaluate();
  }

  /// The socket only matters while tracking runs (logged in). Permission
  /// errors and logged-out states are not a server problem.
  bool _isSocketDown(TrackingState state) {
    // Live tracking off: the realtime link is only for Locate now, so a drop is not worth a warning.
    if (state is TrackingActive) return state.liveEnabled && !state.socketConnected;
    if (state is TrackingStarting) return true;
    return false;
  }

  _Warning get _current {
    if (!_hasNetwork) return _Warning.noInternet;
    if (_socketDown) return _Warning.noRealtimeServer;
    return _Warning.none;
  }

  void _evaluate() {
    if (!mounted) return;
    final current = _current;

    if (current == _Warning.none) {
      _debounce?.cancel();
      _debounce = null;
      _cycle?.cancel();
      _cycle = null;
      if (_shown != _Warning.none || _visible) {
        setState(() {
          _shown = _Warning.none;
          _visible = false;
        });
      }
      return;
    }

    // A different problem than the one shown: show the new one straight away.
    if (_shown != _Warning.none) {
      if (_shown != current) {
        setState(() => _shown = current);
        _popUp();
      }
      return;
    }

    _debounce ??= Timer(_showAfter, () {
      _debounce = null;
      if (!mounted || _current == _Warning.none) return;
      setState(() => _shown = _current);
      _popUp();
    });
  }

  /// Show the card for [_visibleFor], fade it away, then bring it back after
  /// [_returnAfter] for as long as the problem lasts.
  void _popUp() {
    _cycle?.cancel();
    setState(() => _visible = true);
    _cycle = Timer(_visibleFor, () {
      if (!mounted) return;
      setState(() => _visible = false);
      _cycle = Timer(_returnAfter, () {
        if (mounted && _current != _Warning.none) _popUp();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_shown != _Warning.none) _lastShown = _shown;
    return BlocListener<TrackingBloc, TrackingState>(
      listener: (context, state) {
        _socketDown = _isSocketDown(state);
        _evaluate();
      },
      child: Stack(
        children: [
          widget.child,
          // Always in the tree (parked off-screen) so the first warning also animates in.
          Positioned(
            right: 12,
            width: MediaQuery.sizeOf(context).width / 2,
            top: MediaQuery.of(context).padding.top + 6,
            // Slides in from the right edge; 1.2 widths parks it fully off-screen.
            child: IgnorePointer(
              ignoring: !_visible,
              child: AnimatedOpacity(
                opacity: _visible ? 1 : 0,
                duration: const Duration(milliseconds: 400),
                child: AnimatedSlide(
                  offset: _visible ? Offset.zero : const Offset(1.2, 0),
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.easeOutCubic,
                  child: _WarningCard(warning: _lastShown),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WarningCard extends StatelessWidget {
  final _Warning warning;

  const _WarningCard({required this.warning});

  @override
  Widget build(BuildContext context) {
    final noInternet = warning == _Warning.noInternet;
    final color = noInternet ? Colors.red.shade700 : Colors.orange.shade800;

    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(10),
      color: color,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(
              noInternet ? Icons.wifi_off : Icons.cloud_off,
              color: Colors.white,
              size: 18,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                noInternet
                    ? 'No internet. Data will sync when back online.'
                    : 'Server disconnected. Reconnecting…',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
