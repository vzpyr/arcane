enum WeatherUnits { metric, imperial }

class WeatherLocation {
  final String name;
  final double latitude;
  final double longitude;
  final String? country;
  final String? admin1;
  final String? timezone;
  final int? population;

  const WeatherLocation({
    required this.name,
    required this.latitude,
    required this.longitude,
    this.country,
    this.admin1,
    this.timezone,
    this.population,
  });

  factory WeatherLocation.fromJson(Map<String, dynamic> json) {
    return WeatherLocation(
      name: json['name'] as String? ?? '',
      latitude: (json['latitude'] as num?)?.toDouble() ?? 0,
      longitude: (json['longitude'] as num?)?.toDouble() ?? 0,
      country: json['country'] as String?,
      admin1: json['admin1'] as String?,
      timezone: json['timezone'] as String?,
      population: (json['population'] as num?)?.toInt(),
    );
  }

  Map<String, Object?> toJson() {
    return {
      'name': name,
      'latitude': latitude,
      'longitude': longitude,
      'country': country,
      'admin1': admin1,
      'timezone': timezone,
      'population': population,
    };
  }

  String get displayName {
    final parts = <String>[
      if (name.isNotEmpty) name,
      if (admin1 != null && admin1!.isNotEmpty) admin1!,
      if (country != null && country!.isNotEmpty) country!,
    ];
    return parts.join(', ');
  }
}

class WeatherCondition {
  final int code;
  final String id;
  final String label;
  final String iconName;

  const WeatherCondition({
    required this.code,
    required this.id,
    required this.label,
    required this.iconName,
  });

  factory WeatherCondition.fromCode(int? code) {
    return switch (code) {
      0 => const WeatherCondition(
          code: 0,
          id: 'clear',
          label: 'Clear sky',
          iconName: 'weather-clear-symbolic',
        ),
      1 => const WeatherCondition(
          code: 1,
          id: 'mainlyClear',
          label: 'Mainly clear',
          iconName: 'weather-few-clouds-symbolic',
        ),
      2 => const WeatherCondition(
          code: 2,
          id: 'partlyCloudy',
          label: 'Partly cloudy',
          iconName: 'weather-few-clouds-symbolic',
        ),
      3 => const WeatherCondition(
          code: 3,
          id: 'overcast',
          label: 'Overcast',
          iconName: 'weather-overcast-symbolic',
        ),
      45 || 48 => const WeatherCondition(
          code: 45,
          id: 'fog',
          label: 'Fog',
          iconName: 'weather-fog-symbolic',
        ),
      51 || 53 || 55 => const WeatherCondition(
          code: 51,
          id: 'drizzle',
          label: 'Drizzle',
          iconName: 'weather-showers-symbolic',
        ),
      56 || 57 => const WeatherCondition(
          code: 56,
          id: 'freezingDrizzle',
          label: 'Freezing drizzle',
          iconName: 'weather-freezing-rain-symbolic',
        ),
      61 || 63 || 65 => const WeatherCondition(
          code: 61,
          id: 'rain',
          label: 'Rain',
          iconName: 'weather-rain-symbolic',
        ),
      66 || 67 => const WeatherCondition(
          code: 66,
          id: 'freezingRain',
          label: 'Freezing rain',
          iconName: 'weather-freezing-rain-symbolic',
        ),
      71 || 73 || 75 || 77 => const WeatherCondition(
          code: 71,
          id: 'snow',
          label: 'Snow',
          iconName: 'weather-snow-symbolic',
        ),
      80 || 81 || 82 => const WeatherCondition(
          code: 80,
          id: 'rainShowers',
          label: 'Rain showers',
          iconName: 'weather-showers-symbolic',
        ),
      85 || 86 => const WeatherCondition(
          code: 85,
          id: 'snowShowers',
          label: 'Snow showers',
          iconName: 'weather-snow-symbolic',
        ),
      95 => const WeatherCondition(
          code: 95,
          id: 'thunderstorm',
          label: 'Thunderstorm',
          iconName: 'weather-storm-symbolic',
        ),
      96 || 99 => const WeatherCondition(
          code: 96,
          id: 'thunderstormHail',
          label: 'Thunderstorm with hail',
          iconName: 'weather-storm-symbolic',
        ),
      _ => const WeatherCondition(
          code: -1,
          id: 'unknown',
          label: 'Unknown',
          iconName: 'weather-none-available-symbolic',
        ),
    };
  }
}

class WeatherCurrent {
  final DateTime? time;
  final double temperature;
  final double apparentTemperature;
  final int humidity;
  final double precipitation;
  final WeatherCondition condition;
  final int cloudCover;
  final double pressure;
  final double windSpeed;
  final int windDirection;
  final bool isDay;

  const WeatherCurrent({
    required this.time,
    required this.temperature,
    required this.apparentTemperature,
    required this.humidity,
    required this.precipitation,
    required this.condition,
    required this.cloudCover,
    required this.pressure,
    required this.windSpeed,
    required this.windDirection,
    required this.isDay,
  });
}

class WeatherHourlyPoint {
  final DateTime? time;
  final double temperature;
  final int precipitationProbability;
  final WeatherCondition condition;
  final double windSpeed;

  const WeatherHourlyPoint({
    required this.time,
    required this.temperature,
    required this.precipitationProbability,
    required this.condition,
    required this.windSpeed,
  });
}

class WeatherDailyPoint {
  final DateTime? date;
  final WeatherCondition condition;
  final double temperatureMax;
  final double temperatureMin;
  final double precipitationSum;
  final DateTime? sunrise;
  final DateTime? sunset;
  final double windSpeedMax;

  const WeatherDailyPoint({
    required this.date,
    required this.condition,
    required this.temperatureMax,
    required this.temperatureMin,
    required this.precipitationSum,
    required this.sunrise,
    required this.sunset,
    required this.windSpeedMax,
  });
}

class WeatherForecast {
  final double latitude;
  final double longitude;
  final String? timezone;
  final String? timezoneAbbreviation;
  final int? utcOffsetSeconds;
  final WeatherCurrent current;
  final List<WeatherHourlyPoint> hourly;
  final List<WeatherDailyPoint> daily;
  final DateTime fetchedAt;

  const WeatherForecast({
    required this.latitude,
    required this.longitude,
    required this.timezone,
    required this.timezoneAbbreviation,
    required this.utcOffsetSeconds,
    required this.current,
    required this.hourly,
    required this.daily,
    required this.fetchedAt,
  });
}

class WeatherException implements Exception {
  final String message;
  final int? statusCode;
  final Uri? uri;
  final Object? cause;

  const WeatherException(
    this.message, {
    this.statusCode,
    this.uri,
    this.cause,
  });

  @override
  String toString() {
    final status = statusCode == null ? '' : ' ($statusCode)';
    final target = uri == null ? '' : ' at $uri';
    final detail = cause == null ? '' : ' ($cause)';
    return 'WeatherException$status: $message$target$detail';
  }
}

class WeatherTimeoutException extends WeatherException {
  const WeatherTimeoutException(
    String message, {
    int? statusCode,
    Uri? uri,
    Object? cause,
  }) : super(message, statusCode: statusCode, uri: uri, cause: cause);
}

class WeatherNetworkException extends WeatherException {
  const WeatherNetworkException(
    String message, {
    int? statusCode,
    Uri? uri,
    Object? cause,
  }) : super(message, statusCode: statusCode, uri: uri, cause: cause);
}

class WeatherHttpException extends WeatherException {
  const WeatherHttpException(
    String message, {
    int? statusCode,
    Uri? uri,
    Object? cause,
  }) : super(message, statusCode: statusCode, uri: uri, cause: cause);
}

class WeatherFormatException extends WeatherException {
  const WeatherFormatException(
    String message, {
    int? statusCode,
    Uri? uri,
    Object? cause,
  }) : super(message, statusCode: statusCode, uri: uri, cause: cause);
}
