import 'package:flutter/material.dart';

class LocaleProvider extends ChangeNotifier {
  Locale locale = const Locale('en');
  void toggle() {
    locale =
        locale.languageCode == 'en' ? const Locale('ar') : const Locale('en');
    notifyListeners();
  }
}
