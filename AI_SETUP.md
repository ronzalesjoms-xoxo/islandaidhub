# AI Integration Guide for Island AidHub

## Overview

Island AidHub supports both **local (canned) and remote (API-based) AI responses**.

### Local AI (Default)

- ✅ Works immediately, no API keys required
- 📚 Uses pre-written responses based on keywords
- ⚡ Fast and reliable

### Remote AI (Google Generative AI)

- 🚀 Smart, dynamic responses using Gemini
- 🔒 Scope-locked to humanitarian aid topics
- ⚙️ Requires API key configuration

## Setting Up Remote AI

### 1. Get a Google AI API Key

1. Go to [Google AI Studio](https://ai.google.dev/)
2. Click "Get API Key" (requires Google account)
3. Create a new API key for your project
4. Copy the key (keep it private!)

### 2. Configure `.env`

1. In the project root, create a file named `.env` (copy from `.env.example`)
2. Add your Google AI key:
   ```
   GOOGLE_AI_KEY=your-key-here
   ```
3. **Do NOT commit `.env` to version control** — add `.env` to `.gitignore`

### 3. Test in the App

1. Run the app: `flutter run -d <device-id>`
2. Go to the Chat tab
3. Toggle "Use remote AI" switch
4. Ask a question about humanitarian aid:
   - ✅ Works: "What are the medical assistance programs?"
   - ✅ Works: "How do I apply for livelihood assistance?"
   - ✅ Blocked: "Tell me a joke" (scope guard activates)

## How It Works

### Scope Guard (Safety)

The app enforces humanitarian aid scope. The AI will:

1. Receive a system prompt telling it to only answer humanitarian aid questions
2. Decline unrelated queries
3. Redirect non-related topics back to aid assistance

### Implementation

- `lib/services/ai_service.dart` contains:
  - `CannedAiService` — local keyword-based replies
  - `GoogleAiService` — calls Google Generative AI
  - `AiServiceFactory` — picks the right service based on `.env` and user toggle

### Chat UI Toggle

In the Chat tab, toggle "Use remote AI":

- **OFF**: Local canned replies (no API needed)
- **ON**: Uses Google AI if key is present, falls back to canned if not

## Troubleshooting

### "AI service error: Invalid API key"

- Verify your `GOOGLE_AI_KEY` in `.env` is correct
- Make sure `.env` is in the project root (`C:\Users\user\flutter\island_aidhub\.env`)
- Restart the app after adding the key

### Toggle doesn't seem to work

- Check the Android/device logs: `flutter logs`
- Ensure `.env` is loaded at startup (this happens in `main()`)

### API Rate Limits

- Google Generative AI has rate limits on free keys
- If you hit limits, switch back to local replies or wait before retrying

## Future Enhancements

- Add OpenAI integration (currently stubbed in `ai_service.dart`)
- Store chat history to Firestore (when Firebase is configured)
- Add conversation context to AI for follow-up questions
- Admin dashboard to monitor AI usage and humanitarian requests
