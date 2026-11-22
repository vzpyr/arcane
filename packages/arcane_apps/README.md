# arcane_apps

Desktop application discovery, icon lookup, and launching for Arcane shells.

This is a library, not a D-Bus service. It exists because a shell cannot be a shell without knowing what applications are installed, what icon represents them, and how to start them.

## What it provides

- `.desktop` parsing with localized keys, actions, and field codes
- XDG application index across `XDG_DATA_HOME` and `XDG_DATA_DIRS`
- Deduplication by desktop file ID with correct precedence
- `OnlyShowIn` / `NotShowIn` / `NoDisplay` / `Hidden` / `TryExec` filtering
- Search across name, generic name, comment, and keywords
- Icon theme resolution with `Inherits` chains and `hicolor` fallback
- Launch through `org.freedesktop.Application` when `DBusActivatable=true`
- Launch through `Exec` field-code expansion otherwise
- Terminal wrapping for `Terminal=true` entries
- URL opening through `org.freedesktop.portal.OpenURI`, falling back to `xdg-open`
- `org.freedesktop.FileManager1` reveal and properties

## Index

```dart
final index = DesktopIndex();
await index.reload();

for (final entry in index.entries) {
  print('${entry.name} (${entry.id})');
}

final results = index.search('term');
final terminal = index.entry('org.gnome.Terminal');
```

## Icons

```dart
final icons = IconTheme();

final path = await icons.lookup('utilities-terminal');
final any = await icons.lookupAny(['firefox', 'firefox-esr', 'browser']);
```

The theme is read from GTK settings and falls back to `hicolor`. Lookup follows the theme `Inherits` chain, prefers SVG, and falls back to `/usr/share/pixmaps`.

## Launching

```dart
final launcher = AppLauncher(icons: icons);

await launcher.launch(entry);
await launcher.launch(entry, files: ['/home/user/note.txt']);
await launcher.launch(entry, urls: ['https://example.com']);
await launcher.launch(entry, action: 'new-window');

await launcher.openUri('https://example.com');
await launcher.revealFiles(['/home/user/Downloads']);
```

`DBusActivatable` entries go through `org.freedesktop.Application` first and fall back to `Exec` if the application is not running. `Terminal=true` entries are wrapped in `$TERMINAL` or the first available terminal.

## Exec field codes

Supported: `%f`, `%F`, `%u`, `%U`, `%i`, `%c`, `%k`, `%%`.

Removed per spec: `%d`, `%D`, `%n`, `%N`, `%v`, `%m`.

## Policy boundaries

The package does not decide which applications are shown, how they are grouped, or how a launcher ranks results. It exposes the index, the search primitive, and the launch primitive. Ranking, pinning, favourites, and categories UI belong to the shell.
