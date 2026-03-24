import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';

class DeviceIdentityService {
  DeviceIdentityService(this._deviceInfo);

  final DeviceInfoPlugin _deviceInfo;

  Future<String> getDeviceId() async {
    if (kIsWeb) return 'web';
    try {
      final android = await _deviceInfo.androidInfo;
      if (android.id.isNotEmpty) return android.id;
      return android.model;
    } catch (_) {
      return 'unknown-device';
    }
  }
}
