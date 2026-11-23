import 'package:flutter/material.dart';
import '../screens/main_screen.dart';
import '../screens/my_properties_screen.dart';

class WizardExit {
  /// Website ke CancelListingModal jaisa. Lautata hai: 'save', 'delete' ya null (Keep Editing)
  static Future<String?> askLeave(BuildContext context, {required bool canDelete}) {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave this listing?'),
        content: Text(
          canDelete
              ? 'You can save this as a draft and continue later, or cancel the listing completely.'
              : 'Your changes are saved. You can exit now and come back to edit anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Keep Editing'),
          ),
          if (canDelete)
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'delete'),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('Cancel Listing (Delete)'),
            ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, 'save'),
            child: Text(canDelete ? 'Save Draft & Exit' : 'Save & Exit'),
          ),
        ],
      ),
    );
  }

  /// Poora wizard band karke Home par jao, phir My Properties kholo
  static void toMyProperties(BuildContext context) {
    final nav = Navigator.of(context);
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const MainScreen()),
      (route) => false,
    );
    nav.push(MaterialPageRoute(builder: (_) => const MyPropertiesScreen()));
  }
}