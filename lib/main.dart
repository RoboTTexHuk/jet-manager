import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, HttpHeaders, HttpClient, HttpClientRequest, HttpClientResponse;
import 'dart:math' as math;
import 'dart:ui';

import 'package:appsflyer_sdk/appsflyer_sdk.dart' as appsflyer_core;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show MethodChannel, SystemChrome, SystemUiOverlayStyle, MethodCall;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'package:http/http.dart' as http;
import 'package:jetjournal/pppuuussshhhiii.dart';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz_zone;

import 'JETapp.dart';



// ============================================================================
// Константы
// ============================================================================

const String jetLoadedOnceKey = 'loaded_once';
const String jetStatEndpoint = 'https://src.jetdirectory.biz/stat';
const String jetCachedFcmKey = 'cached_fcm';
const String jetCachedDeepKey = 'cached_deep_push_uri';

// ============================================================================
// Лёгкие сервисы
// ============================================================================

class JetLoggerService {
  static final JetLoggerService shared = JetLoggerService._internal();

  JetLoggerService._internal();

  factory JetLoggerService() => shared;

  final Connectivity jetConnectivity = Connectivity();

  void logInfo(Object message) => debugPrint('[I] $message');
  void logWarn(Object message) => debugPrint('[W] $message');
  void logError(Object message) => debugPrint('[E] $message');
}

// ============================================================================
// Сеть/данные
// ============================================================================

class JetNetworkService {
  final JetLoggerService jetLogger = JetLoggerService();

  Future<bool> isOnline() async {
    final List<ConnectivityResult> jetResult =
    await jetLogger.jetConnectivity.checkConnectivity();
    return jetResult != ConnectivityResult.none;
  }

  Future<void> postJson(
      String jetUrl,
      Map<String, dynamic> jetData,
      ) async {
    try {
      await http.post(
        Uri.parse(jetUrl),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(jetData),
      );
    } catch (jetError) {
      jetLogger.logError('postJson error: $jetError');
    }
  }
}

// ============================================================================
// Досье устройства
// ============================================================================

class JetDeviceProfile {
  String? jetDeviceId;
  String? jetSessionId = 'roulette-one-off';
  String? jetPlatformName;
  String? jetOsVersion;
  String? jetAppVersion;
  String? jetLanguageCode;
  String? jetTimezoneName;
  bool jetPushEnabled = true;

  Future<void> initialize() async {
    final DeviceInfoPlugin jetDeviceInfoPlugin = DeviceInfoPlugin();

    if (Platform.isAndroid) {
      final AndroidDeviceInfo jetAndroidInfo =
      await jetDeviceInfoPlugin.androidInfo;
      jetDeviceId = jetAndroidInfo.id;
      jetPlatformName = 'android';
      jetOsVersion = jetAndroidInfo.version.release;
    } else if (Platform.isIOS) {
      final IosDeviceInfo jetIosInfo = await jetDeviceInfoPlugin.iosInfo;
      jetDeviceId = jetIosInfo.identifierForVendor;
      jetPlatformName = 'ios';
      jetOsVersion = jetIosInfo.systemVersion;
    }

    final PackageInfo jetPackageInfo = await PackageInfo.fromPlatform();
    jetAppVersion = jetPackageInfo.version;
    jetLanguageCode = Platform.localeName.split('_').first;
    jetTimezoneName = tz_zone.local.name;
    jetSessionId = 'roulette-${DateTime.now().millisecondsSinceEpoch}';
  }

  Map<String, dynamic> toMap({String? fcmToken}) => {
    'fcm_token': fcmToken ?? 'missing_token',
    'device_id': jetDeviceId ?? 'missing_id',
    'app_name': 'jetdirectory',
    'instance_id': jetSessionId ?? 'missing_session',
    'platform': jetPlatformName ?? 'missing_system',
    'os_version': jetOsVersion ?? 'missing_build',
    'app_version': jetAppVersion ?? 'missing_app',
    'language': jetLanguageCode ?? 'en',
    'timezone': jetTimezoneName ?? 'UTC',
    'push_enabled': jetPushEnabled,
  };
}

// ============================================================================
// AppsFlyer
// ============================================================================

class JetAnalyticsSpy {
  appsflyer_core.AppsFlyerOptions? jetOptions;
  appsflyer_core.AppsflyerSdk? jetSdk;

  String jetAppsFlyerUid = '';
  String jetAppsFlyerData = '';

  void startTracking({VoidCallback? onUpdate}) {
    final appsflyer_core.AppsFlyerOptions jetConfig =
    appsflyer_core.AppsFlyerOptions(
      afDevKey: 'qsBLmy7dAXDQhowM8V3ca4',
      appId: '6757923790',
      showDebug: true,
      timeToWaitForATTUserAuthorization: 0,
    );

    jetOptions = jetConfig;
    jetSdk = appsflyer_core.AppsflyerSdk(jetConfig);

    jetSdk?.initSdk(
      registerConversionDataCallback: true,
      registerOnAppOpenAttributionCallback: true,
      registerOnDeepLinkingCallback: true,
    );

    jetSdk?.startSDK(
      onSuccess: () => JetLoggerService().logInfo('JetAnalyticsSpy started'),
      onError: (jetCode, jetMsg) =>
          JetLoggerService().logError('JetAnalyticsSpy error $jetCode: $jetMsg'),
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
// Новый LOADER (JET по полукругу)
// ============================================================================

class JetLoader extends StatefulWidget {
  const JetLoader({Key? key}) : super(key: key);

  @override
  State<JetLoader> createState() => _JetLoaderState();
}

class _JetLoaderState extends State<JetLoader>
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
  Widget build(BuildContext context) {
    final Size jetSize = MediaQuery.of(context).size;
    final double jetRadius = math.min(jetSize.width, jetSize.height) * 0.25;

    return Scaffold(
      backgroundColor: Colors.black,
      body: AnimatedBuilder(
        animation: jetAnimationController,
        builder: (BuildContext jetCtx, Widget? jetChild) {
          final double jetT = jetAnimationController.value;
          // Полукруг от -pi до 0 (слева направо над центром)
          final double jetAngle = -math.pi + jetT * math.pi;
          final Offset jetCenter =
          Offset(jetSize.width / 2, jetSize.height / 2);
          final Offset jetOffset = Offset(
            jetRadius * math.cos(jetAngle),
            jetRadius * math.sin(jetAngle),
          );
          final Offset jetPosition = jetCenter + jetOffset;

          return Stack(
            children: <Widget>[
              Positioned.fill(
                child: Container(color: Colors.black),
              ),
              Positioned(
                left: jetPosition.dx - 40,
                top: jetPosition.dy - 20,
                child: Text(
                  'JET',
                  style: TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.bold,
                    color: Colors.white.withOpacity(0.9),
                    letterSpacing: 4,
                    shadows: const <Shadow>[
                      Shadow(
                        color: Colors.yellowAccent,
                        blurRadius: 12,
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
// FCM фоновые крики
// ============================================================================

@pragma('vm:entry-point')
Future<void> jetFcmBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();

  JetLoggerService().logInfo('bg-fcm: ${message.messageId}');
  JetLoggerService().logInfo('bg-data: ${message.data}');

  final dynamic jetLink = message.data['uri'];
  if (jetLink != null) {
    try {
      final SharedPreferences jetPrefs = await SharedPreferences.getInstance();
      await jetPrefs.setString(jetCachedDeepKey, jetLink.toString());
    } catch (jetError) {
      JetLoggerService().logError('bg-fcm save deep failed: $jetError');
    }
  }
}

// ============================================================================
// FCM Bridge
// ============================================================================

class JetFcmBridge {
  final JetLoggerService jetLogger = JetLoggerService();
  String? jetToken;
  final List<void Function(String)> jetTokenWaiters = <void Function(String)>[];

  String? get token => jetToken;

  JetFcmBridge() {
    const MethodChannel('com.example.fcm/token')
        .setMethodCallHandler((MethodCall jetCall) async {
      if (jetCall.method == 'setToken') {
        final String jetTokenString = jetCall.arguments as String;
        if (jetTokenString.isNotEmpty) {
          _setToken(jetTokenString);
        }
      }
    });

    _restoreToken();
  }

  Future<void> _restoreToken() async {
    try {
      final SharedPreferences jetPrefs = await SharedPreferences.getInstance();
      final String? jetCachedToken = jetPrefs.getString(jetCachedFcmKey);
      if (jetCachedToken != null && jetCachedToken.isNotEmpty) {
        _setToken(jetCachedToken, notify: false);
      }
    } catch (_) {}
  }

  Future<void> _persistToken(String jetNewToken) async {
    try {
      final SharedPreferences jetPrefs = await SharedPreferences.getInstance();
      await jetPrefs.setString(jetCachedFcmKey, jetNewToken);
    } catch (_) {}
  }

  void _setToken(
      String jetNewToken, {
        bool notify = true,
      }) {
    jetToken = jetNewToken;
    _persistToken(jetNewToken);
    if (notify) {
      for (final void Function(String) jetCallback
      in List<void Function(String)>.from(jetTokenWaiters)) {
        try {
          jetCallback(jetNewToken);
        } catch (jetError) {
          jetLogger.logWarn('fcm waiter error: $jetError');
        }
      }
      jetTokenWaiters.clear();
    }
  }

  Future<void> waitForToken(
      Function(String token) onToken,
      ) async {
    try {
      await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      if ((jetToken ?? '').isNotEmpty) {
        onToken(jetToken!);
        return;
      }

      jetTokenWaiters.add(onToken);
    } catch (jetError) {
      jetLogger.logError('waitToken error: $jetError');
    }
  }
}

// ============================================================================
// Splash / Hall
// ============================================================================

class JetHall extends StatefulWidget {
  const JetHall({Key? key}) : super(key: key);

  @override
  State<JetHall> createState() => _JetHallState();
}

class _JetHallState extends State<JetHall> {
  final JetFcmBridge jetFcmBridge = JetFcmBridge();
  bool jetNavigatedOnce = false;
  Timer? jetFallbackTimer;

  @override
  void initState() {
    super.initState();

    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.black,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ));

    jetFcmBridge.waitForToken((String jetTokenValue) {
      _goToHarbor(jetTokenValue);
    });

    jetFallbackTimer = Timer(
      const Duration(seconds: 8),
          () => _goToHarbor(''),
    );
  }

  void _goToHarbor(String jetSignal) {
    if (jetNavigatedOnce) return;
    jetNavigatedOnce = true;
    jetFallbackTimer?.cancel();

    Navigator.pushReplacement(
      context,
      MaterialPageRoute<Widget>(
        builder: (BuildContext jetContext) =>
            JetHarbor(jetSignal: jetSignal),
      ),
    );
  }

  @override
  void dispose() {
    jetFallbackTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: JetLoader(),
      ),
    );
  }
}

// ============================================================================
// ViewModel + Courier
// ============================================================================

class JetBosun {
  final JetDeviceProfile jetDeviceProfile;
  final JetAnalyticsSpy jetAnalyticsSpy;

  JetBosun({
    required this.jetDeviceProfile,
    required this.jetAnalyticsSpy,
  });

  Map<String, dynamic> jetDeviceMap(String? jetFcmToken) =>
      jetDeviceProfile.toMap(fcmToken: jetFcmToken);

  Map<String, dynamic> jetAppsFlyerPayload(
      String? jetToken, {
        String? jetDeepLink,
      }) =>
      {
        'content': {
          'af_data': jetAnalyticsSpy.jetAppsFlyerData,
          'af_id': jetAnalyticsSpy.jetAppsFlyerUid,
          'fb_app_name': 'jetdirectory',
          'app_name': 'jetdirectory',
          'deep': jetDeepLink,
          'bundle_identifier': 'com.jetjet.joural.jetjournal',
          'app_version': '1.0.0',
          'apple_id': '6757923790',
          'fcm_token': jetToken ?? 'no_token',
          'device_id': jetDeviceProfile.jetDeviceId ?? 'no_device',
          'instance_id': jetDeviceProfile.jetSessionId ?? 'no_instance',
          'platform': jetDeviceProfile.jetPlatformName ?? 'no_type',
          'os_version': jetDeviceProfile.jetOsVersion ?? 'no_os',
          'app_version': jetDeviceProfile.jetAppVersion ?? 'no_app',
          'language': jetDeviceProfile.jetLanguageCode ?? 'en',
          'timezone': jetDeviceProfile.jetTimezoneName ?? 'UTC',
          'push_enabled': jetDeviceProfile.jetPushEnabled,
          'useruid': jetAnalyticsSpy.jetAppsFlyerUid,
        },
      };
}

class JetCourier {
  final JetBosun jetBosun;
  final InAppWebViewController Function() getJetWebViewController;

  JetCourier({
    required this.jetBosun,
    required this.getJetWebViewController,
  });

  Future<void> putDeviceToLocalStorage(String? jetToken) async {
    final Map<String, dynamic> jetMap = jetBosun.jetDeviceMap(jetToken);
    await getJetWebViewController().evaluateJavascript(
      source:
      "localStorage.setItem('app_data', JSON.stringify(${jsonEncode(jetMap)}));",
    );
  }

  Future<void> sendRawToPage(
      String? jetToken, {
        String? jetDeepLink,
      }) async {
    final Map<String, dynamic> jetPayload = jetBosun.jetAppsFlyerPayload(
      jetToken,
      jetDeepLink: jetDeepLink,
    );
    final String jetJsonString = jsonEncode(jetPayload);

    print('load stry$jetJsonString');
    JetLoggerService().logInfo('SendRawData: $jetJsonString');

    await getJetWebViewController().evaluateJavascript(
      source: 'sendRawData(${jsonEncode(jetJsonString)});',
    );
  }
}

// ============================================================================
// Переходы/статистика
// ============================================================================

Future<String> jetResolveFinalUrl(
    String jetStartUrl, {
      int maxHops = 10,
    }) async {
  final HttpClient jetHttpClient = HttpClient();

  try {
    Uri jetCurrentUri = Uri.parse(jetStartUrl);

    for (int jetI = 0; jetI < maxHops; jetI++) {
      final HttpClientRequest jetRequest =
      await jetHttpClient.getUrl(jetCurrentUri);
      jetRequest.followRedirects = false;
      final HttpClientResponse jetResponse = await jetRequest.close();

      if (jetResponse.isRedirect) {
        final String? jetLocationHeader =
        jetResponse.headers.value(HttpHeaders.locationHeader);
        if (jetLocationHeader == null || jetLocationHeader.isEmpty) {
          break;
        }

        final Uri jetNextUri = Uri.parse(jetLocationHeader);
        jetCurrentUri = jetNextUri.hasScheme
            ? jetNextUri
            : jetCurrentUri.resolveUri(jetNextUri);
        continue;
      }

      return jetCurrentUri.toString();
    }

    return jetCurrentUri.toString();
  } catch (jetError) {
    debugPrint('jetResolveFinalUrl error: $jetError');
    return jetStartUrl;
  } finally {
    jetHttpClient.close(force: true);
  }
}

Future<void> jetPostStat({
  required String event,
  required int timeStart,
  required String url,
  required int timeFinish,
  required String appSid,
  int? firstPageLoadTs,
}) async {
  try {
    final String jetResolvedUrl = await jetResolveFinalUrl(url);

    final Map<String, dynamic> jetPayload = <String, dynamic>{
      'event': event,
      'timestart': timeStart,
      'timefinsh': timeFinish,
      'url': jetResolvedUrl,
      'appleID': '6757923790',
      'open_count': '$appSid/$timeStart',
    };

    debugPrint('jetStat $jetPayload');

    final http.Response jetResponse = await http.post(
      Uri.parse('$jetStatEndpoint/$appSid'),
      headers: <String, String>{
        'Content-Type': 'application/json',
      },
      body: jsonEncode(jetPayload),
    );

    debugPrint(
        'jetStat resp=${jetResponse.statusCode} body=${jetResponse.body}');
  } catch (jetError) {
    debugPrint('jetPostStat error: $jetError');
  }
}

// ============================================================================
// Главный WebView — Harbor
// ============================================================================

class JetHarbor extends StatefulWidget {
  final String? jetSignal;

  const JetHarbor({super.key, required this.jetSignal});

  @override
  State<JetHarbor> createState() => _JetHarborState();
}

class _JetHarborState extends State<JetHarbor>
    with WidgetsBindingObserver {
  late InAppWebViewController jetWebViewController;
  final String jetHomeUrl = 'https://src.jetdirectory.biz/';

  int jetWebViewKeyCounter = 0;
  DateTime? jetSleepAt;
  bool jetVeilVisible = false;
  double jetWarmProgress = 0.0;
  late Timer jetWarmTimer;
  final int jetWarmSeconds = 6;
  bool jetCoverVisible = true;

  bool jetLoadedOnceSent = false;
  int? jetFirstPageTimestamp;

  JetCourier? jetCourier;
  JetBosun? jetBosun;

  String jetCurrentUrl = '';
  int jetStartLoadTimestamp = 0;

  final JetDeviceProfile jetDeviceProfile = JetDeviceProfile();
  final JetAnalyticsSpy jetAnalyticsSpy = JetAnalyticsSpy();
  bool jetUseSafeArea = false;

  final Set<String> jetSpecialSchemes = <String>{
    'tg',
    'telegram',
    'whatsapp',
    'viber',
    'skype',
    'fb-messenger',
    'sgnl',
    'tel',
    'mailto',
    'bnl',
  };

  final Set<String> jetExternalHosts = <String>{
    't.me',
    'telegram.me',
    'telegram.dog',
    'wa.me',
    'api.whatsapp.com',
    'chat.whatsapp.com',
    'm.me',
    'signal.me',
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

  String? jetDeepLinkFromPush;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    jetFirstPageTimestamp = DateTime.now().millisecondsSinceEpoch;

    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          jetCoverVisible = false;
        });
      }
    });

    Future<void>.delayed(const Duration(seconds: 7), () {
      if (!mounted) return;
      setState(() {
        jetVeilVisible = true;
      });
    });

    _bootHarbor();
  }

  Future<void> _loadLoadedFlag() async {
    final SharedPreferences jetPrefs = await SharedPreferences.getInstance();
    jetLoadedOnceSent = jetPrefs.getBool(jetLoadedOnceKey) ?? false;
  }

  Future<void> _saveLoadedFlag() async {
    final SharedPreferences jetPrefs = await SharedPreferences.getInstance();
    await jetPrefs.setBool(jetLoadedOnceKey, true);
    jetLoadedOnceSent = true;
  }

  Future<void> _loadCachedDeep() async {
    try {
      final SharedPreferences jetPrefs = await SharedPreferences.getInstance();
      final String? jetCached = jetPrefs.getString(jetCachedDeepKey);
      if ((jetCached ?? '').isNotEmpty) {
        jetDeepLinkFromPush = jetCached;
      }
    } catch (_) {}
  }

  Future<void> _saveCachedDeep(String jetUri) async {
    try {
      final SharedPreferences jetPrefs = await SharedPreferences.getInstance();
      await jetPrefs.setString(jetCachedDeepKey, jetUri);
    } catch (_) {}
  }

  Future<void> sendLoadedOnce({
    required String url,
    required int timestart,
  }) async {
    if (jetLoadedOnceSent) {
      debugPrint('Loaded already sent, skip');
      return;
    }

    final int jetNow = DateTime.now().millisecondsSinceEpoch;

    await jetPostStat(
      event: 'Loaded',
      timeStart: timestart,
      timeFinish: jetNow,
      url: url,
      appSid: jetAnalyticsSpy.jetAppsFlyerUid,
      firstPageLoadTs: jetFirstPageTimestamp,
    );

    await _saveLoadedFlag();
  }

  void _bootHarbor() {
    _startWarmProgress();
    _wireFcmHandlers();
    jetAnalyticsSpy.startTracking(onUpdate: () => setState(() {}));
    _bindNotificationTap();
    _prepareDeviceProfile();

    Future<void>.delayed(const Duration(seconds: 6), () async {
      await _pushDeviceInfo();
      await _pushAppsFlyerData();
    });
  }

  void _wireFcmHandlers() {
    FirebaseMessaging.onMessage.listen((RemoteMessage jetMessage) async {
      final dynamic jetLink = jetMessage.data['uri'];
      if (jetLink != null) {
        final String jetUri = jetLink.toString();
        jetDeepLinkFromPush = jetUri;
        await _saveCachedDeep(jetUri);
        _navigateToUri(jetUri);
      } else {
        _resetHomeAfterDelay();
      }
    });

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage jetMessage) async {
      final dynamic jetLink = jetMessage.data['uri'];
      if (jetLink != null) {
        final String jetUri = jetLink.toString();
        jetDeepLinkFromPush = jetUri;
        await _saveCachedDeep(jetUri);
        _navigateToUri(jetUri);
      } else {
        _resetHomeAfterDelay();
      }
    });
  }

  void _bindNotificationTap() {
    MethodChannel('com.example.fcm/notification')
        .setMethodCallHandler((MethodCall jetCall) async {
      if (jetCall.method == 'onNotificationTap') {
        final Map<String, dynamic> jetPayload =
        Map<String, dynamic>.from(jetCall.arguments);
        if (jetPayload['uri'] != null &&
            !jetPayload['uri'].toString().contains('Нет URI')) {
          final String jetUri = jetPayload['uri'].toString();
          jetDeepLinkFromPush = jetUri;
          await _saveCachedDeep(jetUri);

          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute<Widget>(
              builder: (BuildContext jetContext) => JetGoldTableView (jetUri),
            ),
                (Route<dynamic> jetRoute) => false,
          );
        }
      }
    });
  }

  Future<void> _prepareDeviceProfile() async {
    try {
      await jetDeviceProfile.initialize();
      await _requestPushPermissions();

      await _loadLoadedFlag();
      await _loadCachedDeep();

      jetBosun = JetBosun(
        jetDeviceProfile: jetDeviceProfile,
        jetAnalyticsSpy: jetAnalyticsSpy,
      );

      jetCourier = JetCourier(
        jetBosun: jetBosun!,
        getJetWebViewController: () => jetWebViewController,
      );
    } catch (jetError) {
      JetLoggerService().logError('prepareDeviceProfile fail: $jetError');
    }
  }

  Future<void> _requestPushPermissions() async {
    final FirebaseMessaging jetMessaging = FirebaseMessaging.instance;
    await jetMessaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
  }

  void _navigateToUri(String jetLink) async {
    try {
      await jetWebViewController.loadUrl(
        urlRequest: URLRequest(url: WebUri(jetLink)),
      );
    } catch (jetError) {
      JetLoggerService().logError('navigate error: $jetError');
    }
  }

  void _resetHomeAfterDelay() {
    Future<void>.delayed(const Duration(seconds: 3), () {
      try {
        jetWebViewController.loadUrl(
          urlRequest: URLRequest(url: WebUri(jetHomeUrl)),
        );
      } catch (_) {}
    });
  }

  Future<void> _pushDeviceInfo() async {
    JetLoggerService().logInfo('TOKEN ship ${widget.jetSignal}');
    try {
      await jetCourier?.putDeviceToLocalStorage(
        widget.jetSignal,
      );
    } catch (jetError) {
      JetLoggerService().logError('pushDeviceInfo error: $jetError');
    }
  }

  Future<void> _pushAppsFlyerData() async {
    try {
      await jetCourier?.sendRawToPage(
        widget.jetSignal,
        jetDeepLink: jetDeepLinkFromPush,
      );
    } catch (jetError) {
      JetLoggerService().logError('pushAppsFlyerData error: $jetError');
    }
  }

  void _startWarmProgress() {
    int jetTick = 0;
    jetWarmProgress = 0.0;

    jetWarmTimer =
        Timer.periodic(const Duration(milliseconds: 100), (Timer jetTimer) {
          if (!mounted) return;

          setState(() {
            jetTick++;
            jetWarmProgress = jetTick / (jetWarmSeconds * 10);

            if (jetWarmProgress >= 1.0) {
              jetWarmProgress = 1.0;
              jetWarmTimer.cancel();
            }
          });
        });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState jetState) {
    if (jetState == AppLifecycleState.paused) {
      jetSleepAt = DateTime.now();
    }

    if (jetState == AppLifecycleState.resumed) {
      if (Platform.isIOS && jetSleepAt != null) {
        final DateTime jetNow = DateTime.now();
        final Duration jetDrift = jetNow.difference(jetSleepAt!);

        if (jetDrift > const Duration(minutes: 25)) {
          _reboardHarbor();
        }
      }
      jetSleepAt = null;
    }
  }

  void _reboardHarbor() {
    if (!mounted) return;

    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted) return;

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute<Widget>(
          builder: (BuildContext jetContext) =>
              JetHarbor(jetSignal: widget.jetSignal),
        ),
            (Route<dynamic> jetRoute) => false,
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    jetWarmTimer.cancel();
    super.dispose();
  }

  bool _isBareEmail(Uri jetUri) {
    final String jetScheme = jetUri.scheme;
    if (jetScheme.isNotEmpty) return false;
    final String jetRaw = jetUri.toString();
    return jetRaw.contains('@') && !jetRaw.contains(' ');
  }

  Uri _toMailto(Uri jetUri) {
    final String jetFull = jetUri.toString();
    final List<String> jetParts = jetFull.split('?');
    final String jetEmail = jetParts.first;
    final Map<String, String> jetQueryParams =
    jetParts.length > 1 ? Uri.splitQueryString(jetParts[1]) : <String, String>{};

    return Uri(
      scheme: 'mailto',
      path: jetEmail,
      queryParameters: jetQueryParams.isEmpty ? null : jetQueryParams,
    );
  }

  bool _isPlatformLink(Uri jetUri) {
    final String jetScheme = jetUri.scheme.toLowerCase();
    if (jetSpecialSchemes.contains(jetScheme)) {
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

  String _digitsOnly(String jetSource) =>
      jetSource.replaceAll(RegExp(r'[^0-9+]'), '');

  Uri _httpizePlatformUri(Uri jetUri) {
    final String jetScheme = jetUri.scheme.toLowerCase();

    if (jetScheme == 'tg' || jetScheme == 'telegram') {
      final Map<String, String> jetQp = jetUri.queryParameters;
      final String? jetDomain = jetQp['domain'];

      if (jetDomain != null && jetDomain.isNotEmpty) {
        return Uri.https(
          't.me',
          '/$jetDomain',
          <String, String>{
            if (jetQp['start'] != null) 'start': jetQp['start']!,
          },
        );
      }

      final String jetPath = jetUri.path.isNotEmpty ? jetUri.path : '';

      return Uri.https(
        't.me',
        '/$jetPath',
        jetUri.queryParameters.isEmpty ? null : jetUri.queryParameters,
      );
    }

    if ((jetScheme == 'http' || jetScheme == 'https') &&
        jetUri.host.toLowerCase().endsWith('t.me')) {
      return jetUri;
    }

    if (jetScheme == 'viber') {
      return jetUri;
    }

    if (jetScheme == 'whatsapp') {
      final Map<String, String> jetQp = jetUri.queryParameters;
      final String? jetPhone = jetQp['phone'];
      final String? jetText = jetQp['text'];

      if (jetPhone != null && jetPhone.isNotEmpty) {
        return Uri.https(
          'wa.me',
          '/${_digitsOnly(jetPhone)}',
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

    if ((jetScheme == 'http' || jetScheme == 'https') &&
        (jetUri.host.toLowerCase().endsWith('wa.me') ||
            jetUri.host.toLowerCase().endsWith('whatsapp.com'))) {
      return jetUri;
    }

    if (jetScheme == 'skype') {
      return jetUri;
    }

    if (jetScheme == 'fb-messenger') {
      final String jetPath =
      jetUri.pathSegments.isNotEmpty ? jetUri.pathSegments.join('/') : '';
      final Map<String, String> jetQp = jetUri.queryParameters;

      final String jetId = jetQp['id'] ?? jetQp['user'] ?? jetPath;

      if (jetId.isNotEmpty) {
        return Uri.https(
          'm.me',
          '/$jetId',
          jetUri.queryParameters.isEmpty ? null : jetUri.queryParameters,
        );
      }

      return Uri.https(
        'm.me',
        '/',
        jetUri.queryParameters.isEmpty ? null : jetUri.queryParameters,
      );
    }

    if (jetScheme == 'sgnl') {
      final Map<String, String> jetQp = jetUri.queryParameters;
      final String? jetPhone = jetQp['phone'];
      final String? jetUsername = jetQp['username'];

      if (jetPhone != null && jetPhone.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/#p/${_digitsOnly(jetPhone)}',
        );
      }

      if (jetUsername != null && jetUsername.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/#u/$jetUsername',
        );
      }

      final String jetPath = jetUri.pathSegments.join('/');
      if (jetPath.isNotEmpty) {
        return Uri.https(
          'signal.me',
          '/$jetPath',
          jetUri.queryParameters.isEmpty ? null : jetUri.queryParameters,
        );
      }

      return jetUri;
    }

    if (jetScheme == 'tel') {
      return Uri.parse('tel:${_digitsOnly(jetUri.path)}');
    }

    if (jetScheme == 'mailto') {
      return jetUri;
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

  Future<bool> _openMailWeb(Uri jetMailto) async {
    final Uri jetGmailUri = _gmailizeMailto(jetMailto);
    return await _openWeb(jetGmailUri);
  }

  Uri _gmailizeMailto(Uri jetMailUri) {
    final Map<String, String> jetQueryParams = jetMailUri.queryParameters;

    final Map<String, String> jetParams = <String, String>{
      'view': 'cm',
      'fs': '1',
      if (jetMailUri.path.isNotEmpty) 'to': jetMailUri.path,
      if ((jetQueryParams['subject'] ?? '').isNotEmpty)
        'su': jetQueryParams['subject']!,
      if ((jetQueryParams['body'] ?? '').isNotEmpty)
        'body': jetQueryParams['body']!,
      if ((jetQueryParams['cc'] ?? '').isNotEmpty)
        'cc': jetQueryParams['cc']!,
      if ((jetQueryParams['bcc'] ?? '').isNotEmpty)
        'bcc': jetQueryParams['bcc']!,
    };

    return Uri.https('mail.google.com', '/mail/', jetParams);
  }

  Future<bool> _openWeb(Uri jetUri) async {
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
      debugPrint('openInAppBrowser error: $jetError; url=$jetUri');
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

  Future<bool> _openExternal(Uri jetUri) async {
    try {
      return await launchUrl(
        jetUri,
        mode: LaunchMode.externalApplication,
      );
    } catch (jetError) {
      debugPrint('openExternal error: $jetError; url=$jetUri');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    _bindNotificationTap();

    Widget jetContent = Stack(
      children: <Widget>[
        if (jetCoverVisible)
          const JetLoader()
        else
          Container(
            color: Colors.black,
            child: Stack(
              children: <Widget>[
                InAppWebView(
                  key: ValueKey<int>(jetWebViewKeyCounter),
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
                    transparentBackground: true,
                  ),
                  initialUrlRequest: URLRequest(
                    url: WebUri(jetHomeUrl),
                  ),
                  onWebViewCreated: (InAppWebViewController jetController) {
                    jetWebViewController = jetController;

                    jetBosun ??= JetBosun(
                      jetDeviceProfile: jetDeviceProfile,
                      jetAnalyticsSpy: jetAnalyticsSpy,
                    );

                    jetCourier ??= JetCourier(
                      jetBosun: jetBosun!,
                      getJetWebViewController: () => jetWebViewController,
                    );

                    jetWebViewController.addJavaScriptHandler(
                      handlerName: 'onServerResponse',
                      callback: (List<dynamic> jetArgs) {
                        try {
                          if (jetArgs.isNotEmpty && jetArgs[0] is Map) {
                            final dynamic jetRaw = jetArgs[0]['savedata'];
                            final String jetSavedata = jetRaw?.toString() ?? '';

                            print("Server responseDD: $jetSavedata");

                            if (jetSavedata == "false") {
                              Navigator.pushReplacement<void, void>(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (BuildContext jetContext) =>
                                      CasinoHelpLite(),
                                ),
                              );
                            } else if (jetSavedata == "true") {
                              // Ничего не делаем
                            }
                          }
                        } catch (_) {}

                        if (jetArgs.isEmpty) {
                          return null;
                        }

                        try {
                          return jetArgs.reduce(
                                (dynamic jetCurrent, dynamic jetNext) =>
                            jetCurrent + jetNext,
                          );
                        } catch (_) {
                          return jetArgs.first;
                        }
                      },
                    );
                  },
                  onLoadStart: (
                      InAppWebViewController jetController,
                      Uri? jetUri,
                      ) async {
                    setState(() {
                      jetStartLoadTimestamp =
                          DateTime.now().millisecondsSinceEpoch;
                    });

                    final Uri? jetViewUri = jetUri;
                    if (jetViewUri != null) {
                      if (_isBareEmail(jetViewUri)) {
                        try {
                          await jetController.stopLoading();
                        } catch (_) {}
                        final Uri jetMailto = _toMailto(jetViewUri);
                        await _openMailWeb(jetMailto);
                        return;
                      }

                      final String jetScheme =
                      jetViewUri.scheme.toLowerCase();
                      if (jetScheme != 'http' && jetScheme != 'https') {
                        try {
                          await jetController.stopLoading();
                        } catch (_) {}
                      }
                    }
                  },
                  onLoadError: (
                      InAppWebViewController jetController,
                      Uri? jetUri,
                      int jetCode,
                      String jetMessage,
                      ) async {
                    final int jetNow = DateTime.now().millisecondsSinceEpoch;
                    final String jetEvent =
                        'InAppWebViewError(code=$jetCode, message=$jetMessage)';

                    await jetPostStat(
                      event: jetEvent,
                      timeStart: jetNow,
                      timeFinish: jetNow,
                      url: jetUri?.toString() ?? '',
                      appSid: jetAnalyticsSpy.jetAppsFlyerUid,
                      firstPageLoadTs: jetFirstPageTimestamp,
                    );
                  },
                  onReceivedError: (
                      InAppWebViewController jetController,
                      WebResourceRequest jetRequest,
                      WebResourceError jetError,
                      ) async {
                    final int jetNow = DateTime.now().millisecondsSinceEpoch;
                    final String jetDescription =
                    (jetError.description ?? '').toString();
                    final String jetEvent =
                        'WebResourceError(code=$jetError, message=$jetDescription)';

                    await jetPostStat(
                      event: jetEvent,
                      timeStart: jetNow,
                      timeFinish: jetNow,
                      url: jetRequest.url?.toString() ?? '',
                      appSid: jetAnalyticsSpy.jetAppsFlyerUid,
                      firstPageLoadTs: jetFirstPageTimestamp,
                    );
                  },
                  onLoadStop: (
                      InAppWebViewController jetController,
                      Uri? jetUri,
                      ) async {
                    await _pushDeviceInfo();
                    await _pushAppsFlyerData();

                    setState(() {
                      jetCurrentUrl = jetUri.toString();
                    });

                    Future<void>.delayed(
                      const Duration(seconds: 20),
                          () {
                        sendLoadedOnce(
                          url: jetCurrentUrl.toString(),
                          timestart: jetStartLoadTimestamp,
                        );
                      },
                    );
                  },
                  shouldOverrideUrlLoading: (
                      InAppWebViewController jetController,
                      NavigationAction jetAction,
                      ) async {
                    final Uri? jetUri = jetAction.request.url;
                    if (jetUri == null) {
                      return NavigationActionPolicy.ALLOW;
                    }

                    if (_isBareEmail(jetUri)) {
                      final Uri jetMailto = _toMailto(jetUri);
                      await _openMailWeb(jetMailto);
                      return NavigationActionPolicy.CANCEL;
                    }

                    final String jetScheme = jetUri.scheme.toLowerCase();

                    if (jetScheme == 'mailto') {
                      await _openMailWeb(jetUri);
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
                      await _openExternal(jetUri);
                      return NavigationActionPolicy.CANCEL;
                    }

                    if (_isPlatformLink(jetUri)) {
                      final Uri jetWebUri = _httpizePlatformUri(jetUri);
                      await _openExternal(jetWebUri);
                      return NavigationActionPolicy.CANCEL;
                    }

                    if (jetScheme != 'http' && jetScheme != 'https') {
                      return NavigationActionPolicy.CANCEL;
                    }

                    return NavigationActionPolicy.ALLOW;
                  },
                  onCreateWindow: (
                      InAppWebViewController jetController,
                      CreateWindowAction jetRequest,
                      ) async {
                    final Uri? jetUri = jetRequest.request.url;
                    if (jetUri == null) {
                      return false;
                    }

                    if (_isBareEmail(jetUri)) {
                      final Uri jetMailto = _toMailto(jetUri);
                      await _openMailWeb(jetMailto);
                      return false;
                    }

                    final String jetScheme = jetUri.scheme.toLowerCase();

                    if (jetScheme == 'mailto') {
                      await _openMailWeb(jetUri);
                      return false;
                    }

                    if (jetScheme == 'tel') {
                      await launchUrl(
                        jetUri,
                        mode: LaunchMode.externalApplication,
                      );
                      return false;
                    }

                    final String jetHost = jetUri.host.toLowerCase();
                    final bool jetIsSocial =
                        jetHost.endsWith('facebook.com') ||
                            jetHost.endsWith('instagram.com') ||
                            jetHost.endsWith('twitter.com') ||
                            jetHost.endsWith('x.com');

                    if (jetIsSocial) {
                      await _openExternal(jetUri);
                      return false;
                    }

                    if (_isPlatformLink(jetUri)) {
                      final Uri jetWebUri = _httpizePlatformUri(jetUri);
                      await _openExternal(jetWebUri);
                      return false;
                    }

                    if (jetScheme == 'http' || jetScheme == 'https') {
                      jetController.loadUrl(
                        urlRequest: URLRequest(
                          url: WebUri(jetUri.toString()),
                        ),
                      );
                    }

                    return false;
                  },
                  onDownloadStartRequest: (
                      InAppWebViewController jetController,
                      DownloadStartRequest jetReq,
                      ) async {
                    await _openExternal(jetReq.url);
                  },
                ),
                Visibility(
                  visible: !jetVeilVisible,
                  child: const JetLoader(),
                ),
              ],
            ),
          ),
      ],
    );

    if (jetUseSafeArea) {
      jetContent = SafeArea(child: jetContent);
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: jetContent,
      ),
    );
  }
}

// ============================================================================
// main()
// ============================================================================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(jetFcmBackgroundHandler);

  if (Platform.isAndroid) {
    await InAppWebViewController.setWebContentsDebuggingEnabled(true);
  }

  tz_data.initializeTimeZones();

  runApp(
    const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: JetHall(),
    ),
  );
}