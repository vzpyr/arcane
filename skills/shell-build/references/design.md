# Design judgment

Use this when interpreting intent, researching a reference, shaping the experience, or deciding whether a shell is actually good. It describes how to think, not a fixed design system.

## Understanding intent

A request can range from one sentence to a detailed brief. Match your process to the uncertainty, not to a ritual.

Ask the user when a decision would change the composition, visual personality, interaction model, functionality, or scope in a way you cannot reasonably infer. Good questions are specific and informed: they show you have inspected the project and researched the domain, and they offer concrete possibilities when the user may not have the vocabulary.

Do not ask:
- What you can learn from the repository, the reference, the environment, or public documentation.
- About internal implementation choices before it is clear they matter.
- A fixed list of questions for every request.

For a vague request, the missing pieces are usually some combination of:
- What should be persistent versus summoned?
- What is the desired spatial model: edge-anchored chrome, floating surfaces, a framed canvas, desktop layers, windows, or something else?
- What should the shell feel like in use: calm, dense, expressive, tactile, minimal, playful, technical, etc.?
- What functionality matters now, and what is explicitly out of scope?
- Are there typography, asset, iconography, motion, or reference preferences?

When the user gives a mood word, help turn it into concrete choices rather than guessing. For example, a minimalist request could mean sparse persistent chrome with generous space, or dense compact controls with almost no decoration; those lead to very different shells. A reference request should be researched before you ask questions about it so your questions are about the user's intent rather than facts the reference already answers.

For a clear request, proceed. Do not ask redundant questions to appear thorough.

## Researching references

A named operating system, design language, app, shell, or image is a pointer to a real design. Research it through primary sources where available: design guidelines, documentation, source code, screenshots, recordings, and descriptions of behavior. Use image/video-capable tools when the visual material matters.

Study more than colors and shapes:
- How is the screen composed? What is persistent, what is layered, how do surfaces relate spatially?
- How is information grouped and prioritized? What is dense and what is spacious?
- What gives controls and surfaces their recognizable character: shape language, typography, iconography, motion, borders, materiality, contrast, rhythm?
- How does navigation work? How are panels opened, dismissed, expanded, focused, and restored?
- How do transitions explain state changes? What feedback confirms hover, press, focus, selection, pending, and failure?
- What makes the parts feel like one product rather than unrelated widgets?

Extract the reference's underlying principles. Do not treat it as a fixed feature specification: the user may want one part of its language, its behavior without its exact look, or a native Arcane adaptation. Do not ignore the reference either and build something generic. Ask which qualities matter when the prompt does not say. When multiple references are named, research each and identify what it contributes; do not blend them into an incoherent average.

## Product synthesis

Capabilities are raw material. Arcane's protocols, services, packages, and Dart/Flutter libraries do not define what the shell should be; they enable possibilities.

Reason from the user's intended experience and the researched design language:
- What core experiences does this kind of shell imply?
- What reference-specific experiences should be carried over or adapted?
- What less obvious capability could create a genuinely fitting experience?
- What would be useful, coherent, and worth the complexity?
- What should be left out to keep the product focused?

Propose significant ideas with a short rationale: what it is, why it fits this shell, what enables it, and whether it is practical. Let the user influence scope before large work begins.

Illustrations of this reasoning, not requirements: an idle-notification protocol might suggest an ambient or dimmed idle experience if the reference implies that kind of behavior; a background-effect protocol might suggest a particular surface treatment; an expressive icon reference might justify custom animated vector symbols; a capture protocol might enable a capture flow if the shell's purpose calls for it. These are only examples of connecting capability to experience. Generate candidates from the actual request and research.

Do not include a feature just because an API exists. Do not omit an experience just because no package provides it directly; it may be buildable from protocols, Flutter, or a small host addition.

## Visual system

Visual quality comes from relationships, not from a palette or a font alone. Make deliberate decisions about how the whole interface works together.

- **Composition**: proportion, alignment, spacing rhythm, density, grouping, negative space, edge behavior, and how surfaces occupy the output. Decide what is fixed, what grows with content, and what responds to output size.
- **Hierarchy**: primary, secondary, and passive information should be distinguishable through size, weight, position, contrast, and grouping together. Live numbers should not jitter as they update.
- **Surfaces and depth**: define a small set of levels (base, raised, panel, overlay/modal, transient feedback) with clear treatment. Translucency, blur, shadows, and borders should clarify layering; avoid stacking effects without a reason.
- **Color**: derive semantic roles from the intent/reference: surfaces, foreground/on-colors, accents/containers, outlines, scrims, state layers, and status colors. Verify contrast over translucent and variable backgrounds. Use accent color purposefully.
- **Typography**: choose a deliberate strategy from the reference or a coherent fallback. Define roles for display, titles, body, labels, captions, and numeric readouts. Check glyph coverage and long-text behavior. Avoid arbitrary inline sizes and weights.
- **Shape and iconography**: consistent shape language across controls and surfaces; state changes can be expressed through shape, fill, or motion when it suits the reference. Keep icon weight, size tiers, and symbolic treatment coherent. Do not mix unrelated corner or icon styles across modules.
- **Motion**: motion should explain spatial relationships and state changes. Use controlled motion for position/geometry and simpler critically damped or eased transitions for color/opacity/scrims. Avoid arbitrary scattered durations, gratuitous bounce, and animation that hides usability. Continuous motion should be limited to visible elements.
- **Coherence**: a panel in one corner should feel related to a panel elsewhere. Share geometry, spacing, color roles, state treatments, and motion language across the shell. The shell should feel like one product, not a collection of modules that happen to share a color.

### Tokens and components

Use design tokens when they represent shared decisions: semantic color roles, surface/opacity tiers, spacing/radius scales, typography roles, motion parameters, and repeated layout metrics that should stay consistent or adapt to theme/density/scale.

Keep local values local when they are intrinsic to one component: computed geometry, animation progress, shader math, or a one-off internal constant. Give them a clear local name instead of promoting them to a global token. Do not turn tokenization into a rule that every number must live in a constants file; do not let repeated decisions drift between modules either.

Share components when doing so improves consistency, behavior, accessibility, and maintenance. Do not merge things merely because they look vaguely similar. Prefer standard framework widgets where they provide correct semantics and focus behavior, customized through theme or a small wrapper; use custom painting/geometry when the design genuinely needs it.

## Interaction and completeness

A shell is a living interface, not a screenshot. For every experience in scope, think through its lifecycle:

- How it is discovered or triggered, opened, focused, interacted with, dismissed, and restored.
- Hover, press, focus, active, selected, pending, disabled, empty, loading, error, offline, and unavailable states.
- Pointer, keyboard, scrolling, drag/resize, type-to-search, escape/back, click-outside, and focus restoration where appropriate.
- Multi-output behavior: anchoring, moving between outputs, output hotplug, and scaling.
- Persistence and live application of settings; meaningful module toggles.
- Honest handling when a service, protocol, asset, or effect is missing.
- Accessibility: readable contrast, keyboard reachability, visible focus, sensible cursors, descriptive tooltips for icon-only controls, and clear copy.

Write user-facing copy in a calm, consistent voice: concise labels, sentence case, explicit action verbs, clear error/empty states, and no filler. Format numbers and units consistently.

Keep the implementation efficient: scoped rebuilds, lazy lists, image decode sizes, disposal of controllers/subscriptions/timers, and effects only where they matter. Do not poll daemons that expose events.

## Ports and recreations

For a port, source inspection is mandatory. If the source is not local or publicly reachable, ask the user where to find it before planning. Inventory the original's actual modules, surfaces, interactions, settings, services, shortcuts, persistence, and edge cases before estimating or building. Map each to Arcane capabilities and decide whether it can be reproduced faithfully or needs a native adaptation.

Confirm whether the user wants a full recreation or a subset. If they ask for everything, treat every item as in scope; track progress and report blockers honestly. Build a faithful, runnable core early, then expand without changing the design contract. Do not replace a complete recreation with a small visual imitation.

## Verification and honesty

Compilation is necessary, not sufficient. Run the shell where possible, inspect its actual appearance and behavior, and compare it with the agreed direction. Check that controls work, states are complete, and the visual system is consistent. Ask the user to verify interactions that cannot be automated safely.

Be honest about limitations, unfinished scope, and approximations. A useful partial result with a clear status is better than a polished claim that hides missing behavior.
