import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'i18n.dart';
import 'queue.dart';
import 'store.dart';
import 'theme.dart';
import 'ui/onboarding_page.dart';
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ExpenseApp());
  store.load();
}

class ExpenseApp extends StatelessWidget {
  const ExpenseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        ThemeMode mode;
        switch (store.themeMode) {
          case 'dark':
            mode = ThemeMode.dark;
            break;
          case 'light':
            mode = ThemeMode.light;
            break;
          default:
            mode = ThemeMode.system;
        }
        return MaterialApp(
          title: 'Spendbik',
          debugShowCheckedModeBanner: false,
          themeMode: mode,
          locale: Locale(appLang),
          supportedLocales: const [Locale('uk'), Locale('ru'), Locale('en'), Locale('fr'), Locale('de')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          home: !store.loaded
              ? const _Splash()
              // Знакомство — только для новых пользователей (без чеков)
              : (!store.onboarded && store.receipts.isEmpty)
                  ? const OnboardingPage()
                  : const Shell(),
        );
      },
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}


/// Точка входа для фонового распознавания (Android WorkManager, без экрана).
@pragma('vm:entry-point')
Future<void> backgroundMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  const ch = MethodChannel('spendbik/bg');
  var outcome = 'retry';
  try {
    outcome = await runBackgroundQueue(ch);
  } catch (_) {
    outcome = 'retry';
  }
  try {
    await ch.invokeMethod<bool>('done', {'outcome': outcome});
  } catch (_) {}
}
