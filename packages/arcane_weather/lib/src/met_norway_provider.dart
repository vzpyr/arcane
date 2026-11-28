import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'weather_models.dart';
import 'weather_provider.dart';

class MetNorwayProvider implements WeatherProvider {
  MetNorwayProvider({
    http.Client? client,
    Duration requestTimeout = const Duration(seconds: 15),
    String userAgent = 'arcane_weather/0.1 (https://github.com/user/arcane)',
  })  : _client = client,
        _ownsClient = client == null,
        _requestTimeout = requestTimeout,
        _userAgent = userAgent;

  http.Client? _client;
  final bool _ownsClient;
  final Duration _requestTimeout;
  final String _userAgent;

  http.Client get _http => _client ??= http.Client();

  @override
  Future<WeatherForecast> fetch({
    required double latitude,
    required double longitude,
    WeatherUnits units = WeatherUnits.metric,
    int forecastDays = 7,
    String timezone = 'auto',
  }) async {
    final uri = Uri.https(
      'api.met.no',
      '/weatherapi/locationforecast/2.0/compact',
      {
        'lat': latitude.toStringAsFixed(4),
        'lon': longitude.toStringAsFixed(4),
      },
    );
    final json = await _getJson(uri);
    return _parseForecast(
      json,
      latitude: latitude,
      longitude: longitude,
      units: units,
      forecastDays: forecastDays,
    );
  }

  WeatherForecast _parseForecast(
    Map<String, dynamic> json, {
    required double latitude,
    required double longitude,
    required WeatherUnits units,
    required int forecastDays,
  }) {
    final properties = _map(json['properties']);
    final timeseries = _list(properties['timeseries']);
    if (timeseries.isEmpty) {
      throw const WeatherFormatException('Missing timeseries data');
    }

    final hourly = <WeatherHourlyPoint>[];
    final dailyBuckets = <DateTime, List<_MetSample>>{};
    WeatherCurrent? current;

    for (var index = 0; index < timeseries.length; index++) {
      final entry = _map(timeseries[index]);
      final time = DateTime.tryParse('${entry['time'] ?? ''}')?.toLocal();
      final data = _map(entry['data']);
      final instant = _map(_map(data['instant'])['details']);
      final nextHour = _map(data['next_1_hours']);
      final nextSixHours = _map(data['next_6_hours']);
      final summary = _map(
        nextHour.isNotEmpty ? nextHour['summary'] : nextSixHours['summary'],
      );
      final details = _map(
        nextHour.isNotEmpty ? nextHour['details'] : nextSixHours['details'],
      );

      final windKilometresPerHour = _double(instant['wind_speed']) * 3.6;
      final temperature = _convertTemperature(
        _double(instant['air_temperature']),
        units,
      );
      final windSpeed = _convertWind(windKilometresPerHour, units);
      final precipitation = _double(details['precipitation_amount']);
      final symbol = '${summary['symbol_code'] ?? ''}';
      final condition = _conditionFromSymbol(symbol);
      final isDay = symbol.contains('_night')
          ? false
          : symbol.contains('_day')
              ? true
              : (time != null ? time.hour >= 6 && time.hour < 20 : true);

      if (index == 0) {
        current = WeatherCurrent(
          time: time,
          temperature: temperature,
          apparentTemperature: temperature,
          humidity: _double(instant['relative_humidity']).round(),
          precipitation: precipitation,
          condition: condition,
          cloudCover: _double(instant['cloud_area_fraction']).round(),
          pressure: _double(instant['air_pressure_at_sea_level']),
          windSpeed: windSpeed,
          windDirection: _double(instant['wind_from_direction']).round(),
          isDay: isDay,
        );
      }

      if (time != null) {
        if (hourly.length < 48) {
          hourly.add(
            WeatherHourlyPoint(
              time: time,
              temperature: temperature,
              precipitationProbability: precipitation > 0 ? 70 : 0,
              condition: condition,
              windSpeed: windSpeed,
            ),
          );
        }
        final day = DateTime(time.year, time.month, time.day);
        dailyBuckets.putIfAbsent(day, () => []).add(
              _MetSample(
                hour: time.hour,
                temperature: temperature,
                windSpeed: windSpeed,
                precipitation: precipitation,
                condition: condition,
              ),
            );
      }
    }

    final days = dailyBuckets.keys.toList()..sort();
    final daily = <WeatherDailyPoint>[];
    for (final day in days.take(forecastDays)) {
      final samples = dailyBuckets[day]!;
      var minimum = samples.first.temperature;
      var maximum = samples.first.temperature;
      var maximumWind = samples.first.windSpeed;
      var precipitation = 0.0;
      var chosen = samples.first;
      var bestHourDelta = (chosen.hour - 12).abs();
      for (final sample in samples) {
        if (sample.temperature < minimum) minimum = sample.temperature;
        if (sample.temperature > maximum) maximum = sample.temperature;
        if (sample.windSpeed > maximumWind) maximumWind = sample.windSpeed;
        precipitation += sample.precipitation;
        final delta = (sample.hour - 12).abs();
        if (delta < bestHourDelta) {
          bestHourDelta = delta;
          chosen = sample;
        }
      }
      daily.add(
        WeatherDailyPoint(
          date: day,
          condition: chosen.condition,
          temperatureMax: maximum,
          temperatureMin: minimum,
          precipitationSum: precipitation,
          sunrise: null,
          sunset: null,
          windSpeedMax: maximumWind,
        ),
      );
    }

    return WeatherForecast(
      latitude: latitude,
      longitude: longitude,
      timezone: null,
      timezoneAbbreviation: null,
      utcOffsetSeconds: null,
      current: current!,
      hourly: List.unmodifiable(hourly),
      daily: List.unmodifiable(daily),
      fetchedAt: DateTime.now(),
    );
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    try {
      final response = await _http.get(
        uri,
        headers: {
          'accept': 'application/json',
          'user-agent': _userAgent,
        },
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

  double _convertTemperature(double celsius, WeatherUnits units) {
    if (units == WeatherUnits.imperial) {
      return celsius * 9.0 / 5.0 + 32.0;
    }
    return celsius;
  }

  double _convertWind(double kilometresPerHour, WeatherUnits units) {
    if (units == WeatherUnits.imperial) {
      return kilometresPerHour * 0.621371;
    }
    return kilometresPerHour;
  }

  WeatherCondition _conditionFromSymbol(String symbol) {
    final base = symbol.split('_').first;
    return switch (base) {
      'clearsky' => WeatherCondition.fromCode(0),
      'fair' => WeatherCondition.fromCode(1),
      'partlycloudy' => WeatherCondition.fromCode(2),
      'cloudy' => WeatherCondition.fromCode(3),
      'fog' => WeatherCondition.fromCode(45),
      'lightrain' || 'lightrainshowers' => WeatherCondition.fromCode(51),
      'rain' ||
      'rainshowers' ||
      'heavyrain' ||
      'heavyrainshowers' =>
        WeatherCondition.fromCode(61),
      'sleet' ||
      'lightsleet' ||
      'heavysleet' ||
      'sleetshowers' ||
      'lightsleetshowers' ||
      'heavysleetshowers' =>
        WeatherCondition.fromCode(66),
      'snow' ||
      'lightsnow' ||
      'heavysnow' ||
      'snowshowers' ||
      'lightsnowshowers' ||
      'heavysnowshowers' =>
        WeatherCondition.fromCode(71),
      _ when base.contains('thunder') => WeatherCondition.fromCode(95),
      _ => WeatherCondition.fromCode(-1),
    };
  }

  @override
  void close() {
    if (_ownsClient) _client?.close();
  }
}

class _MetSample {
  const _MetSample({
    required this.hour,
    required this.temperature,
    required this.windSpeed,
    required this.precipitation,
    required this.condition,
  });

  final int hour;
  final double temperature;
  final double windSpeed;
  final double precipitation;
  final WeatherCondition condition;
}

Map<String, dynamic> _map(Object? value) {
  if (value is! Map) return const {};
  return Map<String, dynamic>.from(value);
}

List<Object?> _list(Object? value) => value is List ? value : const [];

double _double(Object? value) => value is num ? value.toDouble() : 0.0;
