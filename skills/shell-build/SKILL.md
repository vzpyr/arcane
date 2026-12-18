---
name: Build an Arcane shell
description: Design, research, and build Arcane shells of any scope; use when asked to create, restyle, extend, or port a Wayland desktop shell, panel, bar, dock, launcher, lock screen, or other shell experience, especially when the request is vague or references another design
---

# Build an Arcane shell

An Arcane shell is a Flutter/Dart desktop experience hosted on native Wayland surfaces. Your job is to turn the user's idea into a coherent, usable product, not to assemble a stock bar and a few widgets.

Read `references/design.md` when interpreting intent, researching references, making design decisions, or judging completeness. Read `references/arcane.md` for Arcane's architecture, surface constraints, packages, and development workflow. Use `@arcane-host` only when Arcane genuinely lacks a generic Wayland capability.

## Understand what is being asked

- Read the request and the target project first. If the shell already exists, preserve what works unless the user asks for a redesign.
- A vague or mood-only request is not a complete design. Decide which few choices would materially change the result, then ask the user concrete, informed questions. Offer plausible directions when that helps them articulate what they want.
- Ask only what you cannot discover yourself. Do not ask the user to explain something available in the repository, the reference, or public documentation. Do not ask about implementation details before they matter. Do not turn every request into a questionnaire.
- If the user names a reference, research it before designing. A reference is a design language and interaction model to understand, not a list of widgets to copy and not a palette swap. When several references are named, understand what each contributes.
- If the request is a port or recreation, inspect the original source, enumerate its actual features and behavior, and confirm scope before building. If the user says "everything", take that as full scope; do not quietly produce a small visual imitation.
- If the request is already specific enough to act on, proceed. Confirm only genuinely blocking ambiguities.

## Research before assuming

- Investigate references through their primary material: guidelines, documentation, source code, screenshots, recordings, and live behavior where available. Study composition, hierarchy, surfaces, navigation, motion, feedback, and what makes the parts feel related.
- Inspect what Arcane actually provides before deciding what to build: package exports under `packages/`, relevant Wayland protocols, existing widgets, and the local machine's available services and capabilities. Read `AGENTS.md` for host boundaries and protocol rules.
- Research libraries or techniques when the experience needs something Arcane does not provide directly. Prefer Flutter/Arcane/existing packages; check platform support, maintenance, licensing, and performance before adding a dependency.
- Separate what is supported and verified, what is feasible but unverified, and what is unavailable or needs external setup. Tell the user about compositor layer rules, permissions, assets, or other prerequisites before they become surprises.
- Do not claim something works because the UI compiles. If a capability is missing, say so and offer the closest native alternative.

## Decide what the shell should be

Before substantial implementation, establish the smallest design understanding that prevents building the wrong thing. For a small panel this may be a few sentences; for a full shell it is a compact brief.

- **Experience**: what the shell is for, what should always be visible, what is summoned, and how it should feel.
- **Composition**: surfaces, layout, spatial relationships, density, hierarchy, responsive and multi-output behavior.
- **Visual system**: color roles, typography, shape, elevation/translucency, iconography, and motion derived from the user's intent and research.
- **Interaction**: opening, dismissal, hover/press/focus, keyboard and pointer behavior, transitions, and feedback.
- **Scope**: the expected core experience, reference-specific behavior, and any original ideas that genuinely fit. Explain why a proposed feature makes sense, what enables it, and whether it is practical.
- **Constraints**: platform limits, compositor requirements, assets, persistence, settings, and how unavailable capabilities will be represented.

Share the direction with the user before investing in a large build. Do not require separate approval for every minor choice. Do not write a long specification for a small request.

## Capabilities are ingredients, not a feature list

Arcane exposes protocols, services, and packages as raw capabilities. Do not turn every API into a UI module, and do not limit the shell to the features the user happened to name or the package list happens to suggest.

Reason from the intended experience and the reference's design principles: what would make this particular shell useful, coherent, and complete? What less obvious experience would fit naturally? What original idea is enabled by a capability the user may not know exists? Propose ideas that are genuinely relevant, not a catalog of generic shell features.

Ask the user to confirm significant scope or design decisions. If they decline questions, proceed with explicit assumptions and state them. Do not hardcode a universal feature set, layout, aesthetic, font, palette, or component library into the shell.

## Build the real experience

- Establish the shell's foundation first: root/view wiring, theme and shared primitives, state/controller pattern, configuration/persistence, module or feature boundaries, and IPC commands useful for testing.
- Build incrementally in coherent slices, but keep the whole intended experience in mind. Do not declare a broad shell complete because the first screen renders.
- Every visible control must work. Use real service data, handle availability and failures honestly, and provide loading, empty, error, pending, disabled, and offline states where they apply.
- Make settings and toggles meaningful and persistent. Unavailable capabilities should be hidden or clearly disabled according to the design, never left as dead controls.
- Build a consistent visual and interaction language: shared primitives, deliberate spacing/typography/shape/motion, and responsive behavior across outputs. Use tokens where they express shared decisions, not as a ritual for every number.
- Keep state and services cleanly separated, dispose everything, avoid unnecessary polling and rebuilds, and keep the shell responsive. Follow the Arcane rules in `references/arcane.md`.
- Never leave placeholder modules, fake data, TODO UI, or silently dropped requested features in a finished shell. If scope is too large for one pass, report what is complete, what remains, and continue from a clear plan.

## Verify and hand off

- Format and analyze the project; fix issues. Run the shell where possible and inspect the actual appearance and interactions, not just the code.
- Check the experience against the agreed direction: coherence, hierarchy, state changes, dismissal/focus behavior, unavailable services, persistence, and multi-output or resize behavior where relevant.
- Never simulate pointer movement or dispatch compositor actions automatically. Ask the user to verify pointer, compositor, blur, hardware, and other on-screen interactions manually with concrete steps.
- Report what was built, what remains unfinished, any approximations or limitations, and any compositor or system setup the user must perform. Do not overstate completion.
