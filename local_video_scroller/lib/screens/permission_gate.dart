import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

/// Shows [child] once the app may read videos, and asks for access until then.
class PermissionGate extends StatefulWidget {
  final Widget child;
  const PermissionGate({super.key, required this.child});

  @override
  State<PermissionGate> createState() => _PermissionGateState();
}

class _PermissionGateState extends State<PermissionGate>
    with WidgetsBindingObserver {
  bool _hasPermission = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _requestPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The user may have granted access in system settings. Only check here:
    // requesting again would re-prompt as soon as the system dialog closes.
    if (state == AppLifecycleState.resumed && !_hasPermission) {
      _checkPermission();
    }
  }

  bool _allows(PermissionStatus status) =>
      status.isGranted || status.isLimited;

  Future<void> _checkPermission() async {
    if (_allows(await Permission.videos.status) ||
        _allows(await Permission.storage.status)) {
      _grant();
    }
  }

  Future<void> _requestPermission() async {
    var status = await Permission.videos.request();
    if (status.isDenied) {
      // Android <=12 maps videos to storage; try legacy storage next.
      status = await Permission.storage.request();
    }
    if (_allows(status)) {
      _grant();
    } else if (status.isPermanentlyDenied && mounted) {
      _showPermissionDeniedDialog();
    }
  }

  void _grant() {
    if (mounted) setState(() => _hasPermission = true);
  }

  void _showPermissionDeniedDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Permission Required'),
        content: const Text(
          'This app needs access to your videos to function. Please grant the permission in settings.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              openAppSettings();
            },
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_hasPermission) return widget.child;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.folder_off, size: 100, color: Colors.grey),
            const SizedBox(height: 16),
            const Text(
              'Storage Permission Required',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: _requestPermission,
              child: const Text('Grant Permission'),
            ),
          ],
        ),
      ),
    );
  }
}
