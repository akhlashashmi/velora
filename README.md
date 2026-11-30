# Velora

> ### ⚠️ Experimental Project
> **An experimental project exploring the capabilities and integration of the Gemini 3.8 Live API in a Flutter application.**

---

## 🌟 Overview

**Velora** is an experimental, cutting-edge Flutter mobile application designed to explore the frontier of real-time, low-latency conversational AI. Powered directly by Google's **Gemini 3.8 Multimodal Live API** via bidirectional WebSockets, Velora enables fluid, human-like voice conversations with instantaneous turn-taking, barge-in voice interruption, dynamic emotional speech delivery, and native Android assistant integration.

Unlike traditional voice bots that rely on chained Speech-to-Text (STT) ➔ Large Language Model (LLM) ➔ Text-to-Speech (TTS) pipelines, Velora streams raw PCM audio directly to and from Gemini's multimodal live audio endpoint, unlocking unprecedented speed, natural inflections, and seamless conversational flow.

---

## ✨ Key Features

### 🎙️ 1. Gemini 3.8 Live Bidirectional Streaming
- **Direct WebSocket Communication**: Streams live audio directly to `wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent` with minimal round-trip latency.
- **High-Fidelity Audio Pipeline**:
  - **Uplink**: 16 kHz 16-bit linear PCM microphone capture streaming live chunks to Google's server.
  - **Downlink**: 24 kHz linear PCM audio stream parsed from binary server frames and played back in real-time via low-latency buffer queues (`flutter_pcm_sound`).
- **Reactive Visualizer & Glowing Orb**: Visual feedback reacting to audio amplitudes and assistant states (`idle`, `connecting`, `listening`, `thinking`, `speaking`).

### 🛑 2. Real-Time Barge-In & Voice Interruption
- **Instant Interruption**: Interrupt the AI assistant mid-sentence simply by speaking or tapping.
- **Zero-Latency Buffer Purge**: Immediately cancels playback and flushes buffered audio packets upon user turn detection, preventing unnatural speech overlaps.
- **Echo & Duplex Management**: Configurable half-duplex echo protection or full barge-in mode accessible directly in settings.

### 🎭 3. AI Persona Architect
- **Expressive Prompt-Driven Creation**: Simply answer *"How would you like your AI assistant to behave?"* — the built-in Gemini Flash architect automatically synthesizes a complete, nuanced persona.
- **Dynamic Voice & Tone Matching**: Automatically pairs the persona with the ideal voice profile from 30+ voices and embeds calibrated vocal directions (cadence, warmth, formality, emotional delivery) into the system prompt.
- **Seamless Live Replacement**: Generated persona details populate directly into the active fields without confusing nested dialogs or boxes.
- **Full Manual Mode**: Granular control to edit persona name, description, custom system instructions, and voice assignments.

### 🗣️ 4. 30+ Curated Voice Profiles
- **Extensive Voice Library**: Complete access to 30 distinct Gemini Live voices across Male and Female categories (Puck, Charon, Fenrir, Kore, Aoede, Leda, and more).
- **Vocal Descriptors**: Each voice profile includes timbre, personality tags, and character descriptions to suit any role from a patient tutor to a witty companion.

### 🤖 5. Native Android Default Assistant Integration
- **System-Level Assistant Support**: Fully integrated with Android's `VoiceInteractionService` and `VoiceInteractionSessionService`.
- **Hardware & Gesture Triggers**: Set Velora as your device's default digital assistant to trigger it via home-button long-press or corner-swipe gestures.
- **Direct Settings Deep-Link**: Quick one-tap access to Android's default assistant settings screen.

### 📊 6. Developer Telemetry & Live Diagnostics
- **Real-Time Diagnostic Console**: Live event viewer streaming WebSocket handshakes, setup messages, audio chunk rates, latency measurements, and error states.
- **Live API Key Checker**: Integrated verification tool that performs an authenticated round-trip check to Google AI endpoints to confirm key validity and quota status.

### 🎨 7. Modern, Focused Executive UI
- **Single-Line Settings Alignment**: Clean horizontal layout pairing titles on the left with right-aligned values and status subtitles.
- **Distraction-Free Aesthetics**: Eliminates redundant chevron arrows, outer container boxes, and nested cards for a polished, native appearance.
- **Adaptive Theming**: Seamless switching between professional dark and light themes with tailored semantic tokens (`AppColors`).
- **Smooth Micro-Interactions**: Fluid transitions and state feedback powered by `flutter_animate`.

### 💾 8. Persistent Conversation History
- **Automatic Saving**: Every call is written to an on-device SQLite database (drift) as it happens, so transcripts survive an app restart or a call that ends abruptly.
- **Browse & Search**: The history screen groups saved conversations by date and searches across the full text of every past turn.
- **Review & Export**: Open any past conversation to re-read it, re-export it as Markdown, or delete it individually or all at once.

---

## 🏗️ Architecture & Technology Stack

| Component | Technology | Description |
| :--- | :--- | :--- |
| **Framework** | Flutter (Dart 3.x) | Cross-platform client with material and custom UI components |
| **Live Audio Model** | `models/gemini-3.8-live` | Real-time bidirectional voice streaming over WebSockets |
| **Utility AI Model** | `gemini-flash-lite-latest` | Fast persona generation and conversation suggestions |
| **State Management** | `flutter_riverpod` + code generation | Reactive, decoupled state across session, audio, and settings |
| **Audio Input** | `record` | Low-latency 16 kHz 16-bit linear PCM microphone capture |
| **Audio Output** | `flutter_pcm_sound` | High-performance 24 kHz raw PCM audio playback sink |
| **Networking** | `web_socket_channel` | Persistent bidirectional WebSocket connection |
| **Routing** | `go_router` | Declarative routing with custom page transitions |
| **Security** | `flutter_secure_storage` | Secure on-device encryption for API credentials |
| **Local Storage** | `drift` (SQLite) | Persisted conversation history with search across saved transcripts |
| **Typography & Motion** | `google_fonts` & `flutter_animate` | Typography (Inter & Poppins) and smooth micro-interactions |

---

## 📁 Project Structure

```
lib/
├── app.dart                       # App entry widget & theme setup
├── main.dart                      # App bootstrapping and initialization
├── router.dart                    # GoRouter configuration and route transitions
├── data/
│   ├── database.dart              # Drift (SQLite) schema: conversations & their turns
│   └── conversation_repository.dart # Save, search, re-export and delete saved history
├── models/
│   ├── app_settings.dart          # Configuration data models
│   ├── persona.dart               # Persona and personality models
│   ├── session_state.dart         # Live call and audio session states
│   └── voice_profile.dart         # Gemini Live voice definitions (30+ voices)
├── providers/
│   ├── history_provider.dart      # Database handle and saved-conversation streams
│   ├── session_provider.dart      # Manages live call lifecycle, audio streams & events
│   ├── settings_provider.dart     # Persisted settings, API key, and theme state
│   └── voice_provider.dart        # Voice and persona selection state
├── screens/
│   ├── api_key_screen.dart        # Secure Gemini API key configuration
│   ├── conversation_detail_screen.dart # One saved conversation, with export & delete
│   ├── conversation_history_screen.dart # Searchable list of saved conversations
│   ├── create_persona_screen.dart # AI Persona Architect & Manual Setup
│   ├── home_screen.dart           # Primary voice interface with glowing orb & controls
│   ├── language_selection_screen.dart # Language selection screen
│   ├── logs_screen.dart           # Real-time diagnostic console & telemetry
│   ├── persona_selection_screen.dart  # Persona manager & selector
│   ├── settings_screen.dart       # Modern single-line settings dashboard
│   ├── theme_screen.dart          # Dark/Light/System theme selector
│   └── voice_selection_screen.dart    # Comprehensive 30+ voice audition gallery
├── services/
│   ├── app_logger.dart            # In-memory circular log buffer for diagnostics
│   ├── assistant_service.dart     # Android default digital assistant platform channels
│   ├── audio_service.dart         # Low-level PCM recording and playback controller
│   ├── gemini_api_checker.dart    # Real-time API key validation service
│   ├── gemini_live_service.dart   # Gemini 3.8 Live WebSocket bidirectional protocol
│   ├── persona_generator_service.dart # Flash-lite powered persona synthesizer
│   └── suggestion_service.dart    # Context-aware speech suggestions
├── theme/
│   └── app_colors.dart            # Semantic color palette for dark and light modes
└── widgets/
    ├── app_snackbar.dart          # Custom feedback notifications
    ├── audio_wave_bar.dart        # Audio activity wave visualizer
    ├── glowing_orb.dart           # Multi-layered pulsating orb responsive to speech
    ├── mic_button.dart            # Interactive tactile microphone control
    └── settings_tile.dart         # Single-line horizontal settings tile
```

---

## 🚀 Getting Started

### Prerequisites
- **Flutter SDK**: `>= 3.12.2` (Dart `>= 3.0`)
- **Google Gemini API Key**: Obtainable from [Google AI Studio](https://aistudio.google.com/). Ensure your project has access to Gemini Live / Multimodal endpoints.
- **Device / Emulator**: An Android or iOS device with microphone permissions enabled.

### Installation

1. **Clone the repository**:
   ```bash
   git clone https://github.com/akhlashashmi/velora.git
   cd velora
   ```

2. **Install dependencies**:
   ```bash
   flutter pub get
   ```

3. **Run the application**:
   ```bash
   flutter run
   ```

4. **Configure your API Key**:
   - Navigate to **Settings** ➔ **Gemini API Key**.
   - Paste your Gemini API key from Google AI Studio.
   - Tap **Save Key**. The app will immediately run a live connection test to verify network access and authentication.

> **Note (web builds):** conversation history is stored in a local SQLite database. Mobile and desktop builds bundle it automatically; a web build additionally needs `sqlite3.wasm` and `drift_worker.js` copied into `web/` for drift to start.

---

## 🧪 Testing & Verification

Velora includes comprehensive automated test suites and strict static analysis:

```bash
# Run static analysis
flutter analyze

# Run all unit and widget tests
flutter test

# Build debug APK
flutter build apk --debug
```

---

## 📄 License & Disclaimer

This project is experimental and developed for research and exploration of the Gemini 3.8 Multimodal Live API in mobile applications. All trademarks and brand names belong to their respective owners.
