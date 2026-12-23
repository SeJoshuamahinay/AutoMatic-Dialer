import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lenderly_dialer/commons/reusables/toast.dart';
import '../blocs/break/break_bloc.dart';
import '../blocs/break/break_event.dart';
import '../blocs/tracking/tracking_bloc.dart';
import '../blocs/tracking/tracking_state.dart';
import '../commons/reusables/logout_dialog.dart';
import '../commons/models/auth_models.dart';
import '../commons/services/app_config.dart';
import '../commons/services/environment_config.dart';
import '../commons/services/shared_prefs_storage_service.dart';
import 'profile_view.dart';
import 'privacy_policy_view.dart';

class SettingsView extends StatefulWidget {
  const SettingsView({super.key});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  UserSession? userSession;
  String? _authToken;

  @override
  void initState() {
    super.initState();
    context.read<BreakBloc>().add(const LoadBreakHistory());
    _loadUserSession();
  }

  Future<void> _loadUserSession() async {
    try {
      final session = await SharedPrefsStorageService.getUserSession();
      final token = await SharedPrefsStorageService.getAuthToken();
      if (mounted) {
        setState(() {
          userSession = session;
          _authToken = token;
        });
      }
    } catch (e) {
      // Handle error silently for now
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Settings',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.purple,
        foregroundColor: Colors.white,
        elevation: 2,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 24),
            _buildAppInfoCard(),
          ],
        ),
      ),
    );
  }

  Widget _buildAppInfoCard() {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.settings, color: Colors.purple),
                const SizedBox(width: 8),
                const Text(
                  'App Info',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Profile link
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person),
              title: const Text('Profile'),
              subtitle: const Text('View profile and change password'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const ProfileView()),
                );
              },
            ),
            const Divider(),

            // Auth token debug
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.key, size: 14, color: Colors.grey),
                      const SizedBox(width: 6),
                      const Text(
                        'Auth Token (Debug)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.grey,
                        ),
                      ),
                      const Spacer(),
                      if (_authToken != null)
                        GestureDetector(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: _authToken!));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Token copied!'),
                                duration: Duration(seconds: 1),
                              ),
                            );
                          },
                          child: const Icon(
                            Icons.copy,
                            size: 14,
                            color: Colors.purple,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _authToken ?? 'No token found',
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: _authToken != null ? Colors.black87 : Colors.red,
                    ),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Environment
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blueGrey.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.blueGrey.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.public,
                        size: 14,
                        color: Colors.blueGrey,
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'Environment',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.blueGrey,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: EnvironmentConfig.isProduction
                              ? Colors.red.shade100
                              : (EnvironmentConfig.isLocal
                                    ? Colors.green.shade100
                                    : Colors.orange.shade100),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          EnvironmentConfig.isProduction
                              ? 'PROD'
                              : (EnvironmentConfig.isLocal ? 'LOCAL' : 'DEV'),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: EnvironmentConfig.isProduction
                                ? Colors.red.shade800
                                : (EnvironmentConfig.isLocal
                                      ? Colors.green.shade800
                                      : Colors.orange.shade800),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    EnvironmentConfig.apiBaseUrl.isEmpty
                        ? 'No API base URL loaded'
                        : EnvironmentConfig.apiBaseUrl,
                    style: const TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: Colors.black87,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Realtime / WebSocket (Reverb) endpoint
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.teal.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.teal.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: const [
                      Icon(Icons.wifi_tethering, size: 14, color: Colors.teal),
                      SizedBox(width: 6),
                      Text(
                        'Realtime (WebSocket)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.teal,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    EnvironmentConfig.reverbHost.isEmpty
                        ? 'No Reverb host loaded'
                        : '${EnvironmentConfig.reverbScheme == 'https' ? 'wss' : 'ws'}://'
                            '${EnvironmentConfig.reverbHost}:${EnvironmentConfig.reverbPort}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'key: ${EnvironmentConfig.reverbAppKey.isEmpty ? '—' : EnvironmentConfig.reverbAppKey}',
                    style: TextStyle(
                      fontSize: 10,
                      fontFamily: 'monospace',
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Version
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.purple.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.purple.shade200),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 14,
                    color: Colors.purple,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'App Version',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.purple,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'v${AppConfig.version}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Tracking is admin-controlled and always-on while logged in — the
            // card is a read-only status display, not a user toggle.
            BlocConsumer<TrackingBloc, TrackingState>(
              listener: (context, state) {
                if (state is TrackingError) {
                  toast(context, state.message, ShowToast.error);
                }
              },
              builder: (context, state) {
                final isActive = state is TrackingActive;
                final isBusy = state is TrackingStarting;
                final isError = state is TrackingError;
                final interval = state is TrackingActive ? state.intervalSeconds : null;

                String subtitle;
                Color? iconColor;
                Widget trailing;

                if (isBusy) {
                  subtitle = 'Connecting…';
                  iconColor = Colors.orange;
                  trailing = const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  );
                } else if (isActive) {
                  final wsConnected = state.socketConnected;
                  final live = state.liveEnabled;
                  final base = !live
                      ? 'Live tracking is disabled. Your location is sent only when requested'
                      : state.reporting && interval != null
                          ? 'Reporting every ${_formatInterval(interval)}'
                          : 'Waiting for working hours or admin';
                  final lastUpload = state.lastUploadAt;
                  final lastSent = lastUpload == null
                      ? ''
                      : '\nLast sent ${TimeOfDay.fromDateTime(lastUpload).format(context)}';
                  subtitle = state.error ??
                      (wsConnected
                          ? '$base • server connected$lastSent'
                          : '$base • reconnecting to server…$lastSent');
                  // Live tracking disabled is not a fault: grey "Disabled", never an orange "Offline".
                  final ok = !live || wsConnected;
                  final tone = !live ? Colors.grey : (wsConnected ? Colors.green : Colors.orange);
                  iconColor = tone;
                  trailing = Chip(
                    avatar: Icon(
                      !live ? Icons.location_disabled : (wsConnected ? Icons.cloud_done : Icons.cloud_off),
                      size: 16,
                      color: tone,
                    ),
                    label: Text(!live ? 'Disabled' : (ok ? 'Live' : 'Offline')),
                    backgroundColor: !live
                        ? const Color(0xFFEFEFEF)
                        : (wsConnected ? const Color(0xFFE6F4EA) : const Color(0xFFFDF0E3)),
                    labelStyle: TextStyle(
                      color: tone,
                      fontWeight: FontWeight.w600,
                    ),
                    visualDensity: VisualDensity.compact,
                  );
                } else if (isError) {
                  subtitle = state.message;
                  iconColor = Colors.red;
                  trailing = const Icon(Icons.error_outline, color: Colors.red);
                } else {
                  subtitle = 'Not connected';
                  iconColor = Colors.grey;
                  trailing = const Icon(Icons.location_off, color: Colors.grey);
                }

                return ListTile(
                  leading: Icon(Icons.location_on, color: iconColor),
                  title: const Text('Location Tracking'),
                  subtitle: Text(subtitle),
                  trailing: trailing,
                );
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.help),
              title: const Text('Help & Support'),
              subtitle: const Text('Get help and contact support'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                // Navigate to help
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.info),
              title: const Text('About'),
              subtitle: Text(
                'v${AppConfig.version} — App version and information',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                _showAboutDialog();
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.privacy_tip),
              title: const Text('Privacy Policy'),
              subtitle: const Text('How we collect and use your data'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const PrivacyPolicyView(),
                  ),
                );
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.red),
              title: const Text('Logout', style: TextStyle(color: Colors.red)),
              subtitle: const Text('Sign out of your account'),
              trailing: const Icon(Icons.chevron_right, color: Colors.red),
              onTap: () => showLogoutDialog(context),
            ),
          ],
        ),
      ),
    );
  }

  void _showAboutDialog() {
    showAboutDialog(
      context: context,
      applicationName: 'Lenderly Dialer',
      applicationVersion: AppConfig.version,
      applicationIcon: const Icon(Icons.phone, size: 48, color: Colors.purple),
      children: const [
        Text('A professional dialer app for loan collection teams.'),
        SizedBox(height: 8),
        Text('Features:'),
        Text('• Multi-bucket dialing system'),
        Text('• Break time tracking'),
        Text('• Call analytics and reporting'),
        Text('• Status tracking and notes'),
      ],
    );
  }

  String _formatInterval(int seconds) {
    if (seconds % 60 == 0 && seconds >= 60) {
      return '${seconds ~/ 60} min';
    }
    return '$seconds sec';
  }
}
