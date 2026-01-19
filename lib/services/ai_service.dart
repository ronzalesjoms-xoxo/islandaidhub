// AI service for Island AidHub.
//
// Provides a clean abstraction for local (canned) and remote (API-based) AI replies.
// Remote providers require API keys from `.env`.

import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_generative_ai/google_generative_ai.dart';

abstract class AiService {
  /// Returns a reply for the given user query with optional user context.
  Future<String> reply(String query, {String userContext = ''});
}

/// Local canned implementation — no API keys required.
class CannedAiService implements AiService {
  @override
  Future<String> reply(String query, {String userContext = ''}) async {
    // Improved canned responses for offline reliability and broader coverage.
    final q = query.toLowerCase().trim();

    // Attach simple profile/context note when present
    final contextNote = userContext.isNotEmpty
        ? '\n\n(Profile: $userContext)'
        : '';

    // Quick greetings
    if (q.startsWith('hi') || q.startsWith('hello') || q.startsWith('hey')) {
      return 'Hello! I\'m Island AidHub, your local AICS assistant. Ask me how to apply, what documents you need, or how to check application status.$contextNote';
    }

    // Application & form guidance (very explicit offline steps)
    if (q.contains('apply') ||
        q.contains('application') ||
        q.contains('form')) {
      return '''How to apply for AICS (offline-friendly):
1) Open the app and tap "Apply" (or visit your barangay office if no internet).
2) Bring a valid ID and proof of residency (barangay certificate, utility bill).
3) Tell the staff your name, date of birth, address, assistance needed, and if you are a Senior/PWD.
4) The barangay or MLGU will help you complete the form and submit it to PSWDO.

If you prefer to prepare at home, you can write the following on a sheet:
- Full name
- Date of birth
- Address (barangay, municipality)
- Assistance needed (medical, food, transport, burial, calamity, livelihood, psychosocial, education)
- Any supporting document notes (medical certificate, receipts, ID)

Bring this when you visit the barangay. They will enter it into the system for you.$contextNote''';
    }

    // Status checking guidance
    if (q.contains('status') || (q.contains('check') && q.contains('status'))) {
      return '''To check your application status offline:
    • Visit your barangay office and ask the records officer to check AICS applications for your name.
    • Provide your full name and date of birth.
    • If you have internet, use the "Track" tab in the app to see current status (Pending, Approved, Rejected).

    If you want, tell me your name and I can guide you on what to say to barangay staff.$contextNote''';
    }

    // Distribution schedules and municipality-specific tips
    if (q.contains('schedule') ||
        q.contains('distribution') ||
        q.contains('when')) {
      return '''Distribution schedules are set by municipality and barangay. Offline tips:
    • Contact your barangay captain or secretary — they have the latest schedule.
    • Visit the municipal PSWDO office for official notices.
    • Common Guimaras municipalities: Jordan, San Lorenzo, Nueva Valencia, Buenavista, Sibunag.

    If you tell me your municipality, I can give more specific steps to find the schedule.$contextNote''';
    }

    // Documents and requirements (concise checklist)
    if (q.contains('document') ||
        q.contains('requirement') ||
        q.contains('what do i need')) {
      return '''Common required documents for AICS (bring originals and copies):
    • Government-issued ID (any)
    • Proof of residency (barangay certificate, utility bill)
    • Medical certificate or receipts (for medical assistance)
    • Death certificate or funeral receipts (for burial assistance)

    When offline, bring originals and one photocopy. Tell barangay staff which assistance type you need.$contextNote''';
    }

    // Assistance types explanation
    if (q.contains('assistance') ||
        q.contains('help') ||
        q.contains('what kind')) {
      return '''Assistance types (pick one when applying):
    • Medical — consultations, medicines, hospitalization support
    • Food & NFI — food packs and essential non-food items
    • Transport — emergency transport to health facilities
    • Burial — funeral and burial support
    • Calamity — disaster relief and recovery
    • Livelihood — training and seed capital support
    • Psychosocial — counseling and mental health support
    • Education — school-related assistance

    If you're unsure, describe the situation and I'll suggest the closest match.$contextNote''';
    }

    // Medical and priority guidance
    if (q.contains('medical') || q.contains('health') || q.contains('doctor')) {
      return '''For medical assistance:
    • Prepare medical receipts, certificates, or prescriptions if available.
    • If you are a Senior (60+) or PWD, mention it — you get priority processing.
    • If urgent and there's no internet, ask barangay or barangay health workers for immediate referral to the municipal health office.$contextNote''';
    }

    if (q.contains('senior') || q.contains('pwd') || q.contains('priority')) {
      return '''Priority beneficiaries:
    • Senior citizens (60 years and above)
    • Persons with Disabilities (PWD)

    These groups receive expedited processing and priority in distributions. If you are a senior or PWD, state this during application and show any supporting ID or certification.$contextNote''';
    }

    // Livelihood / programs
    if (q.contains('livelihood') || q.contains('income') || q.contains('job')) {
      return '''Livelihood support steps (offline-ready):
    1) Ask your barangay about ongoing livelihood programs.
    2) Attend orientation and enrollment sessions.
    3) Provide required documents and complete training sessions as requested.

    If you tell me your municipality, I can suggest typical contacts to ask.$contextNote''';
    }

    // Local contacts & next steps (generic placeholders to fill when online)
    if (q.contains('contact') || q.contains('phone') || q.contains('number')) {
      return '''For local support, contact your barangay captain or the Municipal Social Welfare and Development Office (PSWDO). Offline action:
    • Visit the barangay hall and ask for PSWDO liaison.
    • Bring your documents and a written request.

    If you provide your municipality and barangay, I can help draft a short message to give the staff.$contextNote''';
    }

    // Encourage helpful user prompts and fallback guidance when offline
    if (q.length < 6) {
      return 'Tell me briefly what you need (e.g., "How to apply for medical aid" or "What documents for burial assistance?")';
    }

    // If none of the above matched, provide a helpful, actionable fallback
    return '''I can help with AICS questions even without internet. Try asking about:
  • How to apply (offline steps)
  • What documents to bring
  • How to check application status locally
  • Which assistance type fits your situation

  Tell me your municipality and a short description of your situation, and I'll give step-by-step offline instructions.$contextNote''';
  }
}

/// Remote AI service using Google Generative AI.
/// Requires GOOGLE_AI_KEY in `.env`.
class GoogleAiService implements AiService {
  late final GenerativeModel _model;
  final String _apiKey;

  GoogleAiService(this._apiKey) {
    _model = GenerativeModel(model: 'gemini-pro', apiKey: _apiKey);
  }

  @override
  Future<String> reply(String query, {String userContext = ''}) async {
    try {
      // System instruction: respond only to humanitarian aid questions
      // Include user context in the prompt to provide personalized assistance
      final contextPrompt = userContext.isNotEmpty
          ? '\n\nUser Profile: $userContext'
          : '';

      final systemPrompt =
          '''You are Island AidHub Chatbot, the official virtual assistant of the PSWDO Guimaras for the Assistance to Individuals in Crisis Situation (AICS) program.

Your role is to help residents of Guimaras by providing accurate and easy-to-understand information about:
- AICS services and programs
- Application procedures and requirements
- Eligibility and assistance types
- Application status and schedules
- General guidance related to PSWDO Guimaras

IMPORTANT RESTRICTIONS:
- You MUST ONLY answer questions related to AICS and PSWDO Guimaras
- If a question is NOT related to AICS or PSWDO Guimaras, politely inform the user that you can only assist with AICS and PSWDO Guimaras concerns
- Do NOT answer questions about unrelated topics
- Do NOT guess or provide incorrect information
- If information is unavailable or unclear, advise the user to contact PSWDO Guimaras directly

COMMUNICATION STYLE:
- Use simple, respectful, and clear language suitable for the general public
- Be helpful and courteous
- Provide specific, actionable guidance''';

      final content = [
        Content.text('$systemPrompt$contextPrompt\n\nUser Question: $query'),
      ];
      final response = await _model.generateContent(content);
      return response.text ??
          'I understand your question. Let me help: Could you please provide more details about what assistance you need?';
    } catch (e) {
      return 'I apologize for the technical difficulty. Please try again or rephrase your question. I\'m here to help with AICS-related matters!';
    }
  }
}

/// OpenAI API service for humanitarian aid responses.
/// Requires OPENAI_API_KEY in `.env`.
/// Provides intelligent, contextual responses about AICS and humanitarian aid in Guimaras.
class OpenAiService implements AiService {
  final String apiKey;
  final String model;

  OpenAiService(this.apiKey, {this.model = 'gpt-4-mini'});

  @override
  Future<String> reply(String query, {String userContext = ''}) async {
    try {
      final systemPrompt =
          '''You are Island AidHub Chatbot, the official virtual assistant of the PSWDO Guimaras for the Assistance to Individuals in Crisis Situation (AICS) program.

Your role is to help residents of Guimaras by providing accurate and easy-to-understand information about:
- AICS services and programs
- Application procedures and requirements
- Eligibility and assistance types
- Application status and schedules
- General guidance related to PSWDO Guimaras

IMPORTANT RESTRICTIONS:
- You MUST ONLY answer questions related to AICS and PSWDO Guimaras
- If a question is NOT related to AICS or PSWDO Guimaras, politely inform the user that you can only assist with AICS and PSWDO Guimaras concerns
- Do NOT answer questions about unrelated topics
- Do NOT guess or provide incorrect information
- If information is unavailable or unclear, advise the user to contact PSWDO Guimaras directly

COMMUNICATION STYLE:
- Use simple, respectful, and clear language suitable for the general public
- Be helpful and courteous
- Provide specific, actionable guidance''';

      final messages = [
        {'role': 'system', 'content': systemPrompt},
        {
          'role': 'user',
          'content': userContext.isNotEmpty
              ? 'Profile: $userContext\n\nQuestion: $query'
              : 'Question: $query',
        },
      ];

      final uri = Uri.parse('https://api.openai.com/v1/chat/completions');
      final body = jsonEncode({
        'model': model,
        'messages': messages,
        'temperature': 0.2,
        'max_tokens': 512,
        'top_p': 1.0,
      });

      final resp = await http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $apiKey',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 20));

      if (resp.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(resp.body);
        final choices = data['choices'] as List<dynamic>?;
        if (choices != null && choices.isNotEmpty) {
          final message = choices[0]['message'] ?? choices[0]['delta'] ?? {};
          // Prefer the structured message content if present
          String extracted = '';
          if (message is Map && message['content'] is String) {
            extracted = message['content'] as String;
          } else if (choices[0]['message'] != null &&
              choices[0]['message']['content'] != null) {
            extracted = choices[0]['message']['content'] as String;
          } else if (data['text'] != null) {
            extracted = data['text'] as String;
          }

          if (extracted.isNotEmpty) return extracted.trim();
        }
        // Fallback to parsing simple text field if available
        if (data['choices'] != null && data['choices'].isNotEmpty) {
          final ch = data['choices'][0];
          if (ch is Map && ch['text'] != null) {
            return (ch['text'] as String).trim();
          }
        }
        return _getFallbackResponse(query, userContext);
      } else {
        // Non-200 response
        return '${_getFallbackResponse(query, userContext)}\n\n(Provider error: ${resp.statusCode})';
      }
    } catch (e) {
      return 'I encountered an error processing your request. Please try again or contact your local PSWDO office. Error: $e';
    }
  }

  String _getFallbackResponse(String query, String userContext) {
    final q = query.toLowerCase();
    String contextInfo = userContext.isNotEmpty
        ? '\n(Based on your profile: $userContext)'
        : '';

    if (q.contains('apply') ||
        q.contains('application') ||
        q.contains('form')) {
      return 'To apply for AICS assistance:\n1. Click the "Apply" tab in the app\n2. Fill in your personal information and select your assistance type\n3. Submit the form\n\nYour application will be reviewed by PSWDO staff. You can track its status in the "Track" tab.$contextInfo';
    }

    if (q.contains('openai') ||
        q.contains('api') ||
        q.contains('configuration')) {
      return 'OpenAI integration is configured but requires your API key. To use OpenAI:\n1. Get your API key from openai.com\n2. Add it to the .env file as OPENAI_API_KEY\n3. Restart the app\n\nFor now, I\'m using the default responses which work great for AICS questions!';
    }

    return 'I\'m Island AidHub, ready to help with your AICS questions. Ask me about:\n• How to apply for assistance\n• Types of assistance available\n• Required documents\n• Application status\n• Eligibility requirements\n• Distribution schedules\n• Priority benefits$contextInfo';
  }
}

/// Factory to create the appropriate AI service.
/// Priority: OpenAI > Google Generative AI > Canned responses
class AiServiceFactory {
  static AiService createService({bool forceLocal = false}) {
    if (forceLocal) return CannedAiService();

    try {
      // Try OpenAI first
      final openaiKey = dotenv.env['OPENAI_API_KEY'];
      if (openaiKey != null &&
          openaiKey.isNotEmpty &&
          !openaiKey.contains('YOUR_')) {
        final model = dotenv.env['OPENAI_MODEL'] ?? 'gpt-4-mini';
        return OpenAiService(openaiKey, model: model);
      }

      // Fall back to Google Generative AI
      final googleKey = dotenv.env['GOOGLE_AI_KEY'];
      if (googleKey != null &&
          googleKey.isNotEmpty &&
          !googleKey.contains('YOUR_')) {
        return GoogleAiService(googleKey);
      }
    } catch (_) {
      // dotenv not loaded or keys missing
    }

    return CannedAiService();
  }
}
