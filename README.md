# AiCheck

A menu bar app for macOS that corrects the text you select. Select text in any app, press
<kbd>⌃⌥F</kbd>, and the selection is replaced with the corrected version.

- **Presets:** Fix errors, Friendly, Professional.
- **Popup (optional):** review the result, switch the preset, regenerate, copy or replace.
- **Built-in correction:** Fix errors works offline for Russian, nothing to install.
- **Models for new tones and other languages:** Claude or Codex through your subscription, any Ollama
  model on this Mac, or Gemma, which AiCheck downloads itself (3.1 GB, free, offline).
- **Wrong keyboard layout (optional):** notices "ghbdtn" typed instead of "привет" and plays a sound, or fixes the
  word and switches the layout as you type.
- **Undo:** press the shortcut twice quickly to get the original text back.

## Download

Get the app from the [latest release](https://github.com/ashashot/AiCheck/releases/latest). It is signed and notarized by Apple.

## Requirements

- macOS 26 or later on a Mac with Apple silicon.
- For Claude: [Claude Code](https://claude.com/claude-code), signed in with your own Claude
  subscription or Anthropic API account. AiCheck runs it unmodified and never sees your credentials.
- For Codex: the [Codex CLI](https://developers.openai.com/codex/cli), signed in with ChatGPT.
- For Gemma: nothing but the download from AiCheck Settings, and about 3.5 GB of free memory.
- For Ollama: [Ollama](https://ollama.com) running, with at least one model installed.

## Build and run

The first build downloads the engine and models (about 1.2 GB) and needs [uv](https://docs.astral.sh/uv/).

```sh
scripts/build-app.sh      # builds build/AiCheck.app
open build/AiCheck.app
```

Or in Xcode 27: run `scripts/fetch-engines.sh` and `scripts/fetch-models.sh` once, put
`DEVELOPMENT_TEAM = <your team ID>` into `Config/Local.xcconfig`, and open `AiCheck.xcodeproj`.

On first launch allow AiCheck in System Settings → Privacy & Security → System & App Protection Override
(called Accessibility before macOS 27.3).
It needs this to press ⌘C and ⌘V for you.

## Test

```sh
scripts/test.sh                                          # unit tests
AICHECK_LIVE=claude scripts/test.sh --filter Live        # asks real models
AICHECK_LIVE=codex scripts/test.sh --filter Live
AICHECK_LIVE=qwen3.5:4b-mlx scripts/test.sh --filter Live
AICHECK_GEMMA=path/to/model.gguf scripts/test.sh --filter Gemma
```

## Keys in the popup

| Key | Action |
| --- | --- |
| Return | Replace the selection |
| ⌘R | Regenerate |
| ⇧⌘C | Copy |
| Esc | Close without changes |

## Known limits

- A wrong layout is recognized for languages macOS has a spelling dictionary for, and not for a single short word.
- The replacement is plain text: bold, links and other formatting inside the selection are lost.
- Undo uses the app's own ⌘Z. If you typed after the correction, the original goes to the clipboard instead.
- Password fields and apps that block copying can't be corrected.
- Small local models miss some errors that Claude catches.

## Why it is open

AiCheck reads the text you select and, if you turn on the layout help, the keys you type. You shouldn't have to take
anyone's word for what happens to them, so the code is open: read it, build it yourself, change it.
AiCheck collects no data about you. The number of corrections it keeps to decide when to ask for support
never leaves your Mac.

The text you select goes only to the engine you choose. The built-in correction, Gemma and Ollama models run on your Mac
(except the ones Ollama itself runs in its cloud). Claude and Codex send the text to Anthropic and OpenAI.

## Support

AiCheck is free, and nothing in it is locked behind a payment. If it saves you time, you can support its development:
[make a donation](https://donate.stripe.com/28EaEPgGX7bd7XFaDZ0Jq09), or choose Support AiCheck in the menu bar menu or in
Settings.

## License

AiCheck is licensed under the [Apache License 2.0](LICENSE). The built app also contains
[ONNX Runtime](https://github.com/microsoft/onnxruntime) and [llama.cpp](https://github.com/ggml-org/llama.cpp) (MIT),
[SAGE](https://huggingface.co/ai-forever/sage-fredt5-distilled-95m) (MIT) and
[Proofbird](https://huggingface.co/proofbird/gector-bert-ru) (Apache 2.0, with a verb list under CC BY-SA).
Their license texts are inside the app, in `Contents/Resources`.

AiCheck is an independent project, not made or endorsed by Anthropic, OpenAI, Ollama or Google.
