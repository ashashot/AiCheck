# Decisions

## 1. Native Swift app, built with SwiftPM (2026-12-30)
AppKit for the menu bar, panels and shortcut; SwiftUI for the content.
**Why:** the app lives on global shortcuts, synthetic key presses and non-activating panels, all of them
native APIs. SwiftPM builds with just the Command Line Tools.
**Alternatives:** Electron or Tauri — heavier, and they need native plugins for the same things.

## 2. Claude through the user's own Claude Code (2026-12-30)
AiCheck runs `claude -p` with tools, settings and history off. Sign-in is `claude auth login`.
**Why:** this is the way to use a subscription instead of API billing. Sign-in happens on Anthropic's page
and AiCheck never sees the credentials. API keys are removed from the environment, otherwise Claude Code
would bill the API.
**Limit:** Anthropic doesn't allow third-party products to offer Claude.ai login or plan limits to their
users (https://code.claude.com/docs/en/legal-and-compliance). This is for personal use. Before giving the
app to others, add an engine that takes an API key.
**Alternatives:** calling the API with the subscription's OAuth token — not allowed; an API key — billed
separately.

## 3. Selection through ⌘C and ⌘V (2026-12-30)
**Why:** works in every app that can copy and paste. The clipboard is restored afterwards.
**Alternatives:** the Accessibility text API — partial support in browsers and Electron apps; a macOS
Service — no popup, and missing from many apps.
**Consequence:** needs the Accessibility permission, so the app can't be sandboxed or sold in the App Store.

## 4. Liquid Glass, macOS 26 and later (2026-12-30)
**Why:** the user asked for it. A single native look without fallbacks for older systems.
Text surfaces are tinted so they stay readable over any background.

## 5. SDK 26 when Xcode is missing (2026-12-30)
In SDK 27 SwiftUI's `@State` is a macro whose plugin ships only with Xcode. `scripts/env.sh` picks the
newest SDK 26 when only the Command Line Tools are installed.

## 6. Undo is the shortcut pressed twice, done with ⌘Z (2026-12-30)
The first press starts a correction at once; a second one within 0.5 s cancels it and undoes the last one.
**Why:** waiting to see whether a second press comes would delay every correction. ⌘Z restores formatting
and works wherever paste does.
**Alternatives:** selecting the inserted text and pasting the original over it — unreliable across apps, and
loses formatting. It is only the fallback: after further typing the original is put on the clipboard.
