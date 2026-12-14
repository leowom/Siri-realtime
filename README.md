# Siri-realtime

[![CI](https://github.com/LeoBernazzoli/Siri-realtime/actions/workflows/ci.yml/badge.svg)](https://github.com/LeoBernazzoli/Siri-realtime/actions/workflows/ci.yml)

**GPT Voice** is an iPhone voice assistant that holds a spoken conversation with OpenAI's Realtime
model over WebRTC and works a GoHighLevel CRM while you talk: it finds contacts, books
appointments, moves deals and sends messages.

<p align="center">
  <img src="docs/images/home.jpg" width="260" alt="Main screen with the connection status, the waveform and the microphone button">
  &nbsp;&nbsp;&nbsp;
  <img src="docs/images/settings.jpg" width="260" alt="Settings screen with the voice picker and custom instructions">
</p>

## The problem

Siri takes one command at a time and can't reach the tools a sales team works in. A sales rep
walking between meetings wants to ask when a client is free on Thursday, book the slot and move
the deal to the next stage, by voice and without opening the CRM.

GPT Voice is built for that:

- **A real conversation.** Audio streams over WebRTC to a speech-to-speech model, with no
  separate speech-to-text and text-to-speech steps, so replies come back fast and you can talk
  over the assistant to interrupt it.
- **CRM actions by voice.** The model can call 24 GoHighLevel functions for contacts, calendars,
  pipelines, tasks and messages.
- **One press to start.** The assistant starts from a Home Screen quick action or the
  `gptvoice://activate` link, which a Shortcut can open from the Action Button.

## How it works

```mermaid
sequenceDiagram
    autonumber
    participant App as iOS app (SwiftUI)
    participant API as Backend (FastAPI)
    participant OAI as OpenAI Realtime API
    participant GHL as GoHighLevel

    App->>API: POST /api/realtime/session (SDP offer, voice, instructions)
    API->>OAI: POST /v1/realtime/calls (offer, session config, API key)
    OAI-->>API: SDP answer
    API-->>App: SDP answer
    Note over App,OAI: WebRTC: microphone and reply audio on media tracks,<br/>JSON events on the oai-events data channel
    OAI-->>App: response.done with a function call
    App->>API: POST /api/ghl/execute
    API->>GHL: REST request
    GHL-->>API: Result
    API-->>App: Result
    App->>OAI: function_call_output, then response.create
```

- **The API key stays on the server.** The app holds no OpenAI key or token. The backend relays
  the app's SDP offer and adds the session config: model, voice, instructions, voice activity
  detection and tools. After that handshake, audio flows directly between the phone and OpenAI.
- **The backend runs the tools.** When the model calls a function, the app forwards the call to
  the backend, which runs it against the GoHighLevel API with its own credentials. The app hands
  the result back to the model, which carries on talking.
- **Hands-free turn taking.** Voice activity detection on OpenAI's side decides when you have
  finished speaking, so there is no push-to-talk.
- **Protocol code you can test without a phone.** Event parsing, function-call extraction and
  backend requests live in `GPTVoiceCore`, a Foundation-only Swift package with its own tests.
  The app target keeps the WebRTC, audio session and SwiftUI code.

| Path | Contents |
| --- | --- |
| `GPTVoice/GPTVoice/` | The SwiftUI app: views, view model, WebRTC and audio services |
| `GPTVoice/GPTVoiceCore/` | Swift package for the Realtime protocol and the backend API, with tests |
| `GPTVoice/Config/GPTVoice.xcconfig` | App build settings, including the backend URL |
| `backend/main.py` | FastAPI routes |
| `backend/ghl_tools.py` | The 24 GoHighLevel functions offered to the model |
| `backend/ghl_service.py` | GoHighLevel API client |
| `.github/workflows/ci.yml` | Lint, tests, a Docker check and the iOS build |

## Quickstart

You need macOS with Xcode 26 or later, Python 3.11 or 3.12, and an OpenAI API key. GoHighLevel
credentials are optional: without them the assistant still talks, but has no CRM functions.

### 1. Start the backend

```bash
git clone https://github.com/LeoBernazzoli/Siri-realtime.git
cd Siri-realtime/backend
python3.12 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env
```

Set `OPENAI_API_KEY` in `backend/.env`. For the CRM functions, also set `GHL_API_KEY` and
`GHL_LOCATION_ID`. Then start the server:

```bash
uvicorn main:app --port 8000
```

`curl http://localhost:8000/health` should return `{"status":"healthy","version":"1.0.0"}`.
FastAPI serves interactive API docs at <http://localhost:8000/docs>.

With Docker instead, create `backend/.env` the same way and run `docker compose up --build` from
the repository root.

### 2. Run the app

From the repository root:

```bash
open GPTVoice/GPTVoice.xcodeproj
```

Choose the **GPTVoice** scheme and an iPhone simulator, then run it. Xcode downloads the WebRTC
package on the first build. Tap the microphone and start talking: the Simulator uses your Mac's
microphone.

The app calls the backend at the `BACKEND_URL` build setting. `GPTVoice/Config/GPTVoice.xcconfig`
sets it to `http://localhost:8000`, which reaches the backend from step 1 because the Simulator
shares your Mac's network.

### 3. Run it on an iPhone (optional)

An iPhone can't reach `localhost` on your Mac, so point the app at an address it can reach:

1. Start the backend on every network interface, not only localhost:
   `uvicorn main:app --host 0.0.0.0 --port 8000`.
2. Create `GPTVoice/Config/Local.xcconfig`, which git ignores, with your Mac's local hostname
   (System Settings > General > Sharing shows it):

   ```
   BACKEND_URL = http:/$()/your-mac.local:8000
   ```

   The empty `$()` stops `//` from starting an xcconfig comment. A deployed backend works the same
   way: `BACKEND_URL = https:/$()/voice.example.com`.
3. In Xcode, choose your team under Signing & Capabilities, then run on the iPhone. If Xcode
   reports that the bundle identifier is taken, change it to one of your own. When iOS asks, allow
   access to the local network.

The iPhone and the Mac need to be on the same network.

### Configuration

The backend reads these settings from the environment or from `backend/.env`:

| Variable | Default | Purpose |
| --- | --- | --- |
| `OPENAI_API_KEY` | required | Key for the Realtime API |
| `OPENAI_MODEL` | `gpt-realtime-2.1` | Realtime model |
| `DEFAULT_VOICE` | `alloy` | Voice when the app doesn't choose one |
| `ASSISTANT_INSTRUCTIONS` | sales assistant prompt | Instructions for the model. Custom instructions set in the app take precedence. |
| `TRANSCRIPTION_MODEL` | `whisper-1` | Transcribes what you say, for the on-screen transcript |
| `VAD_THRESHOLD`, `VAD_PREFIX_PADDING_MS`, `VAD_SILENCE_DURATION_MS` | `0.5`, `300`, `500` | Voice activity detection |
| `GHL_API_KEY`, `GHL_LOCATION_ID` | unset | GoHighLevel private integration key and location. The CRM functions need both. |
| `ALLOWED_ORIGINS` | `*` | Comma-separated CORS origins |

| Endpoint | Purpose |
| --- | --- |
| `POST /api/realtime/session` | Takes the app's SDP offer, with `voice` and `instructions` as query parameters, and returns OpenAI's SDP answer |
| `POST /api/realtime/token` | Mints an ephemeral client secret for clients that connect to OpenAI themselves |
| `POST /api/ghl/execute` | Runs a GoHighLevel function the model called |
| `GET /api/config` | Voices and defaults |
| `GET /api/ghl/status` | Whether GoHighLevel is configured |
| `GET /health` | Liveness check |

## Tests

Backend, with OpenAI and GoHighLevel mocked:

```bash
cd backend
pip install -r requirements-dev.txt
pytest
ruff check . && ruff format --check .
```

The 96 tests cover the call relay and its multipart request to OpenAI (the SDP offer and the
session config), token minting, every GoHighLevel tool's schema and dispatch, the GoHighLevel
client's requests, and error handling.

Swift package, without a simulator:

```bash
cd GPTVoice/GPTVoiceCore
swift test
```

The 27 tests cover the session handshake (the request that carries the SDP offer and the checks
on the SDP answer), event parsing against a full GA conversation turn, function-call extraction
and the function-call requests. SwiftLint
(`swiftlint --strict`) and SwiftFormat (`swiftformat --lint .`) check the Swift code from the
repository root.

CI runs all of this on every pull request, along with a Docker Compose health check and an iOS
Simulator build on macOS.

## Limitations

- **Not tried against the live API.** Each step of the voice flow is covered by tests with
  mocked services: the app's offer request, the backend's call to OpenAI's `/v1/realtime/calls`,
  the SDP answer and the GA events the app reads. None of it has been run against the real
  Realtime API.
- **The backend has no authentication.** Anyone who can reach it can start calls on your OpenAI
  key and run CRM functions. Run it on your own machine or a private network, or put it behind an
  authenticating proxy.
- **CRM actions run without a confirmation step.** The default instructions tell the model to
  confirm bookings out loud, but the app runs every function the model calls.
- **The `gptvoice://activate` link starts the assistant only when it launches the app.** If the
  app is already running, the link brings it to the front without starting a conversation. The
  Home Screen quick action works in both cases.
- **Each conversation starts fresh.** Nothing is kept between sessions.
- **`whisper-1` has a shutdown date.** OpenAI retires it on 2027-02-26. Before then, set
  `TRANSCRIPTION_MODEL` to a model the Realtime API supports for input transcription.

## License

MIT. See [LICENSE](LICENSE).
