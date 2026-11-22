# arcane_wallpaper

Wallpaper library, selection, crop metadata, and background layer rendering for Arcane shells.

This package is Flutter-facing on purpose. Wallpaper is not a desktop system service; it is shell state plus a background `LayerSurface`. Keeping it separate from `arcane_services` keeps that package pure Dart.

## What it provides

- A wallpaper library: add, remove, list, select
- Per-output wallpaper assignments
- Non-destructive crop metadata and alignment
- Fit modes: cover, contain, stretch, center, tile
- Optional slideshow and transition duration
- JSON persistence through a store interface
- `WallpaperLayer` for composing into an existing `ViewCollection`
- `WallpaperSurface` for shells that only need the wallpaper views

## Controller

```dart
final wallpapers = WallpaperController(
  store: JsonWallpaperStore(
    path: '$configHome/arcane/wallpapers.json',
  ),
);

await wallpapers.load();
await wallpapers.add('/pictures/city.jpg');
await wallpapers.select('/pictures/city.jpg');
await wallpapers.setFit(WallpaperFit.cover);
await wallpapers.setCrop(
  const Rect.fromLTWH(0.1, 0.0, 0.8, 1.0),
);
await wallpapers.setAlignment(Alignment.center);
```

Crop and alignment are stored as metadata. The original image is never rewritten, so it can be re-cropped or used with a different crop on another output.

## Rendering

If the shell only needs wallpaper views:

```dart
runApp(
  ShellApp(
    child: WallpaperSurface(controller: wallpapers),
  ),
);
```

If the shell already composes layer surfaces:

```dart
ViewCollection(
  views: [
    for (final output in outputs)
      WallpaperLayer(
        output: output,
        controller: wallpapers,
      ),
    LayerSurface(
      layer: WlLayer.top,
      child: const Bar(),
    ),
  ],
)
```

`WallpaperLayer` uses `WlLayer.background`, all anchors, no keyboard interactivity, and no input capture. It handles output changes through `ShellOutputs`/`ShellBridge`.

## Per-output assignments

```dart
await wallpapers.assignToOutput(output.id, '/pictures/wide.jpg');
await wallpapers.setFit(WallpaperFit.cover, outputId: output.id);
await wallpapers.setCrop(
  const Rect.fromLTWH(0.0, 0.1, 1.0, 0.8),
  outputId: output.id,
);
```

## Slideshow

```dart
await wallpapers.setSlideshow(const Duration(minutes: 15));
await wallpapers.next();
await wallpapers.previous();
```

## Sources

- Plain file paths
- `file://` URIs
- `http://` and `https://` URLs
- `asset:` prefixed Flutter assets

## Policy boundaries

The package does not choose where wallpapers are stored, how they are picked, which compositor tool to call, or what the default fit/crop should be. Those are shell decisions. It renders through Arcane's layer surface API by default; compositor-specific wallpaper tools belong in optional compositor packages.
