// Free weather from Open-Meteo (no key). Falls back to a temperature the user sets.
import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../store/app_store.dart';

class Day {
  final String date;
  final double max, min, rain;
  Day(this.date, this.max, this.min, this.rain);
  Map<String, dynamic> toJson() => {'date': date, 'max': max, 'min': min, 'rain': rain};
  factory Day.fromJson(Map j) => Day(j['date'] as String, (j['max'] as num).toDouble(), (j['min'] as num).toDouble(), (j['rain'] as num).toDouble());
}

class Weather {
  final double temp, rain;
  final List<Day> days;
  final String place;
  final bool live;
  Weather(this.temp, this.rain, this.days, this.place, this.live);
  Map<String, dynamic> toJson() => {'temp': temp, 'rain': rain, 'days': days.map((d) => d.toJson()).toList(), 'place': place, 'live': live};
  factory Weather.fromJson(Map j) => Weather(
    (j['temp'] as num).toDouble(),
    (j['rain'] as num).toDouble(),
    ((j['days'] as List?) ?? []).map((d) => Day.fromJson(d as Map)).toList(),
    j['place'] as String? ?? '',
    j['live'] as bool? ?? false,
  );
  Day? dayOf(String date) {
    for (final d in days) {
      if (d.date == date) return d;
    }
    return null;
  }
}

class Place {
  final double lat, lon;
  final String name;
  Place(this.lat, this.lon, this.name);
  Map<String, dynamic> toJson() => {'lat': lat, 'lon': lon, 'name': name};
  static Place? fromJson(Object? j) => j is Map ? Place((j['lat'] as num).toDouble(), (j['lon'] as num).toDouble(), j['name'] as String) : null;
}

Future<Weather> getWeather(AppStore store, {bool force = false}) async {
  final place = Place.fromJson(store.settings['place']);
  final manual = store.setting<double>('manualTemp', 28);
  if (place == null) return Weather(manual, 0.1, [], '', false);
  final key = '${place.lat.toStringAsFixed(2)},${place.lon.toStringAsFixed(2)}';
  final cache = store.settings['weatherCache'];
  if (!force && cache is Map && cache['key'] == key && DateTime.now().millisecondsSinceEpoch - (cache['at'] as num) < 3600000) {
    return Weather.fromJson(cache['w'] as Map);
  }
  try {
    final url = Uri.parse(
      'https://api.open-meteo.com/v1/forecast?latitude=${place.lat}&longitude=${place.lon}'
      '&current=temperature_2m,precipitation_probability&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max&forecast_days=7&timezone=auto',
    );
    final r = await http.get(url).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('${r.statusCode}');
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final daily = j['daily'] as Map<String, dynamic>;
    final times = (daily['time'] as List).cast<String>();
    final days = <Day>[
      for (var i = 0; i < times.length; i++)
        Day(
          times[i],
          (daily['temperature_2m_max'][i] as num).toDouble(),
          (daily['temperature_2m_min'][i] as num).toDouble(),
          ((daily['precipitation_probability_max'][i] as num?) ?? 0).toDouble() / 100,
        ),
    ];
    final cur = j['current'] as Map<String, dynamic>?;
    final w = Weather(
      (cur?['temperature_2m'] as num?)?.toDouble() ?? (days.isNotEmpty ? days.first.max : manual),
      ((cur?['precipitation_probability'] as num?)?.toDouble() ?? (days.isNotEmpty ? days.first.rain * 100 : 0)) / 100,
      days,
      place.name,
      true,
    );
    store.settings['weatherCache'] = {'at': DateTime.now().millisecondsSinceEpoch, 'key': key, 'w': w.toJson()};
    return w;
  } catch (_) {
    if (cache is Map) return Weather.fromJson(cache['w'] as Map);
    return Weather(manual, 0, [], place.name, false);
  }
}

Future<Place?> findPlace(String name) async {
  final r = await http
      .get(Uri.parse('https://geocoding-api.open-meteo.com/v1/search?name=${Uri.encodeQueryComponent(name)}&count=1'))
      .timeout(const Duration(seconds: 12));
  final j = jsonDecode(r.body) as Map<String, dynamic>;
  final res = j['results'] as List?;
  if (res == null || res.isEmpty) return null;
  final p = res.first as Map;
  return Place((p['latitude'] as num).toDouble(), (p['longitude'] as num).toDouble(), p['name'] as String);
}

Future<Place> placeFromDevice() async {
  if (!await Geolocator.isLocationServiceEnabled()) throw Exception('Location is off');
  var perm = await Geolocator.checkPermission();
  if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
  if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) throw Exception('Location permission denied');
  final pos = await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 10)),
  );
  return Place(pos.latitude, pos.longitude, 'Current location');
}
