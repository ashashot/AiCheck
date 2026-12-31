# Structure

- `Sources/AiCheckCore/` — presets, prompts and engines (Claude, Codex, Ollama, Gemma). No UI; unit-tested.
- `Sources/AiCheckOffline/` — built-in correction: two small Russian models run by ONNX Runtime, and the
  safeguards around them. Knows nothing about presets or the UI.
- `Sources/AiCheck/` — the menu bar app: shortcut, selection, popup, settings.
- `Tests/AiCheckCoreTests/` — unit tests, and live tests that ask real models on request.
- `Tests/AiCheckOfflineTests/` — compares the built-in models with their original Python implementations
  (`fixtures.json`) and checks the safeguards.
- `Resources/` — `Info.plist` and the app icon.
- `scripts/` — `build-app.sh`, `test.sh`, `make-icon.swift` (redraws the icon), `env.sh` (picks the SDK),
  `fetch-engines.sh` and `fetch-models.sh` (fill `Vendor/` and `Models/`), `models/` (converts the models).
- `version.env` — the version and build number.
- `docs/` — rules, structure, decisions.
- `.worktrees/` — agents' git worktrees (not committed).
- `Vendor/`, `Models/` — downloaded engines and prepared models, pinned by version (not committed).
- `build/`, `.build/` — build output (not committed).

The app has no background services of its own that need starting. With Gemma chosen it runs the bundled
`llama-server` while needed and stops it itself. Ollama, when used, is a separate app.

## How a wrong layout is noticed

`LayoutMonitor` (event tap) → `LayoutTracker` in the core, with layouts from `InputSources` and the macOS
dictionaries → a sound, or the word retyped and the layout switched.

## How a correction flows

`GlobalShortcut` → `CorrectionController` → `SelectionBridge.copySelection()` → `AppSettings.run()`, which picks
`RussianCorrector` (Fix errors, Russian) or `Correction.run(with:)` and an AI model → `SelectionBridge.replaceSelection()`, or `PopupController` first
when the popup is on.

The app depends on the core, never the other way round. A new model provider is a type that conforms
to `CorrectionEngine` plus a case in `Provider`.
