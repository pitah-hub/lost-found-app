import 'dart:math';

class ObfuscatedLocation {
  const ObfuscatedLocation({
    required this.latitude,
    required this.longitude,
    required this.radiusMeters,
  });

  final double latitude;
  final double longitude;
  final double radiusMeters;
}

class LocationPrivacyService {
  static const _base32 = '0123456789bcdefghjkmnpqrstuvwxyz';

  String encodeGeoHash({
    required double latitude,
    required double longitude,
    int precision = 9,
  }) {
    var isEven = true;
    var bit = 0;
    var ch = 0;
    var geohash = '';

    var latMin = -90.0;
    var latMax = 90.0;
    var lonMin = -180.0;
    var lonMax = 180.0;

    while (geohash.length < precision) {
      if (isEven) {
        final lonMid = (lonMin + lonMax) / 2;
        if (longitude > lonMid) {
          ch |= 1 << (4 - bit);
          lonMin = lonMid;
        } else {
          lonMax = lonMid;
        }
      } else {
        final latMid = (latMin + latMax) / 2;
        if (latitude > latMid) {
          ch |= 1 << (4 - bit);
          latMin = latMid;
        } else {
          latMax = latMid;
        }
      }

      isEven = !isEven;
      if (bit < 4) {
        bit++;
      } else {
        geohash += _base32[ch];
        bit = 0;
        ch = 0;
      }
    }
    return geohash;
  }

  ObfuscatedLocation buildPublicCircle({
    required double latitude,
    required double longitude,
    required String itemId,
  }) {
    final seed = itemId.codeUnits.fold<int>(0, (acc, c) => acc + c);
    final rng = Random(seed);
    final radiusMeters = 300 + rng.nextInt(201); // 300-500m
    final bearing = rng.nextDouble() * 2 * pi;
    final offsetDistance = 120 + rng.nextDouble() * 180; // 120-300m from exact

    final latRad = latitude * pi / 180;
    final dLat = (offsetDistance * cos(bearing)) / 111320.0;
    final dLon = (offsetDistance * sin(bearing)) / (111320.0 * cos(latRad).abs().clamp(0.2, 1.0));

    return ObfuscatedLocation(
      latitude: latitude + dLat,
      longitude: longitude + dLon,
      radiusMeters: radiusMeters.toDouble(),
    );
  }
}
