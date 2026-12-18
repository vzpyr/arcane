#!/usr/bin/env python3
import pathlib
import re
import sys


def dart_bridge_methods(bridge_text: str) -> set[str]:
    patterns = [
        r"\b_invoke(?:<[^>]*>)?\s*\(\s*'([A-Za-z0-9_]+)'",
        r"\binvokeMethod(?:<[^>]*>)?\s*\(\s*'([A-Za-z0-9_]+)'",
    ]
    found: set[str] = set()
    for pattern in patterns:
        found |= set(re.findall(pattern, bridge_text))
    return found


def rust_dispatch_methods(wayland_text: str) -> set[str]:
    start = wayland_text.find("pub fn handle_platform_message")
    end = wayland_text.find("pub fn handle_text_input_message", start)
    if start < 0 or end < 0:
        raise RuntimeError("could not locate arcane bridge dispatch in src/wayland.rs")
    section = wayland_text[start:end]
    found: set[str] = set()
    arm = re.compile(r'^\s+((?:"[A-Za-z0-9_]+"\s*\|?\s*)+)=>', re.M)
    for line_match in arm.finditer(section):
        found |= set(re.findall(r'"([A-Za-z0-9_]+)"', line_match.group(1)))
    return found


def main() -> int:
    root = pathlib.Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else pathlib.Path.cwd()
    bridge = (root / "packages/arcane/lib/src/bridge.dart").read_text()
    wayland = (root / "src/wayland.rs").read_text()

    aliases = {"setScrollMultiplier": "setScrollSpeedMultiplier"}
    dart_methods = dart_bridge_methods(bridge)
    rust_methods = {
        aliases.get(name, name) for name in rust_dispatch_methods(wayland)
    }

    missing_in_rust = sorted(dart_methods - rust_methods)
    missing_in_dart = sorted(rust_methods - dart_methods)

    print(f"dart arcane calls: {len(dart_methods)}")
    print(f"rust arcane arms: {len(rust_methods)}")
    if missing_in_rust:
        print("\ndart calls without rust arm:")
        for name in missing_in_rust:
            print(f"  {name}")
    if missing_in_dart:
        print("\nrust arms without dart call:")
        for name in missing_in_dart:
            print(f"  {name}")
    if not missing_in_rust and not missing_in_dart:
        print("\nbridge call parity ok")
        return 0
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
