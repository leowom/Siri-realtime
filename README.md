# GPT Voice - Siri Replacement for iPhone 16

A native iOS app that leverages OpenAI's Realtime API via WebRTC to provide a voice assistant experience, designed for iPhone 16 Action Button activation.

## Features

- **Instant activation** via Action Button or app shortcut
- **Natural conversation** with interruption support
- **Low latency** (~100-200ms response time via WebRTC)
- **Secure** - API keys stored server-side with ephemeral tokens
- **Battery efficient** when idle
- **Beautiful UI** with real-time audio visualization

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                        iPhone 16                            │
├─────────────────────────────────────────────────────────────┤
│  Action Button → App Launch → WebRTC Connection             │
│  Microphone → Audio Track → OpenAI Realtime API             │
│  Speaker ← Audio Track ← GPT-4o Realtime                    │
└─────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────┐
│                      Backend Server                         │
│  POST /api/realtime/token - Returns ephemeral tokens        │
└─────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────┐
│                   OpenAI Realtime API                       │
│  WebRTC, VAD, GPT-4o Realtime, Audio Processing            │
└─────────────────────────────────────────────────────────────┘
```

## Project Structure

```
Siri-realtime/
├── backend/                    # Python FastAPI backend
│   ├── main.py                # API endpoints
│   ├── config.py              # Configuration
│   ├── requirements.txt       # Python dependencies
│   ├── Dockerfile            # Container config
│   └── .env.example          # Environment template
│
├── GPTVoice/                   # iOS App
│   ├── GPTVoice/
│   │   ├── App/
│   │   │   ├── GPTVoiceApp.swift
│   │   │   └── AppDelegate.swift
│   │   ├── Services/
│   │   │   ├── RealtimeService.swift    # WebRTC connection
│   │   │   ├── AudioService.swift       # Audio session
│   │   │   └── TokenService.swift       # Backend API
│   │   ├── ViewModels/
│   │   │   └── VoiceAssistantViewModel.swift
│   │   ├── Views/
│   │   │   ├── VoiceAssistantView.swift
│   │   │   └── WaveformView.swift
│   │   ├── Utilities/
│   │   │   ├── HapticManager.swift
│   │   │   ├── Constants.swift
│   │   │   └── Logger.swift
│   │   └── Resources/
│   │       ├── Info.plist
│   │       └── Assets.xcassets/
│   └── GPTVoice.xcodeproj/
│
├── docker-compose.yml          # Docker setup
└── README.md
```

## Setup Instructions

### 1. Backend Setup

```bash
cd backend

# Create environment file
cp .env.example .env

# Add your OpenAI API key
echo "OPENAI_API_KEY=sk-your-key-here" >> .env

# Option A: Run with Python
pip install -r requirements.txt
python main.py

# Option B: Run with Docker
cd ..
docker-compose up -d
```

The backend will be available at `http://localhost:8000`.

### 2. iOS App Setup

1. Open `GPTVoice/GPTVoice.xcodeproj` in Xcode 15+
2. Add WebRTC dependency:
   - File → Add Package Dependencies
   - Search for `https://github.com/nicwise/AiortcTest-WebRTC-swift-package`
   - Or use CocoaPods: `pod 'GoogleWebRTC'`
3. Update `Info.plist` with your backend URL:
   ```xml
   <key>BackendURL</key>
   <string>https://your-server.com</string>
   ```
4. Select your development team
5. Build and run on your iPhone 16

### 3. Action Button Setup

1. On your iPhone 16, go to **Settings → Action Button**
2. Select **Shortcut**
3. Create a new shortcut:
   - Add "Open App" action
   - Select "GPT Voice"
4. Alternatively, use **App** directly if available in iOS 18.2+

## API Endpoints

### POST /api/realtime/token

Get an ephemeral token for WebRTC connection.

**Request:**
```json
{
  "user_id": "optional-user-id",
  "voice": "alloy",
  "instructions": "Custom instructions..."
}
```

**Response:**
```json
{
  "token": "ephemeral-token",
  "expires_at": 1704067200,
  "model": "gpt-4o-realtime-preview-2024-12-17",
  "voice": "alloy"
}
```

### GET /api/config

Get available configuration options.

### GET /health

Health check endpoint.

## Voice Options

- `alloy` - Neutral and balanced
- `echo` - Warm and engaging
- `fable` - Expressive and dramatic
- `onyx` - Deep and authoritative
- `nova` - Friendly and upbeat
- `shimmer` - Clear and precise

## Configuration

### Backend Environment Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `OPENAI_API_KEY` | Your OpenAI API key | Required |
| `HOST` | Server host | `0.0.0.0` |
| `PORT` | Server port | `8000` |
| `DEFAULT_VOICE` | Default voice | `alloy` |
| `ASSISTANT_INSTRUCTIONS` | System prompt | Generic assistant |

### iOS Info.plist Keys

| Key | Description |
|-----|-------------|
| `BackendURL` | Your backend server URL |
| `NSMicrophoneUsageDescription` | Microphone permission text |
| `UIBackgroundModes` | `audio`, `voip` for background audio |

## Cost Estimation

| Usage | Input Audio | Output Audio | Daily Cost |
|-------|-------------|--------------|------------|
| Light (10 min/day) | $0.60 | $2.40 | ~$3.00 |
| Medium (30 min/day) | $1.80 | $7.20 | ~$9.00 |
| Heavy (60 min/day) | $3.60 | $14.40 | ~$18.00 |

**Pricing (as of Dec 2024):**
- Input audio: $0.06/min
- Output audio: $0.24/min

## Development

### Running the Backend Locally

```bash
cd backend
pip install -r requirements.txt
uvicorn main:app --reload
```

### Testing the iOS App

For simulator testing, use localhost. For device testing:

1. Deploy backend to a public server
2. Update `BackendURL` in Info.plist
3. Ensure HTTPS for production

### WebRTC Integration

The app uses WebRTC for real-time audio:

1. **Token Service** - Fetches ephemeral tokens from backend
2. **Realtime Service** - Manages WebRTC peer connection
3. **Audio Service** - Configures iOS audio session

## Troubleshooting

### No audio output
- Check audio route (speaker vs earpiece)
- Verify microphone permissions
- Check WebRTC connection state

### Connection failures
- Verify backend is running
- Check network connectivity
- Ensure valid OpenAI API key

### High latency
- Use WebRTC (not WebSocket)
- Check network quality
- Reduce silence duration in VAD settings

## Future Enhancements

- [ ] Function calling (HomeKit, Messages, Reminders)
- [ ] Conversation history persistence
- [ ] Offline wake word detection
- [ ] Home screen widget
- [ ] Apple Watch companion app
- [ ] CarPlay integration

## Resources

- [OpenAI Realtime API Docs](https://platform.openai.com/docs/guides/realtime)
- [WebRTC for iOS](https://webrtc.github.io/webrtc-org/native-code/ios/)
- [Apple Action Button](https://developer.apple.com/documentation/uikit/uiapplicationshortcutitem)

## License

MIT License - See LICENSE file for details.
