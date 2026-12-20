# PromptFlow Studio Implementation Plan

## Status

Phase 1 is complete. This document is the implementation contract for Phases 2 and 3. No application source or Xcode project is created during Phase 1.

## Repository and Toolchain Audit

- Repository: new Git repository with no commits and no files other than `.git` before Phase 1.
- Host architecture: Apple silicon (`arm64`).
- Swift: Apple Swift 6.1.2.
- Xcode: 26.6 (build 17F113) at `/Applications/Xcode.app`.
- SDKs: iOS 26.5, iOS Simulator 26.5, and macOS 26.5 are installed, along with the other standard Apple platform SDKs.
- Active developer directory: currently `/Library/Developer/CommandLineTools`, so plain `xcodebuild` cannot find Xcode. Build commands will set `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` unless the user elects to change the system-wide selection.
- Simulator services: runtime enumeration failed inside the current filesystem sandbox because CoreSimulator services and logs were inaccessible. This does not prevent project creation or SDK compilation; simulator execution will be attempted in Phase 3 and reported accurately.

## Proposed Project and Target Setup

Create `PromptFlowStudio.xcodeproj` directly in this repository with filesystem-synchronized groups and the current Xcode project format.

### Application target: `PromptFlowStudio`

- Product: one multiplatform SwiftUI application.
- Destinations: iPhone, iPad, and Mac (native macOS destination, not Mac Catalyst).
- Bundle identifier: `com.promptflowstudio.app` as a development-safe default; it can be changed before signing or distribution.
- Deployment targets: iOS/iPadOS 18.0 and macOS 15.0. These provide SwiftData and Observation while retaining reasonable device compatibility. Raising them requires approval.
- Language mode: Swift 6 with strict concurrency issues addressed rather than suppressed.
- UI: SwiftUI app lifecycle; shared sources with small conditional platform adaptations only where native behavior differs.
- Persistence: one SwiftData container for projects, scripts, folders, presets, recording sessions, and preferences.
- Frameworks: SwiftUI, SwiftData, Observation, Foundation, and AVFoundation only in stage/camera or screen-awake integrations that need it.
- Dependencies: none outside Apple SDKs.
- Signing: automatic signing in the project, with no development team hard-coded.
- Orientation: all standard iPad orientations; portrait-first iPhone experience with landscape supported for teleprompting.

### Unit-test target: `PromptFlowStudioTests`

- Product: XCTest unit-test bundle covering models, services, persistence behavior, and view models.
- No UI-test target in the initial foundation; UI automation can be added once interaction contracts stabilize.
- Tests use in-memory SwiftData containers and deterministic clocks/data where relevant.

### Schemes and configurations

- Shared scheme: `PromptFlowStudio`.
- Configurations: Debug and Release using generated Info.plist settings where practical.
- Debug includes sample/preview data only through explicit preview and development factories; production persistence is never silently seeded.

## Architecture

The codebase follows feature-first MVVM with a small environment/service layer:

- `App`: composition root, adaptive navigation, routing, commands, model container injection, and dependency ownership.
- `Core`: design tokens, reusable controls, platform helpers, extensions, utilities, and persistence construction.
- `Models`: SwiftData entities and focused domain calculations. Relationships and deletion rules are explicit.
- `Features`: composable SwiftUI screens and their observable state. Views render state and forward intent; view models coordinate domain behavior.
- `Services`: reusable engines and system integrations. Protocols are introduced at real test seams, not for every type.
- `Resources`: asset catalog, preview fixtures, and sample-data definitions.
- `Tests`: folders matching production responsibilities.

`AppEnvironment` owns long-lived services. `AppRouter` owns navigation and presentation state. SwiftData's `ModelContext` remains the source of truth for persisted content; view models do not maintain competing copies of entire model graphs.

## Adaptive Experience

### iPad and Mac

- Use an adaptive three-column workspace: navigation sidebar, central library/editor/stage content, and optional inspector.
- Prefer native split navigation and inspector behavior, with user-resizable columns where the platform supports it.
- Mac receives menu commands, keyboard focus, hover states, appropriate toolbar placement, and window sizing.
- Compact iPad widths can collapse the inspector into a sheet without losing editing context.

### iPhone

- Use a bottom tab bar for Library, Editor, Prompter, and Settings.
- Present editor and teleprompter settings in sheets/detents rather than compressed side panels.
- Keep primary actions near the bottom and make prompting controls at least 44 points, generally 52–56 points for playback.
- Preserve the same persisted selection and editing state when size class changes.

## Phase 2 — Foundation and Features

### 2.1 Project scaffold

1. Create the directory structure requested in the product brief.
2. Generate the Xcode project, shared scheme, app target, test target, asset catalog, and platform metadata.
3. Add the SwiftData container at the composition root and establish preview/test container factories.
4. Add app commands for new, save, find, start prompter, play/pause, and dismiss/exit with context-sensitive enablement.

Acceptance: the empty shell compiles for generic iOS Simulator and macOS destinations before feature work expands.

### 2.2 Design system

1. Define semantic colors for canvas, panels, elevated surfaces, separators, primary/secondary text, accent, selection, warning, and success; supply structurally complete light variants.
2. Define typography roles that respect Dynamic Type, an 8-point spacing scale, corner radii, sizing, and restrained material rules.
3. Implement `StudioPanel`, `StudioToolbar`, `StudioSidebarRow`, `StudioInspectorSection`, `StudioPrimaryButton`, `StudioIconButton`, `StudioEmptyState`, `StudioStatusBadge`, `StudioSearchField`, and `StudioSegmentedControl`.
4. Add pressed, selected, disabled, keyboard-focus, hover, high-contrast, and Reduce Motion behavior where applicable.

Acceptance: reusable components render in previews at compact and regular widths, dark mode is fully polished, and light mode remains usable.

### 2.3 Data model and persistence

1. Implement the requested project, script, preset, folder, recording-session, and preferences entities with UUID identity and timestamps.
2. Model project-to-script ownership, stable ordering, selected script identity, deletion behavior, and safe defaults.
3. Centralize word count and estimated duration calculations with a documented default speaking rate.
4. Implement disk, in-memory test, and preview model-container factories.
5. Add intentional save points plus autosave-status state; never create a parallel persistence layer.

Acceptance: round-trip persistence, relationship deletion, ordering, duration, and default preset tests pass.

### 2.4 Adaptive root workspace

1. Implement `RootView`, `WorkspaceView`, sidebar, toolbar, and inspector using size class and platform idioms.
2. Connect navigation destinations for Library, Recent, Favorites, Projects, Presets, Trash, Editor, Prompter, Stage, and Settings.
3. Add sidebar search and New Project behavior.
4. Implement compact tab navigation and inspector sheets for iPhone.

Acceptance: all destinations are reachable with no empty dead ends, selection persists through layout changes, and keyboard navigation works on Mac/iPad.

### 2.5 Library

1. Build Continue Working, recent-project content, search, sort, grid/list toggle, and empty states.
2. Build accessible project cards showing title, preview, modification date, estimated duration, and favorite status.
3. Implement create, select, favorite, and soft-delete/restore flows appropriate to the initial model.
4. Supply preview-only sample projects representing short, medium, and sectioned scripts.

Acceptance: search/sort/filter logic is unit tested and library layouts adapt cleanly from iPhone to Mac.

### 2.6 Editor foundation

1. Build an editable title and stable plain-text editor with a configurable reading width.
2. Expose save state, word count, speaking duration, section markers, undo/redo, find, inspector, and Start Prompter.
3. Debounce model updates responsibly while preserving undo behavior and avoiding data loss on navigation.
4. Treat section markers as lightweight parsing of a documented plain-text convention rather than rich-text metadata.
5. Keep platform-specific text-editor bridging isolated if native SwiftUI APIs cannot satisfy find/undo behavior consistently.

Acceptance: title/body persist, calculations update, autosave transitions are visible, shortcuts work in context, and large scripts remain responsive.

### 2.7 Functional teleprompter

1. Implement a `TeleprompterEngine` state machine: idle, counting down, playing, paused, and finished.
2. Use a display-linked/frame-driven timeline to integrate elapsed time into scroll offset; never use a repeating timer as the animation clock.
3. Clamp offset to measured content bounds, stop exactly at the end, and support restart, play/pause, speed changes, font changes, manual drag/scroll, and resuming from the manual position.
4. Render horizontal/vertical mirror transforms, focus guide, current-line highlight behavior, and readable text/background controls.
5. Tap toggles control visibility; controls remain discoverable to VoiceOver and honor Reduce Motion.
6. Run countdown through a deterministic countdown engine, cancel safely, and prevent playback races.
7. Disable idle sleep only while actively prompting and restore the prior behavior on pause, finish, dismissal, and scene changes.
8. Save and apply SwiftData presets. Add large touch targets and Space/Escape keyboard behavior.

Acceptance: engine unit tests cover transitions, countdown cancellation, clamping, restart, speed changes, and end-of-script stopping; the prompt can also be manually positioned.

### 2.8 Stage, presets, settings, and service foundations

1. Provide a native camera preview foundation with explicit permission states; do not require camera access for core teleprompting.
2. Add stage controls as an honest prototype and keep recording functionality disabled or clearly labeled until implemented.
3. Build preset list/editor and settings for appearance, teleprompter defaults, and accessibility.
4. Add bounded service foundations for import/export, speech tracking, remote control, and haptics. Unsupported capabilities expose explicit availability states rather than simulated success.

Acceptance: every visible action either works or communicates its unavailable state; no fake recording, speech tracking, or remote connection behavior exists.

### 2.9 Tests and previews

1. Add model tests, engine/countdown tests, view-model filtering and selection tests, and in-memory persistence tests.
2. Add previews for primary screens, components, empty states, compact/regular layouts, and accessibility text sizes where feasible.
3. Keep fixtures deterministic and isolated from production stores.

## Phase 3 — Verification and Hardening

1. Resolve package/project structure errors and run `xcodebuild -list`.
2. Build the app for a generic iOS Simulator destination and macOS with `CODE_SIGNING_ALLOWED=NO` where signing is unnecessary.
3. Run the unit-test suite on an available simulator or macOS test destination. If CoreSimulator remains unavailable, report that constraint and still run all viable macOS tests.
4. Review the complete build log for Swift warnings, concurrency diagnostics, deprecations, asset issues, and build-setting warnings.
5. Fix all compiler errors and product-owned warnings. Distinguish unavoidable toolchain/environment diagnostics in the final report.
6. Perform focused manual code review for force unwraps, data-loss paths, idle-timer restoration, accessibility labels, touch target sizing, and conditional-compilation correctness.
7. Re-run clean verification commands and record exact schemes, destinations, and outcomes.

## Verification Commands

Commands will use the full Xcode explicitly:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -project PromptFlowStudio.xcodeproj -list
xcodebuild -project PromptFlowStudio.xcodeproj -scheme PromptFlowStudio -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project PromptFlowStudio.xcodeproj -scheme PromptFlowStudio -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project PromptFlowStudio.xcodeproj -scheme PromptFlowStudio -destination '<available test destination>' test
```

Derived data will be directed to a repository-local ignored directory or `/tmp` so verification does not modify unrelated locations.

## Product Decisions and Boundaries

- The initial editor is plain text. Sections use lightweight markers and are not a rich-text document format.
- The stage is a camera-preview foundation; full recording, audio routing, speech-following, and remote-device protocols are later product work unless separately approved.
- Trash is a recoverable project state rather than immediate destructive deletion.
- Sample content is for previews/development presentation and is not inserted into a user's production library automatically.
- No cloud sync, accounts, analytics, subscriptions, third-party packages, or networking are introduced.
- Major changes to these boundaries, platform targets, persistence model, or target topology require user approval.

## Completion Criteria

Phase 2 is complete only when the requested foundation exists as real, connected code with no knowingly fake success paths. Phase 3 is complete only when builds and tests have actually been executed, errors are fixed, warnings are inspected, and the final report states exact results and any environmental limitation.
