# Decisions

## 1. Native Swift app, built with SwiftPM (2026-12-30)
AppKit for the menu bar, panels and shortcut; SwiftUI for the content.
**Why:** the app lives on global shortcuts, synthetic key presses and non-activating panels, all of them
native APIs. SwiftPM builds with just the Command Line Tools.
**Alternatives:** Electron or Tauri — heavier, and they need native plugins for the same things.

## 2. Claude through the user's own Claude Code (2026-12-30, revised the same day)
AiCheck runs `claude -p` with tools, settings and history off. Sign-in is Claude Code's own `claude auth login`,
with a subscription or for API billing.
**Why:** this is the way to use a subscription. Sign-in happens on Anthropic's page and AiCheck never sees the credentials.
**Terms** (https://code.claude.com/docs/en/legal-and-compliance): a product may run Claude Code if the binary is unmodified,
no built-in sign-in method is removed or restricted, and every user signs in with their own account. The same page forbids
third-party developers to offer Claude.ai login in their own applications. So AiCheck only starts Claude Code's own sign-in,
offers both ways, and no longer drops API keys from the environment; Settings shows who is billed.
The publisher also has to accept Anthropic's Commercial Terms. This is our reading, not legal advice.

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

## 7. Fix errors is built in, one small model per language (2026-12-30)
Russian: SAGE 95M (spelling, punctuation; MIT) and then Proofbird GECToR (grammar; Apache-2.0), compressed to
8 bits, about 300 MB inside the app. Texts in other languages, new tones and "Regenerate" use the AI model.
**Why:** works right after installation, offline, in well under a second. On 27 Russian phrases the pair
corrected 91% of the errors, Claude Haiku 84%, Gemma 4 E2B 90%. A small sample of our own: a hint, not proof.
**Alternatives:** Apple's built-in model — no Russian, sometimes translates; Qwen3.5 0.8B/2B — changes the
meaning; CoEdIT (English) — non-commercial licence.
**Safeguards:** SAGE replaces words and symbols it doesn't know ("задеплоил" → "заделил", "₽" → "$$^^"), so its
answer is only a list of proposed edits. `Safeguards` drops those that touch links, code, Latin words, numbers,
quotes, symbols or known slang. When a word gets broken, add its stem to `Safeguards.slang`.

## 8. ONNX Runtime 1.28.x, not newer (2026-12-30)
**Why:** from 1.29 on the official macOS builds send usage data to Microsoft by default. 1.28.x contains no
network code; `fetch-engines.sh` refuses a build that does.
**Alternatives:** the `ORT_DISABLE_TELEMETRY` variable — one mistake away from breaking the offline promise;
building without telemetry ourselves — needs CMake and a long build; Core ML — another conversion to maintain.

## 9. Gemma as the model that needs nothing installed (2026-12-30)
For new tones the user chooses Claude, Ollama or Gemma 4 E2B; Settings shows which of them this Mac already has,
and the first launch picks one that is ready. Gemma is downloaded on request (3.1 GB, pinned revision and
checksum) into Application Support and run by the llama.cpp server inside the app bundle.
**Why:** one click, offline, no account, and the app itself stays small. Among the small models tested it was the
only one with good Russian and usable tones. A separate process keeps its 3.5 GB out of the app and gives them
back when it stops: after 5 idle minutes, or when the app ends in any way.
**Alternatives:** bundling the model — a 3.5 GB app and every update as large; llama.cpp as a library — the chat
template and memory handling would be ours to maintain; MLX — needs Xcode for its Metal shaders.
**Security:** the server listens on 127.0.0.1 only, on a random port, with a random key, web page off, `--offline`.

## 10. Apple silicon only (2026-12-30)
**Why:** ONNX Runtime no longer ships Intel builds for macOS, and local models would be too slow there.

## 11. Wrong keyboard layout: signal early, fix at the end of a word (2026-12-30)
`LayoutMonitor` reads key presses through an event tap. `LayoutTracker` keeps the keys of the current word and asks
the macOS dictionaries whether they make a word in the active layout or only in another one. Short words ("z", "vs")
wait for the next word to decide. Off by default, because it has to watch typing.
**Why at the end of a word:** a whole word can be looked up, so fixes are rarely wrong: 96% of 3000 Russian words
typed in the English layout were recognized; false fixes: 8 of 3000 rare English words, 8 of 4797 words from source
code (the common ones are listed as exceptions). The sound may come after four letters, where a mistake costs nothing.
**Why an event tap that may change events:** the fix goes in front of the space being typed, so fast typing can't
get mixed up with it.
**Terminals only get the sound:** a changed command or a password at a prompt could do harm. The user can edit the list.
**Privacy:** the word is in memory only, except for words whose fix the user undid, which are saved as exceptions.
Passwords in secure fields never reach the app.
**Alternatives:** a language model — too slow for every key press; own letter statistics — data to ship for each
language, while the system dictionaries cover every language macOS checks.

## 12. Donations: one quiet request, nothing sent (2026-12-30)
AiCheck is to be open source and live on donations through a Stripe Payment Link. The app asks once, after 10 corrections
that stayed in the text (`SupportPrompt.threshold`; an undone one is taken back), never on the first launch, in the corner
of the screen and without taking the keyboard. Showing it counts as asking, so ignoring it is an answer too.
The counter is in UserDefaults and is never sent. The link is `AiCheckDonationURL` in `Resources/Info.plist`; while it is
empty, the app shows nothing about donations, so nobody is sent to a page that doesn't exist.
**Alternatives:** paid features or a request at launch — ruled out by the owner; a counter on a server — would mean
collecting data about users.

## 13. Codex through the user's own CLI, with its tools off (2026-12-30)
AiCheck runs `codex exec` with its own instructions file instead of the built-in ones, no user settings and no history.
Sign-in is `codex login`; AiCheck never sees the credentials, and API keys are removed from the environment.
**Why the tools are off:** Codex is an agent. With default settings it did run `ls /` when a text asked for it; with
the features in `CodexEngine.unwanted` off it has no shell. The read-only sandbox stays as a second barrier.
Codex refuses to start when told to turn off a feature it doesn't know, so AiCheck asks `codex features list` first.
**Speed:** 2-3 s for a sentence, against 7 s with the built-in instructions, which also made it answer the text.
**Models:** the list comes from `codex debug models`, because it changes often; "Automatic" leaves the choice to Codex.
**Open question:** OpenAI's Sign in with ChatGPT terms (https://openai.com/policies/sign-in-with-chatgpt-terms/) cover
apps that use a ChatGPT plan, but we found nothing official about apps that call `codex exec`. Check before publishing.

## 14. Apache License 2.0 (2026-12-30)
Chosen by the owner. **Why:** as free as MIT, plus an explicit patent grant. Compatible with everything the app contains.

## 15. An Xcode project next to SwiftPM (2026-12-30)
The owner distributes from Xcode: Archive → Distribute App → Direct Distribution signs with Developer ID and notarizes
without a separate certificate or password setup. The core and the offline models stay in the Swift package, which the
project uses, so there is one copy of the code. The project is generated from `project.yml`, but committed so that it opens
without XcodeGen. `scripts/release.sh` does the same from the command line.
