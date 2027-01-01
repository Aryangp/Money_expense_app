import '../models/expense.dart';

abstract class ExpenseRepository {
  Future<List<Expense>> getExpenses();
  Future<void> addExpense(Expense expense);
  Future<void> updateExpense(Expense expense);
  Future<void> deleteExpense(String id);

  Future<String> getGeminiApiKey();
  Future<void> saveGeminiApiKey(String apiKey);

  Future<List<String>> getParsedSmsIds();
  Future<void> markSmsAsParsed(String smsId);
  Future<void> clearAllData();
}
