import 'open_meteo_provider.dart';
import 'weather_models.dart';

abstract interface class WeatherProvider {
  Future<WeatherForecast> fetch({
    required double latitude,
    required double longitude,
    WeatherUnits units = WeatherUnits.metric,
    int forecastDays = 7,
    String timezone = 'auto',
  });

  void close();
}

abstract interface class GeocodingProvider {
  Future<List<WeatherLocation>> search(
    String query, {
    int count = 5,
    String language = 'en',
  });

  void close();
}

class _CachedForecast {
  final WeatherForecast forecast;
  final DateTime cachedAt;

  const _CachedForecast({required this.forecast, required this.cachedAt});
}

class WeatherService {
  WeatherService({
    WeatherProvider? provider,
    GeocodingProvider? geocodingProvider,
    WeatherUnits units = WeatherUnits.metric,
    Duration cacheDuration = const Duration(minutes: 10),
  })  : _provider = provider ?? OpenMeteoProvider(),
        _geocodingProvider = geocodingProvider ?? OpenMeteoGeocodingProvider(),
        _units = units,
        _cacheDuration = cacheDuration;

  final WeatherProvider _provider;
  final GeocodingProvider _geocodingProvider;
  final WeatherUnits _units;
  final Duration _cacheDuration;
  final Map<String, _CachedForecast> _cache = {};
  bool _disposed = false;

  WeatherUnits get units => _units;

  Duration get cacheDuration => _cacheDuration;

  bool get isDisposed => _disposed;

  Future<WeatherForecast> fetch({
    required WeatherLocation location,
    int forecastDays = 7,
    bool forceRefresh = false,
  }) async {
    if (_disposed) {
      throw const WeatherException('Weather service is disposed');
    }
    final key = '${location.latitude},${location.longitude},'
        '${_units.name},$forecastDays';
    final cached = _cache[key];
    if (!forceRefresh && cached != null && _isFresh(cached)) {
      return cached.forecast;
    }
    _prune();
    final forecast = await _provider.fetch(
      latitude: location.latitude,
      longitude: location.longitude,
      units: _units,
      forecastDays: forecastDays,
    );
    _cache[key] = _CachedForecast(
      forecast: forecast,
      cachedAt: DateTime.now(),
    );
    return forecast;
  }

  Future<WeatherForecast> fetchCoordinates({
    required double latitude,
    required double longitude,
    String name = '',
    int forecastDays = 7,
    bool forceRefresh = false,
  }) {
    return fetch(
      location: WeatherLocation(
        name: name,
        latitude: latitude,
        longitude: longitude,
      ),
      forecastDays: forecastDays,
      forceRefresh: forceRefresh,
    );
  }

  Future<List<WeatherLocation>> searchLocations(
    String query, {
    int count = 5,
    String language = 'en',
  }) {
    if (_disposed) {
      throw const WeatherException('Weather service is disposed');
    }
    return _geocodingProvider.search(
      query,
      count: count,
      language: language,
    );
  }

  bool _isFresh(_CachedForecast cached) {
    if (_cacheDuration <= Duration.zero) return false;
    return DateTime.now().difference(cached.cachedAt) < _cacheDuration;
  }

  void _prune() {
    if (_cacheDuration <= Duration.zero) {
      _cache.clear();
      return;
    }
    _cache.removeWhere((key, value) => !_isFresh(value));
  }

  void clearCache() => _cache.clear();

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cache.clear();
    _provider.close();
    _geocodingProvider.close();
  }
}
