import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/foundation.dart';

class UpiService {
  /// Builds the standard UPI deep-link URI
  String buildUpiUrl({
    required String upiId,
    required String name,
    required double amount,
    String note = 'Split_Via_Tracker',
  }) {
    final encodedName = Uri.encodeComponent(name);
    final encodedNote = Uri.encodeComponent(note);
    final formattedAmount = amount.toStringAsFixed(2);
    
    return 'upi://pay?pa=$upiId&pn=$encodedName&am=$formattedAmount&cu=INR&tn=$encodedNote';
  }

  /// Launches the UPI deep-link in an external application (like GPay, PhonePe, Paytm, etc.)
  Future<bool> launchUpiPayment({
    required String upiId,
    required String name,
    required double amount,
    String note = 'Split_Via_Tracker',
  }) async {
    final urlString = buildUpiUrl(
      upiId: upiId,
      name: name,
      amount: amount,
      note: note,
    );
    
    final uri = Uri.parse(urlString);
    
    try {
      // For mobile devices, directly launch the external application
      final success = await launchUrl(uri, mode: LaunchMode.externalApplication);
      return success;
    } catch (e) {
      debugPrint('Error launching UPI: $e');
      return false;
    }
  }
}
