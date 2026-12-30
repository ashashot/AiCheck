# Structure

- `Sources/AiCheckCore/` — presets, prompts and engines (Claude, Ollama). No UI; unit-tested.
- `Sources/AiCheck/` — the menu bar app: shortcut, selection, popup, settings.
- `Tests/AiCheckCoreTests/` — unit tests, and live tests that ask real models on request.
- `Resources/` — `Info.plist` and the app icon.
- `scripts/` — `build-app.sh`, `test.sh`, `make-icon.swift` (redraws the icon), `env.sh` (picks the SDK).
- `version.env` — the version and build number.
- `docs/` — rules, structure, decisions.
- `.worktrees/` — agents' git worktrees (not committed).
- `build/`, `.build/` — build output (not committed).

The app has no background services of its own. Ollama, when used, is a separate app.

## How a correction flows

`GlobalShortcut` → `CorrectionController` → `SelectionBridge.copySelection()` → `Correction.run(with:)`
→ `ClaudeEngine` or `OllamaEngine` → `SelectionBridge.replaceSelection()`, or `PopupController` first
when the popup is on.

The app depends on the core, never the other way round. A new model provider is a type that conforms
to `CorrectionEngine` plus a case in `Provider`.
