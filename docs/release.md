# First public release

## Before publishing

Each of these needs the owner's decision or account:

- [ ] License: MIT or Apache-2.0. Add `LICENSE`.
- [ ] Personal e-mail in the commit history: replace it before the first push, afterwards it is too late.
- [ ] Claude and Codex: keep, or offer an API key instead of the subscription sign-in (decisions 2 and 13).
      Then update Requirements and Models in the README and the text below.
- [ ] Stripe Payment Link in `AiCheckDonationURL`, `Resources/Info.plist`. Without it, remove Support from the README:
      the app hides the menu item it describes.
- [ ] Apple Developer ID and notarization. Without them macOS blocks the downloaded app; publishing only the code is fine.
- [ ] Fill in the two links below.

## Text of the release page (draft)

# AiCheck 1.6.0
Fix the text you select, in any app on your Mac.
Select text, press ⌃⌥F, and the selection is replaced with the corrected version.

- Presets: Fix errors, Friendly, Professional.
- Built-in Russian correction, offline, nothing to install.
- Other languages and new tones: Ollama on your Mac, or Gemma, which AiCheck downloads once (3.1 GB, free, offline).
- Optional layout help: notices text typed in the wrong keyboard layout and fixes it.
- Undo: press the shortcut twice quickly.

Requires macOS 26 or later on Apple silicon. AiCheck needs your permission to copy and paste for you: Accessibility,
or System & App Protection Override since macOS 27.3.

Free and open source. The code is on GitHub: read it, build it, change it. [link]
Known limits: see README. [link]
