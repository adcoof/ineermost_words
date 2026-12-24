<p align="center">
  <img src="assets/branding/app_icon.png" width="160" alt="ineermost_words app icon">
</p>

<h1 align="center">ineermost_words（心语）</h1>

<p align="center">Make every conversation a flutter of the heart.</p>

<p align="center">
  An Android AI roleplay chat app with an experimental iOS build: bring your own API, build full character profiles, import/export V1/V2/V3 character cards, interact with a Live2D desktop pet, talk both ways with voice, and switch between Chinese and English UI.<br>
  By Sigborn Studio · <a href="https://www.sigborn.xyz">www.sigborn.xyz</a><br>
  中文文档：<a href="README.md">README.md</a>
</p>

<p align="center">
  <a href="https://ineermostwords.sigborn.xyz/">Promo page</a> ·
  <a href="https://adcoof.github.io/ineermost_words/">GitHub Pages mirror</a> ·
  <a href="https://github.com/adcoof/ineermost_words/releases/latest">GitHub APK</a> ·
  <a href="https://gitee.com/phantexdream/ineermost_words/releases">Gitee mirror</a>
</p>

---

## Features

### 💬 Conversations
- **Message avatars**: private and group chats show character/user avatars beside each bubble; group replies use the speaking character's avatar, and your own messages use your custom nickname and avatar
- Streaming typewriter replies (SSE) with instant stop/interrupt
- Full chat history stored locally in SQLite — nothing lost on restart
- **Multi-bubble replies**: one turn is split into up to 4 short messages that appear one after another, so it reads like a real person typing; if the model still writes one big block, the client falls back to splitting it automatically
- **Time awareness**: messages carry time anchors (`today 14:00`, `yesterday 21:35`, `3 days ago 09:12`), so the character won't call yesterday's event "just now"
- **Character grouping**: a horizontal avatar bar atop the chat list filters conversations per character (newest first)
- **WeChat-style timestamps**: a centered time separator appears automatically between messages more than 5 minutes apart
- **Per-chat voice mute**: a toggle in the chat bar silences read-aloud for that conversation only (independent of the global switch)
- **Per-chat background**: set a wallpaper for each conversation (pick → crop to the display area), fixed between the top bar and input bar, stays put when the keyboard appears, and can be reset anytime
- Character-bound sessions assemble prompts in a fixed order: persona → scenario → **cross-chat memory** → **what the character knows about you** → tag spec → few-shot examples → sliding window of the last 40 messages

### 👤 Characters
- Create manually, or **import SillyTavern V1/V2/V3 character cards** (PNG tEXt / JSON)
- Description, personality, scenario, first message and example dialogues are fully mapped; `nickname / creator / tags / system_prompt / post_history_instructions` are preserved
- **Full character profile**: identity, appearance, background, relationships, language style, interaction style, creator info and card prompts, edited in a three-tab **Basics / Profile / Advanced** editor
- **Card export**: V2/V3 JSON and PNG cards; unknown extensions and unrecognised fields are kept; lorebooks round-trip with the card; data-loss warnings before export
- **Version history**: automatic snapshot on save (up to 20 per character), with diff summary, restore and delete; artwork is not versioned
- **Alternate greetings and tags**: one main greeting plus multiple alternates, switchable in chat; tags for the library and export
- Character artwork displayed locally, with a 1:1 visual crop when uploading
- **Cross-chat memory**: the same character remembers across separate conversations — recent excerpts are injected into the prompt, and older history is condensed by an LLM into a first-person memory summary; globally toggleable in Settings
- **Memory documents + "You in their eyes"**: memories are organised into a sectioned document, plus a portrait of you written from the character's point of view. Open it by tapping the avatar in chat or from the character editor, and export as PNG / Word
- **Sticker library**: upload stickers for 14 moods (happy / angry / sad / amused / confused / shy / …), multiple per mood. When a reply carries an emotion, a matching sticker is sent automatically; near-miss moods borrow a close one (e.g. "crying" falls back to "sad")

### 🐾 Desktop Pet (Live2D)
- **Haru built in**: works out of the box — imported automatically on first launch and bound to new conversations; swap in your own model anytime
- Import `.moc3` model packs (zip), rendered offline via WebView + pixi-live2d-display
- `<emotion:happy>` / `<action:wave>` tags in replies drive expressions and motions in real time
- Keyword-based emotion fallback (e.g. "angry" in text still triggers the expression)
- Sentence-level lip sync (envelope animation during playback)

### 🎙 Voice (two-way)

| Direction | Engine |
|---|---|
| TTS (read-aloud) | **MiMo Cloud** (`mimo-v2.5-tts`, default) → Edge (free) → OpenAI-compatible → system engine, auto-fallback on failure |
| ASR (push-to-talk) | **MiMo Cloud** (`mimo-v2.5-asr`, default) → custom endpoint → on-device recognition, auto-fallback |

- Hold to talk; release to recognize and send directly; tap the mic during playback to interrupt
- **Voice Workshop**: design a custom voice from a one-line description (e.g. "a sweet, gentle young female voice") via MiMo `voicedesign` — preview, store multiple voices, and pick them alongside the built-in ones
- **Separate chat / TTS / ASR providers**: pick a different API profile for voice than for text chat — with DeepSeek for chat, TTS/ASR default to MiMo automatically and never send voice requests to a text-only provider
- **Per-engine API config**: the OpenAI TTS option and the ASR "custom endpoint" option each have their own base URL / key / model fields; the MiMo option can use a dedicated API profile (or auto-pick a MiMo profile)
- TTS input automatically strips `<tags>` — markup is never spoken
- Pipelined synthesis queue (sentence N+1 is synthesized while sentence N plays) for near-seamless continuity
- 9 MiMo voices plus custom workshop voices, speech rate 0.5–2.0×

### ⚙️ Settings
- **API providers**: any OpenAI-compatible endpoint (DeepSeek / Kimi / Qwen / Ollama / proxies / Xiaomi MiMo), with connection test
- **Interface language**: Follow System / 简体中文 / English, applied instantly and persisted
- **Voice**: TTS/ASR engine, voices, recognition language, optional dedicated cloud API endpoints
- **Cross-chat memory**: global toggle (on by default)
- **Appearance**: five complete themes — Deep Space (violet), Sakura Night, Glacier Blue, Mint, and Daylight (light) — each with a full palette and brightness, shown as preview cards and applied instantly
- **More**: studio website, version info

### 🎨 Interface
- Anime-tech styling with multiple switchable full themes (including one light theme)
- **Liquid glass**: the bottom navigation, chat app bar and input bar use real background blur with translucent gradient borders; chat bubbles use translucent fills (the scrolling list is never blurred per-item, keeping it smooth)
- **Narrow-screen layout**: at 360dp the chat bar moves secondary actions into a menu, keeps the context usage chip visible, prioritizes the character name in the title, and scales the pet overlay to reduce occlusion
- **Instant context usage**: opening a conversation pre-computes the context usage chip instead of waiting for the next send
- Splash transition page: icon + tagline + studio credit
- Bottom navigation: Chats / Workshop / Assets / Settings; pet models, artwork, stickers and voices live under Assets

## Recent Updates

- **v2.4.2**: the AI Character Workshop now supports a persistent custom creator system prompt (editable and resettable while preserving JSON and safety constraints); login JWTs now last 30 days instead of 24 hours; schema v22; 584 Flutter tests and 37 server tests passed
- **v2.4.1**: the app now fetches and displays server announcements on launch (filtered by platform/version, read state tracked per announcement id); fixed character memory batch deletion for documents without headings so each line can be selected and removed independently; new character illustration on the splash screen; schema v22; 581 tests
- **v2.4.0**: batch deletion for memories and messages; configurable reply count and length (global/character/conversation) with batch apply; web character card editor (login gate, local editing, cloud cards); opt-in cloud character cards with app sync (import/update/delete, reply setting conflict merge); schema v22; 578 tests
- **v2.3.0**: official accounts and login gate, user survey and usage stats, download gate, sticker fixes; schema v20; 517 tests
- **v2.2.1**: built-in character Yui now ships with 21 default stickers across 14 moods; new installs import them automatically and existing sticker sets are topped up without duplicates; schema v20; 516 tests
- **v2.2**: group member panel (mute / reorder / add / remove), Force Talk, all enabled members replying with 0–3 auto-banter turns, per-member API providers/models, group header avatars, and fixed speaker attribution; custom user nickname/avatar; built-in character Yui; Chinese/English UI with a language switch; launch announcement (GitHub/Gitee Star, QQ group, 7-day snooze); illustrated navigation icons; full memory storage, background layout, workshop content display and voice fallback fixes; schema v20; 516 tests
- **v2.1**: full character profiles, SillyTavern V1/V2/V3 import and V2/V3/PNG export with unknown-field preservation, automatic version snapshots, three-tab editor, alternate greetings, tags, profile token estimate, four-tab navigation and asset hub, 360dp narrow-screen layout, instant context usage on open, independent TTS/ASR API providers, and message avatars; schema v17; 471 tests
- **v2.0**: multi-character group chats (one speaker per turn, speaker names in bubbles) and chat branching (copy a message prefix into a new conversation, keeping participants and parent pointers); schema v16; 416 tests
- **v1.9**: keyword-triggered lorebook injection and on-demand long-term memory recall; lorebook import from SillyTavern `character_book`
- **v1.8**: removed the general-purpose Agent and focused on the AI character workshop
- **v1.3 series**: stickers, multi-bubble short replies, liquid-glass UI, memory documents with "You in their eyes" export, per-chat backgrounds and avatar cropping, built-in Haru pet, time awareness
- Fixes: background crop limited to 1:1 / "crop failed", background shrinking with the keyboard, replies still arriving as one big block when the model ignores the format, model-invented tags leaking into bubbles, portrait avatar crop frame landing off-screen

## Tech Stack

Flutter (Android minSdk 24; iOS 15+ experimental) · Riverpod 3 · Drift/SQLite · dio (hand-rolled SSE decoding) · just_audio · edge_tts / flutter_tts / speech_to_text / record · flutter_inappwebview + PixiJS + pixi-live2d-display · crop_your_image (cropping) · share_plus (export/share) · image / archive (image and OOXML processing)

## Getting Started

```bash
# Dependencies
flutter pub get

# Run (with a device/emulator connected)
flutter run

# Build a release APK
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk
```

Unsigned iOS IPA via GitHub Actions (macOS runner):

```text
Actions → Build unsigned iOS IPA → Run workflow
# Artifact: xinyu-ios-unsigned (.ipa + .sha256)
```

See [docs/ios-unsigned-build.md](docs/ios-unsigned-build.md). An unsigned IPA must
be re-signed with Sideloadly / AltStore / a personal Xcode team before installing.

> If Gradle runs out of memory (daemon OOM), see `android/gradle.properties` — JVM flags are tuned for 16 GB machines (`-Xmx4G`).

## Configuration

1. **Add an API provider**: Settings → API Providers → enter the base URL (e.g. `https://api.xxx.com/v1`, without `/chat/completions`) and key; connection test available
2. **Voice works out of the box**: TTS/ASR default to MiMo Cloud using a MiMo API profile automatically (decoupled from the chat model); switch engines and voices in Settings → Voice, or fill in dedicated endpoints for OpenAI TTS / custom ASR
3. MiMo platform notes (verified in practice):
   - Keys only work on `https://token-plan-cn.xiaomimimo.com/v1` (`api.xiaomimimo.com` returns 401)
   - The API key must match the selected gateway: on `401 Invalid API Key`, check that the profile's base URL and key belong to the same account
   - TTS uses `chat/completions` with an `audio` parameter (**not** `/audio/speech`); exactly 9 voices are available
   - Custom voices go through `mimo-v2.5-tts-voicedesign`: the description goes in the user message and the spoken text in the assistant message — no voice ID involved; two syntheses of the same description differ slightly (stochastic output)
   - ASR `content` must **not** contain any text parts — only `input_audio` is accepted
4. Edge free voices may be rejected by Microsoft's endpoint in some regions (403); the app then falls back automatically

## Project Structure

```
lib/
  app/          # MaterialApp, theme, splash, global providers
  core/         # unified exceptions, SSE decoder
    utils/      # time anchors, image compression, Word (.docx) writer, export/share
    widgets/    # liquid-glass widgets
  data/local/   # Drift database and table definitions
  features/
    chat/       # conversations, message list, input bar (push-to-talk), segment splitter, cross-chat memory, stickers, chat background
    characters/ # character cards, full profiles, SillyTavern import/export, version snapshots, lorebook, prompt assembly, memory documents, sticker library, image cropping
    assets/     # asset hub (pet / artwork / stickers / voices)
    pet/        # Live2D pet, WebView bridge, emotion→expression mapping, bundled Haru
    voice/      # TTS/ASR engine implementations, playback queue, Voice Workshop, voice settings
    settings/   # API providers, general app settings
assets/
  pet/          # pet WebView host, offline vendor libraries, bundled Haru model and its license
  branding/     # app icon and studio logo
```

## Testing

```bash
flutter analyze   # static checks
flutter test      # 516 cases: SSE/tag parsing, splitting and fallback, prompt budgets, sticker mapping, voice queue, auto-scroll, migrations, memory summarizer, lorebook recall, character profiles and versions, card import/export, PNG tEXt, voice providers, message avatars, group roster, auto-banter, per-member providers, bilingual UI, launch announcement, default character and stickers, background layout, …
```

## Acknowledgments & Copyright

- © Sigborn Studio (sigborn.xyz). The app name "ineermost_words / 心语" and icon assets are property of the studio.
- Pet rendering is based on [pixi-live2d-display](https://github.com/guansss/pixi-live2d-display) (MIT) and Live2D Cubism Core; **Powered by Live2D**. Cubism Core is used under the Live2D license (free for individuals and small revenue; please verify the terms before commercial use).
- The bundled default pet, Haru, is an official Live2D sample model distributed under the Live2D Sample Model License Agreement (see `assets/pet/HARU_LICENSE.txt`; the model is © Live2D).
- Character cards and model assets imported by users are the user's own responsibility; the app renders them locally only.
