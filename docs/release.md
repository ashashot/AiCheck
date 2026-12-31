# First public release

## Before publishing

Each of these needs the owner's decision or account:

- [x] License: Apache-2.0.
- [x] Personal e-mail in the commit history: replaced with the GitHub noreply address.
- [x] Claude and Codex: the subscription stays (decisions 2 and 13).
- [ ] Read and accept Anthropic's Commercial Terms, which their rules ask of a product that runs Claude Code.
- [x] Stripe Payment Link in `AiCheckDonationURL`, `Resources/Info.plist`.
- [x] The signed and notarized app: `AiCheck.xcodeproj` → Product → Archive → Distribute App → Direct Distribution.
      Or `scripts/release.sh`, see the top of that script.
- [ ] Publish the release: text in `docs/releases/`, file `build/AiCheck-VERSION.zip`.
