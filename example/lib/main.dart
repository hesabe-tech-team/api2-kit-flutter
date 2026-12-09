import 'package:flutter/foundation.dart';
// Flutter 3.47 and later prefer `material_ui`. This import also runs on 3.35.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'checkout_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // In a debug build the payment pages can be inspected from a desktop
  // browser. A release build never opens that door.
  if (kDebugMode && defaultTargetPlatform == TargetPlatform.android) {
    AndroidWebViewController.enableDebugging(true);
  }
  runApp(const HesabeDemoApp());
}

final class HesabeDemoApp extends StatelessWidget {
  const HesabeDemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF0B6BCB);
    return MaterialApp(
      title: 'Hesabe Demo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark),
      home: const CheckoutView(),
    );
  }
}
