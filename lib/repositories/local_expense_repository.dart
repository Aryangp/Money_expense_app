import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/expense.dart';
import 'expense_repository.dart';

class LocalExpenseRepository implements ExpenseRepository {
  static const String _keyExpenses = 'expenses_list';
  static const String _keyApiKey = 'gemini_api_key';
  static const String _keyParsedSms = 'parsed_sms_ids';

  @override
  Future<List<Expense>> getExpenses() async {
    final prefs = await SharedPreferences.getInstance();
    final List<String>? jsonList = prefs.getStringList(_keyExpenses);

    if (jsonList == null) {
      return [];
    }

    final expenses = jsonList
        .map((item) => Expense.fromJson(jsonDecode(item) as Map<String, dynamic>))
        .toList();

    // Self-healing purge: Remove any previously stored mock/seed data
    final hasDefault = expenses.any((e) => e.id.startsWith('default_'));
    if (hasDefault) {
      expenses.removeWhere((e) => e.id.startsWith('default_'));
      await saveExpenses(expenses);
    }

    return expenses..sort((a, b) => b.date.compareTo(a.date)); // Sort newest first
  }

  Future<void> saveExpenses(List<Expense> list) async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> jsonList = list
        .map((item) => jsonEncode(item.toJson()))
        .toList();
    await prefs.setStringList(_keyExpenses, jsonList);
  }

  @override
  Future<void> addExpense(Expense expense) async {
    final list = await getExpenses();
    list.add(expense);
    await saveExpenses(list);
  }

  @override
  Future<void> updateExpense(Expense expense) async {
    final list = await getExpenses();
    final idx = list.indexWhere((item) => item.id == expense.id);
    if (idx != -1) {
      list[idx] = expense;
      await saveExpenses(list);
    }
  }

  @override
  Future<void> deleteExpense(String id) async {
    final list = await getExpenses();
    list.removeWhere((item) => item.id == id);
    await saveExpenses(list);
  }

  @override
  Future<String> getGeminiApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyApiKey) ?? '';
  }

  @override
  Future<void> saveGeminiApiKey(String apiKey) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyApiKey, apiKey);
  }

  @override
  Future<List<String>> getParsedSmsIds() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_keyParsedSms) ?? [];
  }

  @override
  Future<void> markSmsAsParsed(String smsId) async {
    final prefs = await SharedPreferences.getInstance();
    final ids = prefs.getStringList(_keyParsedSms) ?? [];
    if (!ids.contains(smsId)) {
      ids.add(smsId);
      await prefs.setStringList(_keyParsedSms, ids);
    }
  }

  @override
  Future<void> clearAllData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyExpenses);
    await prefs.remove(_keyParsedSms);
  }
}
