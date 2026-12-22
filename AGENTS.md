# PromptFlow Studio Engineering Guide

This file governs all work in this repository. Read `PLAN.md` before implementation and preserve its product boundaries unless the user approves a change.

## Product Principles

- Build a professional teleprompter and script workspace for iPhone, iPad, and Mac using native Apple technologies.
- Keep the visual language original: cinematic and precise, but never copy another application's trade dress, assets, or layout wholesale.
- Optimize readability, reliable persistence, and predictable prompting ahead of decorative effects.
- A visible control must work or clearly communicate that its capability is unavailable. Never simulate success.

## Platform and Dependencies

- Use Swift, SwiftUI, SwiftData, Observation, Foundation, and AVFoundation only where its media/system APIs are required.
- Do not add third-party packages without explicit approval.
- Maintain one native multiplatform app target when practical. Isolate platform differences behind small conditional adapters.
- Baseline deployment targets are iOS/iPadOS 18.0 and macOS 15.0 unless the user approves a change.
- Use Swift 6 concurrency rules. Fix isolation and Sendable issues; do not broadly disable checking.

## Architecture

- `App/` is the composition root and owns dependency construction, routing, commands, scene handling, and model-container injection.
- `Core/` contains reusable, product-agnostic design components, persistence setup, extensions, and utilities.
- `Models/` contains SwiftData entities and compact domain calculations. Do not put navigation or view presentation state in persisted models.
- `Features/` is organized by user capability. Keep each view focused and compose larger screens from small subviews.
- `Services/` owns reusable business engines and system integrations. Keep deterministic logic independent from UI and wall-clock globals so it can be tested.
- A feature may depend on Core, Models, and Services. Core must not depend on Features.
- Introduce protocols at meaningful seams such as clocks, permission/system adapters, and import/export boundaries. Avoid protocol-for-every-type ceremony.

## State and Persistence

- Use SwiftData's `ModelContext` as the persisted source of truth. Do not mirror complete model graphs in view models.
- Use `@Observable` for non-persisted feature state that has clear ownership. Apply `@MainActor` to UI-bound state and services.
- Define relationships, inverse relationships, deletion rules, and defaults explicitly.
- Never force unwrap persisted relationships, identifiers, URLs, or platform services.
- Update `modifiedAt` consistently for user-visible content changes.
- Debounce high-frequency editor writes while flushing pending changes during navigation/background transitions.
- Production stores, preview stores, and test stores must be separate. Tests use in-memory storage; previews never mutate production data.
- Treat model schema changes as migrations once a release schema exists.

## SwiftUI Standards

- Prefer semantic design-system tokens over literal colors, spacing, corner radii, or font sizes in feature views.
- Keep `body` declarative. Move calculations, side effects, persistence coordination, and playback state machines out of large views.
- Extract a subview when it owns a distinct responsibility, state, accessibility unit, or reusable visual pattern.
- Use native navigation, toolbar, inspector, menu, focus, and command APIs before custom replacements.
- iPhone uses tabs and sheets; do not compress the three-panel workspace into compact width.
- Avoid `AnyView` unless type erasure is genuinely required.
- Avoid global singletons. Inject long-lived dependencies from `AppEnvironment`.
- Do not use gradients or glass materials decoratively. Materials must preserve contrast and hierarchy.

## Teleprompter Rules

- Model playback as explicit states and validate transitions.
- Drive motion from elapsed frame time and measured content geometry. Clamp every offset and stop at the real content end.
- User scrolling/dragging must not fight automatic scrolling. Define how manual positioning pauses and resumes playback.
- Countdown tasks must support cancellation and must not create multiple concurrent playback starts.
- Keep-screen-awake changes must be scoped to active prompting and restored on every exit path.
- Mirror rendering must not mirror control labels or make controls unusable; apply transforms to prompt content only.
- Maintain large touch targets, VoiceOver actions, keyboard equivalents, and Reduce Motion behavior.
- Favor stable rendering for long scripts; avoid per-frame mutation of persisted models or expensive text parsing.

## Accessibility and Input

- Use semantic text styles and support Dynamic Type where practical. Teleprompter font size may be explicitly user-controlled but controls still scale accessibly.
- Every icon-only control requires a useful accessibility label and, when needed, a hint or value.
- Preserve adequate contrast in dark and light appearances and under Increase Contrast.
- Minimum interactive target is 44 by 44 points; primary playback controls should be larger.
- Support keyboard focus and navigation on iPad and Mac.
- Implement shortcuts contextually: Command-N new project, Command-S save, Command-F find/search, Command-Return start prompting, Space play/pause while prompting, and Escape dismiss/exit.
- Respect Reduce Motion by replacing nonessential transitions and avoiding disorienting animation.

## Naming and Style

- Use clear domain names and standard Swift API naming. Types and files use UpperCamelCase; members use lowerCamelCase.
- Prefer value types unless identity, shared mutable state, Objective-C interop, or framework requirements call for a class.
- Use access control intentionally. Default to the narrowest useful visibility.
- Avoid force unwraps, `try!`, and `fatalError` in production paths.
- Avoid unexplained magic values; place shared visual values in the design system and domain constants near their owning logic.
- Comments explain intent, invariants, or platform workarounds—not syntax.
- Keep files cohesive. A file normally has one primary public/internal type plus tightly related private helpers.

## Error Handling and Privacy

- Surface actionable user-facing errors and preserve underlying diagnostics for development without exposing private content.
- Treat camera and speech permissions as explicit states: not determined, denied/restricted, and authorized.
- Request protected-resource access only in response to a clear user action.
- Do not log script bodies, project titles, captured media, or other user content.
- Clean up observations, tasks, media sessions, idle-timer changes, and notifications when ownership ends.

## Testing

- Add tests with each domain/service/view-model behavior, not as a final retrofit.
- Use deterministic fixtures, clocks, and in-memory model containers.
- Cover SwiftData relationships and deletion, word/duration calculations, search/sort/filter, selection, countdown cancellation, playback transitions, scrolling bounds, restart, and end-of-script stopping.
- Avoid tests based on arbitrary sleeps. Control time or advance engines explicitly.
- A bug fix should include a regression test when its logic is testable.
- Preview data belongs under Resources or explicit preview factories and must remain deterministic.

## Build and Repository Hygiene

- Use `/Applications/Xcode.app/Contents/Developer` via `DEVELOPER_DIR` because the host's active developer directory currently points to Command Line Tools.
- Build both generic iOS Simulator and native macOS destinations. Run tests on an actually available destination.
- Direct DerivedData to a repository-local ignored folder or `/tmp`.
- Do not claim a build or test passed unless the command was run successfully.
- Inspect warnings and fix warnings owned by this project. Report environmental/toolchain diagnostics separately.
- Do not commit DerivedData, user-specific Xcode state, generated result bundles, credentials, or signing identities.
- Preserve user changes and unrelated files. Never use destructive Git commands or delete files without explaining the reason.
- Use `rg`/`rg --files` for repository searches and `apply_patch` for deliberate source edits.

## Change Discipline

- Follow the current phase in `PLAN.md`. Do not begin a later phase early.
- Before changing platform minimums, target structure, persistence topology, or major product scope, explain the tradeoff and ask the user.
- Prefer the simplest maintainable native implementation that meets the current acceptance criteria.
- When blocked by tooling, distinguish an environment limitation from a product defect and continue all verification that remains possible.
