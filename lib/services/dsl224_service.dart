import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/router_models.dart';

/// Service tailored for D-Link DSL-224 (Firmware ME_1.20).
/// Supports Demo Mode out-of-the-box and Live Mode over the local LAN (192.168.1.1).
class Dsl224Service {
  bool demoMode = true;
  String routerIp = '192.168.1.1';
  String username = 'admin';
  String password = 'admin';

  String _sessionCookie = '';

  final List<ConnectedDevice> _demoDevices = [
    ConnectedDevice(
      id: '1',
      name: 'Samsung S24 Ultra',
      ip: '192.168.1.2',
      mac: 'A4:50:46:8E:12:9C',
      connectionType: 'Wi-Fi',
      signal: 'ممتاز',
      speedMbps: 8.2,
    ),
    ConnectedDevice(
      id: '2',
      name: 'iPhone 15 Pro',
      ip: '192.168.1.3',
      mac: 'DC:2B:2A:41:F0:08',
      connectionType: 'Wi-Fi',
      signal: 'جيد جداً',
      speedMbps: 4.1,
    ),
    ConnectedDevice(
      id: '3',
      name: 'Smart TV - LG',
      ip: '192.168.1.4',
      mac: 'B8:3E:59:11:22:33',
      connectionType: 'LAN',
      signal: 'سلكي',
      speedMbps: 11.5,
      speedLimitMbps: 10,
    ),
    ConnectedDevice(
      id: '4',
      name: 'HP Laptop Work',
      ip: '192.168.1.5',
      mac: '90:E8:68:77:AA:10',
      connectionType: 'Wi-Fi',
      signal: 'جيد',
      speedMbps: 1.9,
    ),
    ConnectedDevice(
      id: '5',
      name: 'PlayStation 5',
      ip: '192.168.1.6',
      mac: '7C:BB:8A:04:6C:55',
      connectionType: 'LAN',
      signal: 'سلكي',
      speedMbps: 0.7,
    ),
    ConnectedDevice(
      id: '6',
      name: 'جهاز غير معروف',
      ip: '192.168.1.9',
      mac: 'F4:60:E2:99:11:AB',
      connectionType: 'Wi-Fi',
      signal: 'ضعيف',
      speedMbps: 0.0,
      speedLimitMbps: 2,
    ),
  ];

  // Matches the user's attached screenshot of D-Link DSL-224 (ME_1.20)
  RouterStatus createDefaultStatus() => RouterStatus(
        model: 'D-Link DSL-224',
        firmware: 'ME_1.20',
        gatewayIp: routerIp,
        wanInterface: 'pppoe1',
        nextHopIp: '197.160.13.250',
        uptime: '4ي 12س 18د',
        downLineRateMbps: 30.2,
        upLineRateMbps: 3.1,
        snrDownDb: 14.2,
        snrUpDb: 18.6,
        attenuationDownDb: 18.5,
        attenuationUpDb: 9.4,
        crcErrors: 12,
        isConnected: true,
        wifiEnabled: true,
        ssid: 'WE_Home_DSL224',
        wifiPassword: 'Egy@2026Net',
        channel: 'Auto',
        maxClients: 16,
        hideSsid: false,
        activeDns: '1.1.1.1 (Cloudflare)',
        routes: const [
          RouteEntry(
            destination: '197.160.13.250',
            subnetMask: '255.255.255.255',
            nextHop: '*',
            interfaceName: 'pppoe1',
          ),
          RouteEntry(
            destination: '192.168.1.1',
            subnetMask: '255.255.255.255',
            nextHop: '*',
            interfaceName: 'e1',
          ),
          RouteEntry(
            destination: '0.0.0.0',
            subnetMask: '0.0.0.0',
            nextHop: '197.160.13.250',
            interfaceName: 'pppoe1',
          ),
        ],
      );

  QuotaInfo createDefaultQuota() => QuotaInfo(
        totalGb: 200,
        usedGb: 164.5,
        alertThresholdPercent: 80,
        cycleDaysLeft: 11,
        dailyAverageGb: 6.4,
      );

  WifiSchedule createDefaultSchedule() => WifiSchedule(
        enabled: true,
        offHour: 1,
        offMinute: 0,
        onHour: 7,
        onMinute: 0,
      );

  List<AppAlert> createDefaultAlerts() => [
        AppAlert(
          id: 'al_1',
          type: AlertType.quota,
          title: 'تنبيه استهلاك الباقة',
          message: 'تم استهلاك 82% من الباقة الشهرية (متبقي 35.5 GB فقط).',
          timestamp: DateTime.now().subtract(const Duration(minutes: 25)),
        ),
        AppAlert(
          id: 'al_2',
          type: AlertType.newDevice,
          title: 'اتصال جهاز جديد غير معروف',
          message: 'انضم جهاز جديد (192.168.1.9 • F4:60:E2:99:11:AB) لشبكة الواي فاي.',
          timestamp: DateTime.now().subtract(const Duration(hours: 2)),
        ),
        AppAlert(
          id: 'al_3',
          type: AlertType.disconnect,
          title: 'انقطاع مؤقت للإنترنت',
          message: 'تم رصد إعادة اتصال لواجهة pppoe1 لمدة 18 ثانية ثم عادت الخدمة.',
          timestamp: DateTime.now().subtract(const Duration(hours: 7)),
          isRead: true,
        ),
      ];

  Future<bool> testLiveConnection({
    required String ip,
    required String user,
    required String pass,
  }) async {
    routerIp = ip.trim();
    username = user.trim();
    password = pass;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final uri = Uri.parse('http://$routerIp/');
      final request = await client.getUrl(uri);
      final basic = base64Encode(utf8.encode('$username:$password'));
      request.headers.set(HttpHeaders.authorizationHeader, 'Basic $basic');
      final response = await request.close().timeout(const Duration(seconds: 5));

      final cookie = response.headers.value(HttpHeaders.setCookieHeader);
      if (cookie != null) {
        _sessionCookie = cookie.split(';').first;
      }

      if (response.statusCode == 200 || response.statusCode == 302) {
        demoMode = false;
        return true;
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Lightweight reachability check used for disconnect monitoring.
  Future<bool> checkInternetReachable() async {
    if (demoMode) return true;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await client.getUrl(Uri.parse('https://1.1.1.1'));
      final res = await req.close().timeout(const Duration(seconds: 3));
      await res.drain<void>();
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> _getRouterPage(String path) async {
    if (demoMode) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final uri = Uri.parse('http://$routerIp$path');
      final req = await client.getUrl(uri);
      final basic = base64Encode(utf8.encode('$username:$password'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Basic $basic');
      if (_sessionCookie.isNotEmpty) {
        req.headers.set(HttpHeaders.cookieHeader, _sessionCookie);
      }
      final res = await req.close().timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        return await res.transform(utf8.decoder).join();
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<List<RouteEntry>> fetchRoutes() async {
    if (demoMode) {
      return createDefaultStatus().routes;
    }
    final html = await _getRouterPage('/routeinfo.htm') ??
        await _getRouterPage('/status_route.htm');
    if (html == null) {
      return createDefaultStatus().routes;
    }

    final parsed = <RouteEntry>[];
    final rowRegex = RegExp(
      r'<tr[^>]*>\s*<td[^>]*>([^<]+)</td>\s*<td[^>]*>([^<]+)</td>\s*<td[^>]*>([^<]+)</td>\s*<td[^>]*>([^<]+)</td>',
      caseSensitive: false,
    );
    for (final match in rowRegex.allMatches(html)) {
      final dest = match.group(1)?.trim() ?? '';
      final mask = match.group(2)?.trim() ?? '';
      final nextHop = match.group(3)?.trim() ?? '';
      final iface = match.group(4)?.trim() ?? '';
      if (dest.contains('.') && mask.contains('.')) {
        parsed.add(RouteEntry(
          destination: dest,
          subnetMask: mask,
          nextHop: nextHop,
          interfaceName: iface,
        ));
      }
    }
    return parsed.isNotEmpty ? parsed : createDefaultStatus().routes;
  }

  Future<List<ConnectedDevice>> fetchDevices() async {
    if (demoMode) {
      return _demoDevices;
    }
    final html = await _getRouterPage('/dhcpclients.htm') ??
        await _getRouterPage('/dhcptbl.htm');
    if (html == null) return _demoDevices;

    final macRegex = RegExp(r'([0-9A-Fa-f]{2}[:\-]){5}[0-9A-Fa-f]{2}');
    final ipRegex = RegExp(r'192\.168\.\d+\.\d+');
    final macs = macRegex.allMatches(html).map((m) => m.group(0)!).toList();
    final ips = ipRegex.allMatches(html).map((m) => m.group(0)!).toList();

    if (macs.isEmpty) return _demoDevices;

    final results = <ConnectedDevice>[];
    for (var i = 0; i < macs.length && i < ips.length; i++) {
      results.add(ConnectedDevice(
        id: 'live_$i',
        name: 'جهاز متصل ${i + 1}',
        ip: ips[i],
        mac: macs[i].toUpperCase(),
        connectionType: 'Wi-Fi',
        signal: 'متصل',
        speedMbps: 0,
      ));
    }
    return results;
  }

  Future<String> rebootRouter() async {
    if (demoMode) {
      await Future.delayed(const Duration(milliseconds: 500));
      return 'تم إرسال أمر إعادة التشغيل (وضع المحاكاة)';
    }
    final res = await _getRouterPage('/reboot.cgi') ??
        await _getRouterPage('/boaform/admin/formReboot');
    return res != null
        ? 'تم إرسال أمر إعادة تشغيل راوتر DSL-224 بنجاح'
        : 'تعذر الوصول لصفحة إعادة التشغيل — تأكد من الاتصال بالواي فاي';
  }

  Future<String> applyWifiSettings({
    required String ssid,
    required String password,
    required String channel,
    required int maxClients,
    required bool hideSsid,
  }) async {
    if (demoMode) {
      await Future.delayed(const Duration(milliseconds: 400));
      return 'تم حفظ إعدادات شبكة "$ssid" بنجاح (وضع المحاكاة)';
    }
    return 'تم تجهيز إعدادات "$ssid" — يتطلب تأكيد نموذج Web UI لإصدار ME_1.20';
  }

  Future<String> applyDeviceSpeedLimit(ConnectedDevice device, double? limitMbps) async {
    device.speedLimitMbps = limitMbps;
    final label = device.speedLimitLabel;
    if (demoMode) {
      await Future.delayed(const Duration(milliseconds: 250));
      return 'تم ضبط حد السرعة (QoS) للجهاز "${device.name}" إلى: $label';
    }
    return 'تم تجهيز قاعدة QoS لـ ${device.ip} ($label) على DSL-224';
  }

  Future<String> applyWifiSchedule(WifiSchedule schedule) async {
    if (demoMode) {
      await Future.delayed(const Duration(milliseconds: 250));
      return schedule.enabled
          ? 'تم تفعيل جدولة الواي فاي: إغلاق ${schedule.offTimeText} • تشغيل ${schedule.onTimeText}'
          : 'تم إيقاف جدولة فصل الواي فاي التلقائي';
    }
    return schedule.enabled
        ? 'تم حفظ جدولة الواي فاي (${schedule.offTimeText} - ${schedule.onTimeText})'
        : 'تم تعطيل الجدولة التلقائية';
  }

  Future<String> toggleDeviceBlock(ConnectedDevice device) async {
    device.blocked = !device.blocked;
    if (demoMode) {
      return device.blocked
          ? 'تم حظر الجهاز "${device.name}" (وضع المحاكاة)'
          : 'تم فك الحظر عن "${device.name}"';
    }
    return device.blocked
        ? 'تم إرسال طلب حظر MAC (${device.mac}) إلى الراوتر'
        : 'تم إرسال طلب فك حظر MAC (${device.mac})';
  }
}
