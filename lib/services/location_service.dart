import 'package:geolocator/geolocator.dart';

class LocationService {
  LocationService({required this.firebaseReady});
  final bool firebaseReady;

  Future<Position> getCurrentPosition() async {
    if (!firebaseReady) {
      throw Exception(
          'Firebase is not configured yet. Connect Firebase before using location attendance.');
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw Exception('Turn on location services to check in.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw Exception('Location permission is required to check in.');
    }
    return Geolocator.getCurrentPosition();
  }
}
