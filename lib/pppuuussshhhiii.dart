import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:appsflyer_sdk/appsflyer_sdk.dart'
    show AppsFlyerOptions, AppsflyerSdk;
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show MethodCall, MethodChannel, SystemUiOverlayStyle;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

// Если эти классы есть в main.dart – оставь импорт.
import 'main.dart' show MafiaHarbor, CaptainHarbor, BillHarbor;

// ============================================================================
// Gold инфраструктура и паттерны (бывший BILL / BlocRus) => Jet‑стиль
// ============================================================================

class JetGoldLogger {
  const JetGoldLogger();

  void jetLogInfo(Object jetMessage) => debugPrint('[WheelLogger] $jetMessage');
  void jetLogWarn(Object jetMessage) => debugPrint('[WheelLogger/WARN] $jetMessage');
  void jetLogError(Object jetMessage) => debugPrint('[WheelLogger/ERR] $jetMessage');
}

class JetGoldVault {
  static final JetGoldVault jetInstance = JetGoldVault._jetInternal();
  JetGoldVault._jetInternal();
  factory JetGoldVault() => jetInstance;

  final JetGoldLogger jetLogger = const JetGoldLogger();
}

// ============================================================================
// Константы (статистика/кеш) => jet‑переменные
// ============================================================================

const String jetLoadedOnceKey = 'wheel_loaded_once';
const String jetStatEndpoint = 'https://getgame.portalroullete.bar/stat';
const String jetCachedFcmKey = 'wheel_cached_fcm';

// ============================================================================
// Утилиты: JetGoldKit (бывший GoldLuxuryKit / BlocRusKit)
// ============================================================================

class JetGoldKit {
  static bool jetLooksLikeBareMail(Uri jetUri) {
    final String jetScheme = jetUri.scheme;
    if (jetScheme.isNotEmpty) return false;
    final String jetRaw = jetUri.toString();
    return jetRaw.contains('@') && !jetRaw.contains(' ');
  }

  static Uri jetToMailto(Uri jetUri) {
    final String jetFull = jetUri.toString();
    final List<String> jetBits = jetFull.split('?');
    final String jetWho = jetBits.first;
    final Map<String, String> jetQuery =
    jetBits.length > 1 ? Uri.splitQueryString(jetBits[1]) : <String, String>{};
    return Uri(
      scheme: 'mailto',
      path: jetWho,
      queryParameters: jetQuery.isEmpty ? null : jetQuery,
    );
  }

  static Uri jetGmailize(Uri jetMailUri) {
    final Map<String, String> jetQp = jetMailUri.queryParameters;
    final Map<String, String> jetParams = <String, String>{
      'view': 'cm',
      'fs': '1',
      if (jetMailUri.path.isNotEmpty) 'to': jetMailUri.path,
      if ((jetQp['subject'] ?? '').isNotEmpty) 'su': jetQp['subject']!,
      if ((jetQp['body'] ?? '').isNotEmpty) 'body': jetQp['body']!,
      if ((jetQp['cc'] ?? '').isNotEmpty) 'cc': jetQp['cc']!,
      if ((jetQp['bcc'] ?? '').isNotEmpty) 'bcc': jetQp['bcc']!,
    };
    return Uri.https('mail.google.com', '/mail/', jetParams);
  }

  static String jetDigitsOnly(String jetSource) =>
      jetSource.replaceAll(RegExp(r'[^0-9+]'), '');
}

// ============================================================================
// Сервис открытия ссылок: JetGoldLinker (бывший GoldLuxuryLinker)
// ============================================================================

class JetGoldLinker {
  static Future<bool> jetOpen(Uri jetUri) async {
    try {
      if (await launchUrl(
        jetUri,
        mode: LaunchMode.inAppBrowserView,
      )) {
        return true;
      }
      return await launchUrl(
        jetUri,
        mode: LaunchMode.externalApplication,
      );
    } catch (jetError) {
      debugPrint('WheelLinker error: $jetError; url=$jetUri');
      try {
        return await launchUrl(
          jetUri,
          mode: LaunchMode.externalApplication,
        );
      } catch (_) {
        return false;
      }
    }
  }
}

// ============================================================================
// FCM Background Handler (бывший goldLuxuryFcmBackgroundHandler)
// ============================================================================

@pragma('vm:entry-point')
Future<void> jetGoldFcmBackgroundHandler(RemoteMessage jetMessage) async {
  debugPrint("Spin ID: ${jetMessage.messageId}");
  debugPrint("Spin Data: ${jetMessage.data}");
}

// ============================================================================
// JetGoldDeviceProfile: информация об устройстве (бывший GoldLuxuryDeviceProfile)
// ============================================================================

class JetGoldDeviceProfile {
  String? jetDeviceId;
  String? jetSessionId = 'wheel-one-off';
  String? jetPlatformKind;
  String? jetOsBuild;
  String? jetAppVersion;
  String? jetLocaleCode;
  String? jetTimezoneName;
  bool jetPushEnabled = true;

  Future<void> jetInitialize() async {
    final DeviceInfoPlugin jetInfoPlugin = DeviceInfoPlugin();

    if (Platform.isAndroid) {
      final AndroidDeviceInfo jetAndroidInfo = await jetInfoPlugin.androidInfo;
      jetDeviceId = jetAndroidInfo.id;
      jetPlatformKind = 'android';
      jetOsBuild = jetAndroidInfo.version.release;
    } else if (Platform.isIOS) {
      final IosDeviceInfo jetIosInfo = await jetInfoPlugin.iosInfo;
      jetDeviceId = jetIosInfo.identifierForVendor;
      jetPlatformKind = 'ios';
      jetOsBuild = jetIosInfo.systemVersion;
    }

    final PackageInfo jetPackageInfo = await PackageInfo.fromPlatform();
    jetAppVersion = jetPackageInfo.version;
    jetLocaleCode = Platform.localeName.split('_').first;
    jetTimezoneName = timezone.local.name;
    jetSessionId = 'wheel-${DateTime.now().millisecondsSinceEpoch}';
  }

  Map<String, dynamic> jetAsMap({String? jetFcmToken}) => {
    'fcm_token': jetFcmToken ?? 'missing_token',
    'device_id': jetDeviceId ?? 'missing_id',
    'app_name': 'joiler',
    'instance_id': jetSessionId ?? 'missing_session',
    'platform': jetPlatformKind ?? 'missing_system',
    'os_version': jetOsBuild ?? 'missing_build',
    'app_version': jetAppVersion ?? 'missing_app',
    'language': jetLocaleCode ?? 'en',
    'timezone': jetTimezoneName ?? 'UTC',
    'push_enabled': jetPushEnabled,
  };
}

// ============================================================================
// AppsFlyer шпион: JetGoldSpy (бывший GoldLuxurySpy)
// ============================================================================

class JetGoldSpy {
  AppsFlyerOptions? jetOptions;
  AppsflyerSdk? jetSdk;

  String jetAppsFlyerUid = '';
  String jetAppsFlyerData = '';

  void jetStart({VoidCallback? onUpdate}) {
    final AppsFlyerOptions jetOpts = AppsFlyerOptions(
      afDevKey: 'qsBLmy7dAXDQhowM8V3ca4',
      appId: '6756072063',
      showDebug: true,
      timeToWaitForATTUserAuthorization: 0,
    );

    jetOptions = jetOpts;
    jetSdk = AppsflyerSdk(jetOpts);

    jetSdk?.initSdk(
      registerConversionDataCallback: true,
      registerOnAppOpenAttributionCallback: true,
      registerOnDeepLinkingCallback: true,
    );

    jetSdk?.startSDK(
      onSuccess: () =>
          JetGoldVault().jetLogger.jetLogInfo('WheelSpy started'),
      onError: (jetCode, jetMsg) =>
          JetGoldVault().jetLogger.jetLogError('WheelSpy error $jetCode: $jetMsg'),
    );

    jetSdk?.onInstallConversionData((jetValue) {
      jetAppsFlyerData = jetValue.toString();
      onUpdate?.call();
    });

    jetSdk?.getAppsFlyerUID().then((jetValue) {
      jetAppsFlyerUid = jetValue.toString();
      onUpdate?.call();
    });
  }
}

// ============================================================================
// Мост для FCM токена: JetGoldFcmBridge (бывший GoldLuxuryFcmBridge)
// ============================================================================

class JetGoldFcmBridge {
  final JetGoldLogger jetLog = const JetGoldLogger();
  String? jetToken;
  final List<void Function(String)> jetWaiters = <void Function(String)>[];

  String? get token => jetToken;

  JetGoldFcmBridge() {
    const MethodChannel('com.example.fcm/token')
        .setMethodCallHandler((MethodCall jetCall) async {
      if (jetCall.method == 'setToken') {
        final String jetTokenString = jetCall.arguments as String;
        if (jetTokenString.isNotEmpty) {
          _jetSetToken(jetTokenString);
        }
      }
    });

    _jetRestoreToken();
  }

  Future<void> _jetRestoreToken() async {
    try {
      final SharedPreferences jetPrefs = await SharedPreferences.getInstance();
      final String? jetCached = jetPrefs.getString(jetCachedFcmKey);
      if (jetCached != null && jetCached.isNotEmpty) {
        _jetSetToken(jetCached, notify: false);
      }
    } catch (_) {}
  }

  Future<void> _jetPersistToken(String jetNewToken) async {
    try {
      final SharedPreferences jetPrefs = await SharedPreferences.getInstance();
      await jetPrefs.setString(jetCachedFcmKey, jetNewToken);
    } catch (_) {}
  }

  void _jetSetToken(
      String jetNewToken, {
        bool notify = true,
      }) {
    jetToken = jetNewToken;
    _jetPersistToken(jetNewToken);
    if (notify) {
      for (final void Function(String) jetCallback
      in List<void Function(String)>.from(jetWaiters)) {
        try {
          jetCallback(jetNewToken);
        } catch (jetErr) {
          jetLog.jetLogWarn('fcm waiter error: $jetErr');
        }
      }
      jetWaiters.clear();
    }
  }

  Future<void> jetWaitForToken(
      Function(String jetToken) jetOnToken,
      ) async {
    try {
      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      if ((jetToken ?? '').isNotEmpty) {
        jetOnToken(jetToken!);
        return;
      }

      jetWaiters.add(jetOnToken);
    } catch (jetErr) {
      jetLog.jetLogError('wheelWaitToken error: $jetErr');
    }
  }
}

// ============================================================================
// Loader: JetGoldLoader – слово JET по полукругу по центру
// ============================================================================

class JetGoldLoader extends StatefulWidget {
  const JetGoldLoader({Key? key}) : super(key: key);

  @override
  State<JetGoldLoader> createState() => _JetGoldLoaderState();
}

class _JetGoldLoaderState extends State<JetGoldLoader>
    with SingleTickerProviderStateMixin {
  late AnimationController jetAnimationController;

  @override
  void initState() {
    super.initState();
    jetAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
  }

  @override
  void dispose() {
    jetAnimationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext jetContext) {
    final Size jetSize = MediaQuery.of(jetContext).size;
    final double jetRadius =
        (jetSize.shortestSide) * 0.25; // радиус полу круга вокруг центра

    return Scaffold(
      backgroundColor: Colors.black,
      body: AnimatedBuilder(
        animation: jetAnimationController,
        builder: (BuildContext jetCtx, Widget? jetChild) {
          final double jetT = jetAnimationController.value;
          // полукруг: от -pi до 0 (слева направо над центром)
          final double jetAngle = -3.1415926535 + jetT * 3.1415926535;
          final Offset jetCenter =
          Offset(jetSize.width / 2, jetSize.height / 2);
          final Offset jetOffset = Offset(
            jetRadius * cos(jetAngle),
            jetRadius * sin(jetAngle),
          );
          final Offset jetPos = jetCenter + jetOffset;

          return Stack(
            children: <Widget>[
              Positioned.fill(
                child: Container(color: Colors.black),
              ),
              Positioned(
                left: jetPos.dx - 40,
                top: jetPos.dy - 20,
                child: Text(
                  'JET',
                  style: TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    letterSpacing: 4,
                    shadows: const <Shadow>[
                      Shadow(
                        color: Colors.yellowAccent,
                        blurRadius: 16,
                        offset: Offset(0, 0),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

}

// ============================================================================
// Статистика (бывший goldLuxuryFinalUrl / goldLuxuryPostStat) => jet‑стиль
// ============================================================================

Future<String> jetGoldFinalUrl(
    String jetStartUrl, {
      int jetMaxHops = 10,
    }) async {
  final HttpClient jetClient = HttpClient();

  try {
    Uri jetCurrentUri = Uri.parse(jetStartUrl);

    for (int jetI = 0; jetI < jetMaxHops; jetI++) {
      final HttpClientRequest jetRequest = await jetClient.getUrl(jetCurrentUri);
      jetRequest.followRedirects = false;
      final HttpClientResponse jetResponse = await jetRequest.close();

      if (jetResponse.isRedirect) {
        final String? jetLoc =
        jetResponse.headers.value(HttpHeaders.locationHeader);
        if (jetLoc == null || jetLoc.isEmpty) break;

        final Uri jetNextUri = Uri.parse(jetLoc);
        jetCurrentUri =
        jetNextUri.hasScheme ? jetNextUri : jetCurrentUri.resolveUri(jetNextUri);
        continue;
      }

      return jetCurrentUri.toString();
    }

    return jetCurrentUri.toString();
  } catch (jetError) {
    debugPrint('wheelFinalUrl error: $jetError');
    return jetStartUrl;
  } finally {
    jetClient.close(force: true);
  }
}

Future<void> jetGoldPostStat({
  required String jetEvent,
  required int jetTimeStart,
  required String jetUrl,
  required int jetTimeFinish,
  required String jetAppSid,
  int? jetFirstPageTs,
}) async {
  try {
    final String jetResolvedUrl = await jetGoldFinalUrl(jetUrl);
    final Map<String, dynamic> jetPayload = <String, dynamic>{
      'event': jetEvent,
      'timestart': jetTimeStart,
      'timefinsh': jetTimeFinish,
      'url': jetResolvedUrl,
      'appleID': '6755681349',
      'open_count': '$jetAppSid/$jetTimeStart',
    };

    debugPrint('wheelStat $jetPayload');

    final http.Response jetResp = await http.post(
      Uri.parse('$jetStatEndpoint/$jetAppSid'),
      headers: <String, String>{
        'Content-Type': 'application/json',
      },
      body: jsonEncode(jetPayload),
    );

    debugPrint('wheelStat resp=${jetResp.statusCode} body=${jetResp.body}');
  } catch (jetError) {
    debugPrint('wheelPostStat error: $jetError');
  }
}

// ============================================================================
// WebView-экран: JetGoldTableView (бывший GoldLuxuryTableView)
// ============================================================================

class JetGoldTableView extends StatefulWidget with WidgetsBindingObserver {
  String jetStartingUrl;
  JetGoldTableView(this.jetStartingUrl, {super.key});

  @override
  State<JetGoldTableView> createState() =>
      _JetGoldTableViewState(jetStartingUrl);
}

class _JetGoldTableViewState extends State<JetGoldTableView>
    with WidgetsBindingObserver {
  _JetGoldTableViewState(this.jetCurrentUrl);

  final JetGoldVault jetVault = JetGoldVault();

  late InAppWebViewController jetWebViewController;
  String? jetPushToken;
  final JetGoldDeviceProfile jetDeviceProfile = JetGoldDeviceProfile();
  final JetGoldSpy jetSpy = JetGoldSpy();

  bool jetOverlayBusy = false;
  String jetCurrentUrl;
  DateTime? jetLastPausedAt;

  bool jetLoadedOnceSent = false;
  int? jetFirstPageTimestamp;
  int jetStartLoadTimestamp = 0;

  final Set<String> jetExternalHosts = <String>{
    't.me',
    'telegram.me',
    'telegram.dog',
    'wa.me',
    'api.whatsapp.com',
    'chat.whatsapp.com',
    'bnl.com',
    'www.bnl.com',
    'facebook.com',
    'www.facebook.com',
    'm.facebook.com',
    'instagram.com',
    'www.instagram.com',
    'twitter.com',
    'www.twitter.com',
    'x.com',
    'www.x.com',
  };

  final Set<String> jetExternalSchemes = <String>{
    'tg',
    'telegram',
    'whatsapp',
    'bnl',
    'fb-messenger',
    'sgnl',
    'tel',
    'mailto',
  };

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
    FirebaseMessaging.onBackgroundMessage(jetGoldFcmBackgroundHandler);

    jetFirstPageTimestamp = DateTime.now().millisecondsSinceEpoch;

    _jetInitPushAndGetToken();
    jetDeviceProfile.jetInitialize();
    _jetWireForegroundPushHandlers();
    _jetBindPlatformNotificationTap();
    jetSpy.jetStart(onUpdate: () {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState jetState) {
    if (jetState == AppLifecycleState.paused) {
      jetLastPausedAt = DateTime.now();
    }
    if (jetState == AppLifecycleState.resumed) {
      if (Platform.isIOS && jetLastPausedAt != null) {
        final DateTime jetNow = DateTime.now();
        final Duration jetDrift = jetNow.difference(jetLastPausedAt!);
        if (jetDrift > const Duration(minutes: 25)) {
          _jetForceReloadToLobby();
        }
      }
      jetLastPausedAt = null;
    }
  }

  void _jetForceReloadToLobby() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted) return;
      // Здесь можно вернуть в лобби (MafiaHarbor / CaptainHarbor / BillHarbor), если нужно.
    });
  }

  // --------------------------------------------------------------------------
  // Push / FCM
  // --------------------------------------------------------------------------

  void _jetWireForegroundPushHandlers() {
    FirebaseMessaging.onMessage.listen((RemoteMessage jetMsg) {
      if (jetMsg.data['uri'] != null) {
        _jetNavigateTo(jetMsg.data['uri'].toString());
      } else {
        _jetReturnToCurrentUrl();
      }
    });

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage jetMsg) {
      if (jetMsg.data['uri'] != null) {
        _jetNavigateTo(jetMsg.data['uri'].toString());
      } else {
        _jetReturnToCurrentUrl();
      }
    });
  }

  void _jetNavigateTo(String jetNewUrl) async {
    await jetWebViewController.loadUrl(
      urlRequest: URLRequest(url: WebUri(jetNewUrl)),
    );
  }

  void _jetReturnToCurrentUrl() async {
    Future<void>.delayed(const Duration(seconds: 3), () {
      jetWebViewController.loadUrl(
        urlRequest: URLRequest(url: WebUri(jetCurrentUrl)),
      );
    });
  }

  Future<void> _jetInitPushAndGetToken() async {
    final FirebaseMessaging jetFm = FirebaseMessaging.instance;
    await jetFm.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    jetPushToken = await jetFm.getToken();
  }

  // --------------------------------------------------------------------------
  // Привязка канала: тап по уведомлению из native
  // --------------------------------------------------------------------------

  void _jetBindPlatformNotificationTap() {
    MethodChannel('com.example.fcm/notification')
        .setMethodCallHandler((MethodCall jetCall) async {
      if (jetCall.method == "onNotificationTap") {
        final Map<String, dynamic> jetPayload =
        Map<String, dynamic>.from(jetCall.arguments);
        debugPrint("URI from platform tap: ${jetPayload['uri']}");
        final String? jetUriString = jetPayload["uri"]?.toString();
        if (jetUriString != null && !jetUriString.contains("Нет URI")) {
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute<Widget>(
              builder: (BuildContext jetContext) =>
                  JetGoldTableView(jetUriString),
            ),
                (Route<dynamic> jetRoute) => false,
          );
        }
      }
    });
  }

  // --------------------------------------------------------------------------
  // UI
  // --------------------------------------------------------------------------

  @override
  Widget build(BuildContext jetContext) {
    _jetBindPlatformNotificationTap();

    final bool jetIsDark =
        MediaQuery.of(jetContext).platformBrightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: jetIsDark ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: <Widget>[
            InAppWebView(
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                disableDefaultErrorPage: true,
                mediaPlaybackRequiresUserGesture: false,
                allowsInlineMediaPlayback: true,
                allowsPictureInPictureMediaPlayback: true,
                useOnDownloadStart: true,
                javaScriptCanOpenWindowsAutomatically: true,
                useShouldOverrideUrlLoading: true,
                supportMultipleWindows: true,
              ),
              initialUrlRequest: URLRequest(
                url: WebUri(jetCurrentUrl),
              ),
              onWebViewCreated: (InAppWebViewController jetController) {
                jetWebViewController = jetController;

                jetWebViewController.addJavaScriptHandler(
                  handlerName: 'onServerResponse',
                  callback: (List<dynamic> jetArgs) {
                    jetVault.jetLogger.jetLogInfo("JS Args: $jetArgs");
                    try {
                      return jetArgs.reduce(
                              (dynamic jetV, dynamic jetE) => jetV + jetE);
                    } catch (_) {
                      return jetArgs.toString();
                    }
                  },
                );
              },
              onLoadStart: (
                  InAppWebViewController jetController,
                  Uri? jetUri,
                  ) async {
                jetStartLoadTimestamp = DateTime.now().millisecondsSinceEpoch;

                if (jetUri != null) {
                  if (JetGoldKit.jetLooksLikeBareMail(jetUri)) {
                    try {
                      await jetController.stopLoading();
                    } catch (_) {}
                    final Uri jetMailto = JetGoldKit.jetToMailto(jetUri);
                    await JetGoldLinker.jetOpen(
                      JetGoldKit.jetGmailize(jetMailto),
                    );
                    return;
                  }

                  final String jetScheme = jetUri.scheme.toLowerCase();
                  if (jetScheme != 'http' && jetScheme != 'https') {
                    try {
                      await jetController.stopLoading();
                    } catch (_) {}
                  }
                }
              },
              onLoadStop: (
                  InAppWebViewController jetController,
                  Uri? jetUri,
                  ) async {
                await jetController.evaluateJavascript(
                  source: "console.log('Hello from Roulette JS!');",
                );

                setState(() {
                  jetCurrentUrl = jetUri?.toString() ?? jetCurrentUrl;
                });

                Future<void>.delayed(const Duration(seconds: 20), () {
                  _jetSendLoadedOnce();
                });
              },
              shouldOverrideUrlLoading: (
                  InAppWebViewController jetController,
                  NavigationAction jetNav,
                  ) async {
                final Uri? jetUri = jetNav.request.url;
                if (jetUri == null) {
                  return NavigationActionPolicy.ALLOW;
                }

                if (JetGoldKit.jetLooksLikeBareMail(jetUri)) {
                  final Uri jetMailto = JetGoldKit.jetToMailto(jetUri);
                  await JetGoldLinker.jetOpen(
                    JetGoldKit.jetGmailize(jetMailto),
                  );
                  return NavigationActionPolicy.CANCEL;
                }

                final String jetScheme = jetUri.scheme.toLowerCase();

                if (jetScheme == 'mailto') {
                  await JetGoldLinker.jetOpen(
                    JetGoldKit.jetGmailize(jetUri),
                  );
                  return NavigationActionPolicy.CANCEL;
                }

                if (jetScheme == 'tel') {
                  await launchUrl(
                    jetUri,
                    mode: LaunchMode.externalApplication,
                  );
                  return NavigationActionPolicy.CANCEL;
                }

                final String jetHost = jetUri.host.toLowerCase();
                final bool jetIsSocial =
                    jetHost.endsWith('facebook.com') ||
                        jetHost.endsWith('instagram.com') ||
                        jetHost.endsWith('twitter.com') ||
                        jetHost.endsWith('x.com');

                if (jetIsSocial) {
                  await JetGoldLinker.jetOpen(jetUri);
                  return NavigationActionPolicy.CANCEL;
                }

                if (_jetIsExternalDestination(jetUri)) {
                  final Uri jetMapped = _jetMapExternalToHttp(jetUri);
                  await JetGoldLinker.jetOpen(jetMapped);
                  return NavigationActionPolicy.CANCEL;
                }

                if (jetScheme != 'http' && jetScheme != 'https') {
                  return NavigationActionPolicy.CANCEL;
                }

                return NavigationActionPolicy.ALLOW;
              },
              onCreateWindow: (
                  InAppWebViewController jetController,
                  CreateWindowAction jetReq,
                  ) async {
                final Uri? jetUrl = jetReq.request.url;
                if (jetUrl == null) return false;

                if (JetGoldKit.jetLooksLikeBareMail(jetUrl)) {
                  final Uri jetMail = JetGoldKit.jetToMailto(jetUrl);
                  await JetGoldLinker.jetOpen(
                    JetGoldKit.jetGmailize(jetMail),
                  );
                  return false;
                }

                final String jetScheme = jetUrl.scheme.toLowerCase();

                if (jetScheme == 'mailto') {
                  await JetGoldLinker.jetOpen(
                    JetGoldKit.jetGmailize(jetUrl),
                  );
                  return false;
                }

                if (jetScheme == 'tel') {
                  await launchUrl(
                    jetUrl,
                    mode: LaunchMode.externalApplication,
                  );
                  return false;
                }

                final String jetHost = jetUrl.host.toLowerCase();
                final bool jetIsSocial =
                    jetHost.endsWith('facebook.com') ||
                        jetHost.endsWith('instagram.com') ||
                        jetHost.endsWith('twitter.com') ||
                        jetHost.endsWith('x.com');

                if (jetIsSocial) {
                  await JetGoldLinker.jetOpen(jetUrl);
                  return false;
                }

                if (_jetIsExternalDestination(jetUrl)) {
                  final Uri jetMapped = _jetMapExternalToHttp(jetUrl);
                  await JetGoldLinker.jetOpen(jetMapped);
                  return false;
                }

                if (jetScheme == 'http' || jetScheme == 'https') {
                  jetController.loadUrl(
                    urlRequest: URLRequest(url: WebUri(jetUrl.toString())),
                  );
                }

                return false;
              },
            ),
            if (jetOverlayBusy)
              const Positioned.fill(
                child: ColoredBox(
                  color: Colors.black87,
                  child: Center(
                    child: JetGoldLoader(),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ========================================================================
  // Внешние “столы” (протоколы/мессенджеры/соцсети)
  // ========================================================================

  bool _jetIsExternalDestination(Uri jetUri) {
    final String jetScheme = jetUri.scheme.toLowerCase();
    if (jetExternalSchemes.contains(jetScheme)) {
      return true;
    }

    if (jetScheme == 'http' || jetScheme == 'https') {
      final String jetHost = jetUri.host.toLowerCase();
      if (jetExternalHosts.contains(jetHost)) {
        return true;
      }
      if (jetHost.endsWith('t.me')) return true;
      if (jetHost.endsWith('wa.me')) return true;
      if (jetHost.endsWith('m.me')) return true;
      if (jetHost.endsWith('signal.me')) return true;
      if (jetHost.endsWith('facebook.com')) return true;
      if (jetHost.endsWith('instagram.com')) return true;
      if (jetHost.endsWith('twitter.com')) return true;
      if (jetHost.endsWith('x.com')) return true;
    }

    return false;
  }

  Uri _jetMapExternalToHttp(Uri jetUri) {
    final String jetScheme = jetUri.scheme.toLowerCase();

    if (jetScheme == 'tg' || jetScheme == 'telegram') {
      final Map<String, String> jetQp = jetUri.queryParameters;
      final String? jetDomain = jetQp['domain'];
      if (jetDomain != null && jetDomain.isNotEmpty) {
        return Uri.https('t.me', '/$jetDomain', <String, String>{
          if (jetQp['start'] != null) 'start': jetQp['start']!,
        });
      }
      final String jetPath = jetUri.path.isNotEmpty ? jetUri.path : '';
      return Uri.https(
        't.me',
        '/$jetPath',
        jetUri.queryParameters.isEmpty ? null : jetUri.queryParameters,
      );
    }

    // --- ЭТА ЧАСТЬ БЫЛА ПОСЛЕ ТЕКСТА В ТВОЁМ СООБЩЕНИИ ---
    if (jetScheme == 'whatsapp') {
      final Map<String, String> jetQp = jetUri.queryParameters;
      final String? jetPhone = jetQp['phone'];
      final String? jetText = jetQp['text'];
      if (jetPhone != null && jetPhone.isNotEmpty) {
        return Uri.https(
          'wa.me',
          '/${JetGoldKit.jetDigitsOnly(jetPhone)}',
          <String, String>{
            if (jetText != null && jetText.isNotEmpty) 'text': jetText,
          },
        );
      }
      return Uri.https(
        'wa.me',
        '/',
        <String, String>{
          if (jetText != null && jetText.isNotEmpty) 'text': jetText,
        },
      );
    }

    if (jetScheme == 'bnl') {
      final String jetNewPath = jetUri.path.isNotEmpty ? jetUri.path : '';
      return Uri.https(
        'bnl.com',
        '/$jetNewPath',
        jetUri.queryParameters.isEmpty ? null : jetUri.queryParameters,
      );
    }

    return jetUri;
  }

  Future<void> _jetSendLoadedOnce() async {
    if (jetLoadedOnceSent) {
      debugPrint('Wheel Loaded already sent, skip');
      return;
    }

    final int jetNow = DateTime.now().millisecondsSinceEpoch;

    await jetGoldPostStat(
      jetEvent: 'Loaded',
      jetTimeStart: jetStartLoadTimestamp,
      jetTimeFinish: jetNow,
      jetUrl: jetCurrentUrl,
      jetAppSid: jetSpy.jetAppsFlyerUid,
      jetFirstPageTs: jetFirstPageTimestamp,
    );

    jetLoadedOnceSent = true;
  }
}