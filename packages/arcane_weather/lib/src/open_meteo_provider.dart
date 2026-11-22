import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'weather_models.dart';
import 'weather_provider.dart';

class OpenMeteoProvider implements WeatherProvider {
  OpenMeteoProvider({
    http.Client? client,
    Duration requestTimeout = const Duration(seconds: 15),
  })  : _client = client,
        _ownsClient = client == null,
        _requestTimeout = requestTimeout;

  http.Client? _client;
  final bool _ownsClient;
  final Duration _requestTimeout;

  http.Client get _http => _client ??= http.Client();

  @override
  Future<WeatherForecast> fetch({
    required double latitude,
    required double longitude,
    WeatherUnits units = WeatherUnits.metric,
    int forecastDays = 7,
    String timezone = 'auto',
  }) async {
    final days = forecastDays.clamp(1, 16);
    final parameters = <String, String>{
      'latitude': '$latitude',
      'longitude': '$longitude',
      'current': 'temperature_2m,relative_humidity_2m,'
          'apparent_temperature,is_day,precipitation,weather_code,'
          'cloud_cover,pressure_msl,wind_speed_10m,wind_direction_10m',
      'hourly': 'temperature_2m,precipitation_probability,'
          'weather_code,wind_speed_10m',
      'daily': 'weather_code,temperature_2m_max,temperature_2m_min,'
          'sunrise,sunset,precipitation_sum,wind_speed_10m_max',
      'timezone': timezone,
      'forecast_days': '$days',
      if (units == WeatherUnits.imperial) ...{
        'temperature_unit': 'fahrenheit',
        'wind_speed_unit': 'mph',
        'precipitation_unit': 'inch',
      },
    };
    final json = await _getJson(
      Uri.https('api.open-meteo.com', '/v1/forecast', parameters),
    );
    final current = _map(json['current']);
    final hourly = _map(json['hourly']);
    final daily = _map(json['daily']);
    return WeatherForecast(
      latitude: _double(json['latitude']),
      longitude: _double(json['longitude']),
      timezone: _string(json['timezone']),
      timezoneAbbreviation: _string(json['timezone_abbreviation']),
      utcOffsetSeconds: _intOrNull(json['utc_offset_seconds']),
      current: WeatherCurrent(
        time: _date(current['time']),
        temperature: _double(current['temperature_2m']),
        apparentTemperature: _double(current['apparent_temperature']),
        humidity: _int(current['relative_humidity_2m']),
        precipitation: _double(current['precipitation']),
        condition: WeatherCondition.fromCode(
          _intOrNull(current['weather_code']),
        ),
        cloudCover: _int(current['cloud_cover']),
        pressure: _double(current['pressure_msl']),
        windSpeed: _double(current['wind_speed_10m']),
        windDirection: _int(current['wind_direction_10m']),
        isDay: _int(current['is_day']) != 0,
      ),
      hourly: _parseHourly(hourly),
      daily: _parseDaily(daily),
      fetchedAt: DateTime.now(),
    );
  }

  List<WeatherHourlyPoint> _parseHourly(Map<String, dynamic> json) {
    final times = _list(json['time']);
    final temperatures = _list(json['temperature_2m']);
    final probabilities = _list(json['precipitation_probability']);
    final codes = _list(json['weather_code']);
    final windSpeeds = _list(json['wind_speed_10m']);
    final result = <WeatherHourlyPoint>[];
    for (var index = 0; index < times.length; index++) {
      result.add(
        WeatherHourlyPoint(
          time: _date(_at(times, index)),
          temperature: _double(_at(temperatures, index)),
          precipitationProbability: _int(_at(probabilities, index)),
          condition: WeatherCondition.fromCode(
            _intOrNull(_at(codes, index)),
          ),
          windSpeed: _double(_at(windSpeeds, index)),
        ),
      );
    }
    return List.unmodifiable(result);
  }

  List<WeatherDailyPoint> _parseDaily(Map<String, dynamic> json) {
    final times = _list(json['time']);
    final codes = _list(json['weather_code']);
    final maxima = _list(json['temperature_2m_max']);
    final minima = _list(json['temperature_2m_min']);
    final precipitation = _list(json['precipitation_sum']);
    final sunrises = _list(json['sunrise']);
    final sunsets = _list(json['sunset']);
    final windSpeeds = _list(json['wind_speed_10m_max']);
    final result = <WeatherDailyPoint>[];
    for (var index = 0; index < times.length; index++) {
      result.add(
        WeatherDailyPoint(
          date: _date(_at(times, index)),
          condition: WeatherCondition.fromCode(
            _intOrNull(_at(codes, index)),
          ),
          temperatureMax: _double(_at(maxima, index)),
          temperatureMin: _double(_at(minima, index)),
          precipitationSum: _double(_at(precipitation, index)),
          sunrise: _date(_at(sunrises, index)),
          sunset: _date(_at(sunsets, index)),
          windSpeedMax: _double(_at(windSpeeds, index)),
        ),
      );
    }
    return List.unmodifiable(result);
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    try {
      final response = await _http.get(
        uri,
        headers: const {'accept': 'application/json'},
      ).timeout(_requestTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw WeatherHttpException(
          'HTTP request failed',
          statusCode: response.statusCode,
          uri: uri,
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        throw WeatherFormatException('Invalid JSON response', uri: uri);
      }
      return Map<String, dynamic>.from(decoded);
    } on WeatherException {
      rethrow;
    } on TimeoutException catch (error) {
      throw WeatherTimeoutException(
        'Request timed out after ${_requestTimeout.inSeconds}s',
        uri: uri,
        cause: error,
      );
    } on SocketException catch (error) {
      throw WeatherNetworkException(error.message, uri: uri, cause: error);
    } on http.ClientException catch (error) {
      throw WeatherNetworkException(error.message, uri: uri, cause: error);
    } on FormatException catch (error) {
      throw WeatherFormatException(
        'Invalid JSON: ${error.message}',
        uri: uri,
        cause: error,
      );
    }
  }

  @override
  void close() {
    if (_ownsClient) _client?.close();
  }
}

class OpenMeteoGeocodingProvider implements GeocodingProvider {
  OpenMeteoGeocodingProvider({
    http.Client? client,
    Duration requestTimeout = const Duration(seconds: 15),
  })  : _client = client,
        _ownsClient = client == null,
        _requestTimeout = requestTimeout;

  http.Client? _client;
  final bool _ownsClient;
  final Duration _requestTimeout;

  http.Client get _http => _client ??= http.Client();

  @override
  Future<List<WeatherLocation>> search(
    String query, {
    int count = 5,
    String language = 'en',
  }) async {
    final json = await _getJson(
      Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
        'name': query,
        'count': '${count.clamp(1, 100)}',
        'language': language,
        'format': 'json',
      }),
    );
    final results = json['results'];
    if (results is! List) return const [];
    return List.unmodifiable(
      results.whereType<Map>().map(
            (entry) => WeatherLocation.fromJson(
              Map<String, dynamic>.from(entry),
            ),
          ),
    );
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    try {
      final response = await _http.get(
        uri,
        headers: const {'accept': 'application/json'},
      ).timeout(_requestTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw WeatherHttpException(
          'HTTP request failed',
          statusCode: response.statusCode,
          uri: uri,
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        throw WeatherFormatException('Invalid JSON response', uri: uri);
      }
      return Map<String, dynamic>.from(decoded);
    } on WeatherException {
      rethrow;
    } on TimeoutException catch (error) {
      throw WeatherTimeoutException(
        'Request timed out after ${_requestTimeout.inSeconds}s',
        uri: uri,
        cause: error,
      );
    } on SocketException catch (error) {
      throw WeatherNetworkException(error.message, uri: uri, cause: error);
    } on http.ClientException catch (error) {
      throw WeatherNetworkException(error.message, uri: uri, cause: error);
    } on FormatException catch (error) {
      throw WeatherFormatException(
        'Invalid JSON: ${error.message}',
        uri: uri,
        cause: error,
      );
    }
  }

  @override
  void close() {
    if (_ownsClient) _client?.close();
  }
}

Map<String, dynamic> _map(Object? value) {
  if (value is! Map) return const {};
  return Map<String, dynamic>.from(value);
}

List<Object?> _list(Object? value) => value is List ? value : const [];

Object? _at(List<Object?> values, int index) {
  if (index < 0 || index >= values.length) return null;
  return values[index];
}

double _double(Object? value) => value is num ? value.toDouble() : 0;

int _int(Object? value) => value is num ? value.toInt() : 0;

int? _intOrNull(Object? value) => value is num ? value.toInt() : null;

String? _string(Object? value) => value is String ? value : null;

DateTime? _date(Object? value) {
  if (value is! String) return null;
  return DateTime.tryParse(value);
}
