import 'dart:convert';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:flutter/foundation.dart';

class AiService {
  /// Parses a raw SMS alert text into a structured JSON map containing:
  /// amount (double), type (debit/credit), merchant (string), and category (string)
  Future<Map<String, dynamic>?> parseTransactionSMS(String smsText, String apiKey) async {
    if (apiKey.isEmpty) return null;

    try {
      final model = GenerativeModel(
        model: 'gemini-1.5-flash',
        apiKey: apiKey,
      );

      final prompt = '''
You are a precise transaction parser. Extract the transaction parameters from the following SMS text block.

Guidelines:
1. "amount": Extract the transaction amount that was moved (debited/credited/spent/transferred). Many bank messages contain BOTH a transaction amount and a final "available balance" or "limit". You MUST strictly ignore the available balance/limit and only extract the actual transaction amount.
2. "type": Must be "debit" if money was spent/sent/withdrawn, or "credit" if money was received/refunded/salary.
3. If this SMS is NOT a completed financial transaction alert (e.g. it is an OTP code message, a balance check only with no money moved, a payment reminder, or generic ad spam), you MUST return:
{
  "amount": 0.0,
  "type": "debit",
  "merchant": "",
  "category": "Others"
}

Respond strictly in valid JSON format matching this JSON schema:
{
  "amount": 0.0,
  "type": "debit" | "credit",
  "merchant": "Merchant Name",
  "category": "Food/Bills/Salary/Shopping/Entertainment/Travel/Others"
}

Do not include any chat formatting, markdown code blocks, or extra text. Only return the JSON string.

Raw Text:
$smsText
''';

      final response = await model.generateContent([Content.text(prompt)]);
      var responseText = response.text?.trim() ?? '';

      // Clean up markdown block wraps if the model returned them
      if (responseText.startsWith('```')) {
        responseText = responseText.replaceAll(RegExp(r'^```json\s*|```$'), '').trim();
      }

      final Map<String, dynamic> parsed = jsonDecode(responseText) as Map<String, dynamic>;
      return parsed;
    } catch (e) {
      debugPrint('Gemini parsing error: $e');
      return null;
    }
  }

  /// Generates human-friendly financial optimization suggestions based on the user's recent expense log
  Future<String> generateOptimizations(List<Map<String, dynamic>> expensesList, String apiKey) async {
    if (apiKey.isEmpty) {
      return 'Please configure your Gemini API Key in Settings to enable AI Expense Optimization Insights.';
    }

    try {
      final model = GenerativeModel(
        model: 'gemini-1.5-flash',
        apiKey: apiKey,
      );

      final prompt = '''
You are an expert financial optimization coach. Based on the following list of transactions, analyze the user's spending behavior and offer 3 concise, actionable, and specific recommendations to help them optimize their budget, reduce friction, or save more money. Format your response in clean Markdown with bullet points.

Transactions:
${jsonEncode(expensesList)}
''';

      final response = await model.generateContent([Content.text(prompt)]);
      return response.text?.trim() ?? 'No recommendations could be generated at this time.';
    } catch (e) {
      debugPrint('Gemini optimization error: $e');
      return 'Error analyzing expenses: ${e.toString()}';
    }
  }
}
