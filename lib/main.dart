import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_update.dart';
import 'core/background_sync.dart';
import 'core/calc.dart';
import 'core/config.dart';
import 'core/i18n.dart';
import 'core/image_store.dart';
import 'core/log.dart';
import 'core/login_store.dart';
import 'core/offline.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'screens/login_screen.dart';
import 'screens/register.dart';
import 'screens/shell.dart';
import 'ui/offline_bar.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Offline entry: writes are kept on the phone without internet and sent later; reads keep a copy.
  final offline = OfflineQueue.instance;
  await offline.init(inner: http.Client(), supabaseUrl: supabaseUrl, apiKey: supabaseAnonKey);
  // autoRefreshToken off: a token refresh that fails while the phone is offline must not sign
  // the user out; AppSession keeps the stored session renewable instead (see core/session.dart).
  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabaseAnonKey,
    httpClient: OfflineClient(offline),
    authOptions: const FlutterAuthClientOptions(autoRefreshToken: false, localStorage: SecureLoginStorage()),
  );
  offline.tokenProvider = freshAccessToken;
  offline.onFlushed = announceOfflineSync;
  offline.afterDownload = prefetchProductPhotos;
  // Background sync (core/background_sync.dart): queue and login are shared with it through lock files.
  offline.lockFlush = flushLock.tryLock;
  offline.unlockFlush = flushLock.unlock;
  offline.start();
  AppHeartbeat.instance.start();
  scheduleBackgroundSync(); // also while nobody opens the app for days
  await I18n.instance.load();
  await WorkingDate.instance.load();
  await UiPrefs.instance.load();
  registerScreens();
  await AppSession.instance.start();
  // Errors nobody caught: written down and reported, the app goes on.
  final shown = FlutterError.onError;
  FlutterError.onError = (d) {
    shown?.call(d);
    logError('screen: ${d.context ?? d.library ?? ''}', d.exception, d.stack);
  };
  PlatformDispatcher.instance.onError = (e, st) {
    logError('uncaught', e, st);
    return true;
  };
  sendError = (where, error, stack) async {
    if (AppSession.instance.user == null) return;
    await db.rpc('report_app_error', params: {
      '_message': error,
      '_stack': stack,
      '_place': where,
      '_build': appBuild,
      '_live': isLiveDb,
      '_device': '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    });
  };
  runApp(const ShriahApp());
}

class ShriahApp extends StatelessWidget {
  const ShriahApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([I18n.instance, AppSession.instance, UiPrefs.instance]),
      builder: (context, _) {
        final i18n = I18n.instance;
        return MaterialApp(
          title: 'ShRiAh ERP',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          locale: Locale(i18n.lang),
          supportedLocales: const [Locale('en'), Locale('bn'), Locale('ar')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear((MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3) * UiPrefs.instance.scale)
                    .clamp(.85, 1.4)) /* bigger than this the amounts leave their cards */),
            child: ToastHost(child: child!),
          ),
          home: const _Root(),
        );
      },
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: AppSession.instance, builder: (context, _) => _body());

  Widget _body() {
    final s = AppSession.instance;
    if (s.user == null) return const LoginScreen();
    if (s.access == null) {
      return Scaffold(
        body: s.loading ? const Loading() : ErrorView(s.loadError ?? 'Could not load your access', onRetry: s.refresh),
      );
    }
    return Stack(children: [
      const Shell(),
      const OfflinePill(),
      if (!isLiveDb)
        const Positioned(
          top: 0,
          right: 0,
          child: SafeArea(child: IgnorePointer(child: Banner(message: 'TEST', location: BannerLocation.topEnd, child: SizedBox(width: 56, height: 56)))),
        ),
    ]);
  }
}
