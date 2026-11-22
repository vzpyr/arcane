# arcane_weather

Provider-agnostic weather forecasts for Arcane shells.

This package is separate from `arcane_services` because weather is an HTTP provider choice, not a desktop system service. It ships with Open-Meteo as the default provider and keeps the API behind interfaces so a shell can swap providers.

## What it provides

- `WeatherProvider` interface
- `GeocodingProvider` interface
- Open-Meteo forecast provider
- Open-Meteo geocoding provider
- Current conditions, hourly forecast, and daily forecast
- Metric and imperial units
- In-memory forecast cache
- WMO weather code mapping with labels and freedesktop icon names

## Example

```dart
import 'package:arcane_weather/arcane_weather.dart';

final weather = WeatherService();

final locations = await weather.searchLocations('Berlin');
final location = locations.first;

final forecast = await weather.fetch(location: location);

print('${forecast.current.temperature} '
    '${forecast.current.condition.label}');
print('${forecast.daily.length} day forecast');
```

Coordinates directly:

```dart
final forecast = await weather.fetchCoordinates(
  latitude: 52.52,
  longitude: 13.41,
  name: 'Berlin',
  forecastDays: 7,
);
```

Imperial units:

```dart
final weather = WeatherService(units: WeatherUnits.imperial);
```

## Custom providers

```dart
class MyWeatherProvider implements WeatherProvider {
  @override
  Future<WeatherForecast> fetch({
    required double latitude,
    required double longitude,
    WeatherUnits units = WeatherUnits.metric,
    int forecastDays = 7,
    String timezone = 'auto',
  }) async {
    // ...
  }
}

final weather = WeatherService(provider: MyWeatherProvider());
```

## Policy boundaries

The package does not choose a default city, persist a location, decide refresh intervals, or render weather UI. Those are shell decisions. `LocationService` in `arcane_services` can supply coordinates from GeoClue2, or the shell can use a manual location.
