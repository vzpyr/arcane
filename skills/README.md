# Arcane shell skills

OpenCode skills for building Arcane shells and, when needed, extending the Arcane host. They are discovered from `./skills` via `.opencode/opencode.json`.

## Skills

| Skill | Use it for |
| --- | --- |
| [`shell-build`](shell-build/SKILL.md) | Designing, researching, building, restyling, or porting an Arcane shell of any scope |
| [`arcane-host`](arcane-host/SKILL.md) | Adding or fixing generic Wayland protocol plumbing in the Rust host and Dart bridge |

`shell-build` includes two supporting references:

- [`references/design.md`](shell-build/references/design.md) — understanding intent, researching references, product synthesis, visual systems, interaction, completeness, ports, and verification.
- [`references/arcane.md`](shell-build/references/arcane.md) — Arcane's architecture, surface constraints, services, package map, and development workflow.

It also includes:

- `scripts/new-shell.sh` and `templates/shell/` — a neutral wiring scaffold; its layout is not a design.
- `arcane-host/scripts/bridge_parity.py` — checks Dart/Rust bridge call parity.

## Quick start

```bash
skills/shell-build/scripts/new-shell.sh /path/to/my-shell
cd /path/to/my-shell
cargo run --manifest-path /home/me/Code/arcane/Cargo.toml -- run . --watch
```

Control a running shell from another terminal:

```bash
arcane send toggle-launcher
arcane reload
arcane stop
```

## Ground rules

- Shell UI and services stay in Dart; the Rust host only handles generic Wayland protocols and the engine.
- Use `runWidget` and per-output root views; surface widgets live in non-rendering zones.
- Never simulate cursor movement or dispatch compositor actions automatically. Ask the user to verify on-screen behavior manually.
- No comments in Rust or Dart source; format and analyze before finishing.
- Do not commit temporary tests.
