import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:password_bank_core/password_bank_core.dart';

import '../ui/auth.dart';
import '../ui/common.dart';
import '../ui/home.dart';
import 'controller.dart';
import 'l10n.dart';
import 'theme.dart';

const _localizations = <LocalizationsDelegate<Object>>[
  LDelegate(),
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];
const _locales = [Locale('tr'), Locale('en')];

final class PasswordBankApp extends StatefulWidget {
  const PasswordBankApp({super.key, required this.controller});
  final AppController controller;

  @override
  State<PasswordBankApp> createState() => _PasswordBankAppState();
}

class _PasswordBankAppState extends State<PasswordBankApp> {
  final _navigator = GlobalKey<NavigatorState>();
  late final AppLifecycleListener _lifecycle;
  VaultStatus? _status;
  bool _showingKey = false;

  AppController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _status = _controller.state.status;
    _controller.addListener(_onChanged);
    _lifecycle = AppLifecycleListener(
      onHide: _controller.onBackground,
      onShow: _controller.onForeground,
    );
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _lifecycle.dispose();
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    _controller.recordActivity();
    return false;
  }

  void _onChanged() {
    final status = _controller.state.status;
    final showingKey = _controller.pendingRecoveryKey != null;
    // A different screen takes over (locked, unlocked, removed, recovery key): close everything
    // that was opened on top of the previous one, including dialogs.
    if (status != _status || showingKey != _showingKey) {
      _navigator.currentState?.popUntil((route) => route.isFirst);
    }
    _status = status;
    _showingKey = showingKey;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final settings = _controller.settings;
    return ControllerScope(
      controller: _controller,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _controller.recordActivity(),
        onPointerSignal: (_) => _controller.recordActivity(),
        child: MaterialApp(
          navigatorKey: _navigator,
          title: 'Password Bank',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light, settings.accent, settings.font),
          darkTheme: buildTheme(Brightness.dark, settings.accent, settings.font),
          themeMode: themeModeOf(settings.theme),
          locale: L.resolve(settings.language),
          supportedLocales: _locales,
          localizationsDelegates: _localizations,
          home: const _Root(),
        ),
      ),
    );
  }
}

final class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final controller = ControllerScope.of(context);
    final l = L.of(context);
    if (!controller.argon2Ok) {
      return BlockingScreen(title: l.selfTestFailedTitle, body: l.selfTestFailedBody);
    }
    final pendingKey = controller.pendingRecoveryKey;
    return switch (controller.state.status) {
      VaultStatus.initializing => const Scaffold(body: Center(child: CircularProgressIndicator())),
      VaultStatus.empty => const WelcomeScreen(),
      VaultStatus.locked => const UnlockScreen(),
      VaultStatus.unlocked when pendingKey != null => RecoveryKeyScreen(recoveryKey: pendingKey),
      VaultStatus.unlocked => const HomeShell(),
    };
  }
}

/// Shown instead of the app when it can't start at all.
final class BlockingApp extends StatelessWidget {
  const BlockingApp({super.key, required this.title, required this.body});
  final String Function(L l) title;
  final String Function(L l) body;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light, defaultAccent),
      darkTheme: buildTheme(Brightness.dark, defaultAccent),
      locale: L.resolve(AppLanguage.system),
      supportedLocales: _locales,
      localizationsDelegates: _localizations,
      home: Builder(
        builder: (context) =>
            BlockingScreen(title: title(L.of(context)), body: body(L.of(context))),
      ),
    );
  }
}
