/// Sample ward boundaries/centers for demo (LABELLED SAMPLE DATA).
/// Real ward GeoJSON/polygons should replace this.
library;

class Ward {
  const Ward({
    required this.id,
    required this.name,
    required this.minLat,
    required this.maxLat,
    required this.minLon,
    required this.maxLon,
  });

  final String id;
  final String name;
  final double minLat;
  final double maxLat;
  final double minLon;
  final double maxLon;

  bool contains(double lat, double lon) {
    return lat >= minLat && lat <= maxLat && lon >= minLon && lon <= maxLon;
  }
}

/// SAMPLE DATA (not real ward boundaries).
const List<Ward> kSampleWards = [
  Ward(id: 'W1', name: 'Ward 1 - Indiranagar (sample)', minLat: 12.960, maxLat: 12.985, minLon: 77.630, maxLon: 77.660),
  Ward(id: 'W2', name: 'Ward 2 - Koramangala (sample)', minLat: 12.925, maxLat: 12.950, minLon: 77.610, maxLon: 77.645),
  Ward(id: 'W3', name: 'Ward 3 - Jayanagar (sample)', minLat: 12.915, maxLat: 12.940, minLon: 77.575, maxLon: 77.605),
  Ward(id: 'W4', name: 'Ward 4 - Yelahanka (sample)', minLat: 13.090, maxLat: 13.120, minLon: 77.580, maxLon: 77.610),
];

String wardForLocation(double lat, double lon) {
  for (final w in kSampleWards) {
    if (w.contains(lat, lon)) return w.name;
  }
  return 'Outside sample wards';
}
