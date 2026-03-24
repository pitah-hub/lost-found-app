import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

class ItemMapPage extends StatelessWidget {
  final double? lat;
  final double? lng;
  final String title;

  const ItemMapPage({super.key, this.lat, this.lng, required this.title});

  @override
  Widget build(BuildContext context) {
    // FIX: Prevents crash if coordinates are null
    if (lat == null || lng == null) {
      return Scaffold(body: Center(child: Text("Location not available for $title")));
    }

    final pos = LatLng(lat!, lng!);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: GoogleMap(
        initialCameraPosition: CameraPosition(target: pos, zoom: 15),
        markers: {Marker(markerId: const MarkerId('1'), position: pos)},
      ),
    );
  }
}