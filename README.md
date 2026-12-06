# FloatingAI

A tiny, transparent, always-on-top chat window for macOS that talks to Google Gemini, and asks macOS to keep it out of screen recordings and live streams.

Drag it anywhere, fade it out, ask a question, and keep working. No browser tab, no Dock icon, no clutter on your stream (see [Capture hiding](#capture-hiding-read-this) for the important caveats).

> **Status:** early / experimental. Single-file Swift app, no dependencies.

---

## Table of contents

- [Features](#features)
- [Requirements](#requirements)
- [Quick start](#quick-start)
- [Configuration](#configuration)
- [Usage](#usage)
- [Capture hiding (read this)](#capture-hiding-read-this)
- [How it works](#how-it-works)
- [Troubleshooting](#troubleshooting)
- [Security and privacy](#security-and-privacy)
- [Roadmap](#roadmap)
- [Contributing](#contributing)
- [License](#license)

---

## Features

- **Floating panel**: borderless, translucent, stays above other windows, including fullscreen apps and across all Spaces.
- **Draggable and resizable**: grab any empty part of the window to move it.
- **Adjustable opacity**: slider in the header (25% to 100%).
- **Click-through mode**: let mouse clicks pass through the window to whatever is underneath.
- **Menu bar app**: no Dock icon; a ✨ menu bar item to show/hide, toggle click-through, or quit.
- **Gemini chat**: multi-turn conversation with history, via the Gemini REST API.
- **Configurable model**: change the model name at runtime from the settings (⚙︎) panel.
- **Excluded from capture (best effort)**: uses `NSWindow.sharingType = .none`.
- **Zero dependencies**: one `main.swift`, built with `swiftc`.

## Requirements

| Requirement | Details |
| --- | --- |
| macOS | 14 (Sonoma) or newer |
| Toolchain | Xcode Command Line Tools (`xcode-select --install`) |
| API key | A Gemini API key from [Google AI Studio](https://aistudio.google.com/) |
| Network | Outbound HTTPS to `generativelanguage.googleapis.com` |

## Quick start

```bash
# 1. Clone
git clone https://github.com/amitrockks/FloatingAI.git
cd FloatingAI

# 2. Build
swiftc main.swift -o FloatingAI -framework Cocoa

# 3. Run
GEMINI_API_KEY="your_key_here" ./FloatingAI
```

A ✨ icon appears in the menu bar and the floating window opens. Because you compiled it locally, Gatekeeper will not block it.

To keep it running after you close Terminal:

```bash
GEMINI_API_KEY="your_key_here" nohup ./FloatingAI >/dev/null 2>&1 &
```

## Configuration

| Setting | Where | Notes |
| --- | --- | --- |
| API key | `GEMINI_API_KEY` env var, or ⚙︎ in the app | The in-app value is saved to `UserDefaults` and takes priority over the env var. |
| Model | ⚙︎ in the app | Default: `gemini-4-hydrogen`. Saved to `UserDefaults`. |
| Opacity | Header slider | Not persisted between launches. |

### Choosing a model

Google retires and renames models regularly. If you see a "model not found" error, check the current list in the [Gemini API docs](https://aistudio.google.com/docs/latest-model) and paste the new ID into the Model field.

| Goal | Suggested model ID (as of December 2026) |
| --- | --- |
| Everyday use (default) | `gemini-4-hydrogen` |
| Hardest questions | `gemini-4-carbon` or `gemini-4-neon` |
| Fast and cheap | `gemini-3.5-flash-lite` |

## Usage

| Action | How |
| --- | --- |
| Send a message | Type and press **Return** |
| Move the window | Drag any empty area |
| Resize | Drag an edge or corner |
| Change opacity | Slider in the header |
| Clear the conversation | 🗑 button in the header |
| Open settings | ⚙︎ button in the header |
| Show / hide | ✨ menu bar item, then **Show / Hide** |
| Click-through | ✨ menu bar item, then **Click-through** (re-enable from the menu to interact again) |
| Quit | ✨ menu bar item, then **Quit** |

## Capture hiding (read this)

FloatingAI sets `sharingType = .none` on its window, which asks macOS not to include it in screen captures.

**This is not a guarantee.**

- It works with legacy capture paths.
- Since macOS 15 (Sequoia), apps that capture through **ScreenCaptureKit** may still include the window regardless of this flag. Many modern recorders and streaming tools use ScreenCaptureKit.
- Behavior can differ between OBS, QuickTime, Zoom, Google Meet, Discord, browser-based screen sharing, and so on.

**Always test before going live:**

1. Open your recording/streaming tool with the same capture source you'll use on stream.
2. Start a 10-second test recording with FloatingAI visible.
3. Play it back and confirm the window is absent.

**If it shows up**, capture a specific window or application instead of the entire display (for example, "Window Capture" in OBS). The overlay isn't part of the captured window, so it won't appear. Alternatively, use a second display for the overlay and capture only the first.

## How it works

```
┌──────────────┐   SwiftUI    ┌───────────────┐  HTTPS   ┌─────────────┐
│ FloatingPanel│◄────────────►│   ChatModel   │─────────►│ Gemini API  │
│  (NSPanel)   │  bindings    │ (history,     │  JSON    │ generate    │
└──────────────┘              │  settings)    │◄─────────│ Content     │
        ▲                     └───────────────┘          └─────────────┘
        │ AppDelegate: window config + menu bar item
```

- **`FloatingPanel`**: an `NSPanel` subclass (borderless, non-activating, `level = .floating`) that can still become key so the text field accepts input.
- **`ChatModel`**: a `@MainActor` `ObservableObject` holding messages and settings, which calls `POST /v1beta/models/{model}:generateContent` with the key sent in the `x-goog-api-key` header.
- **`ChatView`**: SwiftUI interface over an `NSVisualEffectView` blur background.
- **`AppDelegate`**: builds the panel, applies the capture-exclusion flag, and wires up the menu bar item.

## Troubleshooting

| Symptom | Likely cause and fix |
| --- | --- |
| `no such file or directory: ./FloatingAI` | The build failed. Fix the compiler error shown above that line and rebuild. |
| "call to main actor-isolated initializer…" | Use the latest `main.swift`. Startup code must run inside `MainActor.assumeIsolated { }`. |
| `404` / "model not found" | The model was renamed or retired. Update the Model field in ⚙︎. |
| `400` / `403` with an API key message | The key is missing, wrong, or restricted. Re-enter it in ⚙︎. |
| `429` | Rate limit or quota reached. Wait, or switch to a lighter model. |
| Can't type in the window | Click inside the text field first. The panel must become key window to receive keystrokes. |
| Window still visible in recordings | See [Capture hiding](#capture-hiding-read-this). Use window capture instead of display capture. |
| Can't click anything | Click-through is on. Turn it off from the ✨ menu. |
| Window vanished | Choose **Show / Hide** from the ✨ menu. |

## Security and privacy

- **Your API key** is stored in plaintext in `UserDefaults` if you enter it via the ⚙︎ field. Prefer the `GEMINI_API_KEY` env var on shared machines. Moving storage to the Keychain is on the [roadmap](#roadmap).
- **Never commit your key.** If one leaks, revoke it immediately in Google AI Studio.
- **Your messages** are sent to Google's Gemini API. Do not paste anything you wouldn't send to a third-party service. Review Google's API data-use terms for your account type.
- The app makes no other network requests and collects no telemetry.

## Responsible use

Make sure you follow the rules of any platform, workplace, school, or exam you use this in. Hiding a window from a recording is meant for keeping your own streams clean and private, not for getting around rules that require you to disclose or avoid AI assistance.

## Roadmap

- [ ] Store the API key in the macOS Keychain
- [ ] Global hotkey to show/hide (and to enable click-through)
- [ ] Persist window position, size, and opacity
- [ ] Streaming responses
- [ ] Markdown and code-block rendering with a copy button
- [ ] Screenshot attach / "ask about my screen"
- [ ] Voice input
- [ ] Package as a signed `.app` bundle with an Xcode project
- [ ] Alternative providers (OpenAI-compatible, local models)

## Contributing

Issues and pull requests are welcome.

1. Fork the repo and create a branch: `git checkout -b feature/my-change`
2. Keep changes focused and the app dependency-free where possible.
3. Verify it builds: `swiftc main.swift -o FloatingAI -framework Cocoa`
4. Open a PR describing what changed and how you tested it, including which capture tool you tested with if you touched capture behavior.

## License

Copyright (c) 2026 amitrockks. All Rights Reserved.

This software and its source code are proprietary and confidential. Unauthorized copying, modification, distribution, or use of this software, via any medium, is strictly prohibited without the express written permission of the copyright holder.

## Disclaimer

Not affiliated with or endorsed by Google. "Gemini" is a trademark of Google LLC.
