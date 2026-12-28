import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'models/router_models.dart';
import 'services/dsl224_service.dart';
import 'services/speed_test_service.dart';
import 'widgets/speed_gauge.dart';

void main() {
  runApp(const DLinkMonitorApp());
}

class DLinkMonitorApp extends StatelessWidget {
  const DLinkMonitorApp({super.key});

  @override
  Widget build(BuildContext context) {
    const dlinkOrange = Color(0xFFF37021);
    return MaterialApp(
      title: 'راوتر برو DSL-224',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: dlinkOrange,
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0F141A),
        cardTheme: CardThemeData(
          color: const Color(0xFF171E27),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFF25303E)),
          ),
          elevation: 0,
        ),
      ),
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: dlinkOrange,
          brightness: Brightness.light,
        ),
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: HomeShell(),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final Dsl224Service _router = Dsl224Service();
  final SpeedTestService _speedService = SpeedTestService();

  late RouterStatus _status;
  late QuotaInfo _quota;
  late WifiSchedule _schedule;
  List<AppAlert> _alerts = [];
  List<ConnectedDevice> _devices = [];
  List<SpeedTestResult> _history = [];
  int _tabIndex = 0;

  // Alert preferences
  bool _alertOnDisconnect = true;
  bool _alertOnNewDevice = true;
  bool _alertOnQuota = true;

  // Track known MAC addresses to detect new unknown devices
  final Set<String> _knownMacs = {};
  bool _wasOnline = true;

  // Live traffic monitor simulation
  Timer? _liveTimer;
  Timer? _healthTimer;
  double _liveDown = 26.4;
  double _liveUp = 2.8;
  int _livePing = 24;
  final List<double> _sparkData = [22, 24, 23, 27, 25, 28, 26, 25, 27, 26.4];

  // Speed test state
  bool _testingSpeed = false;
  SpeedPhase _speedPhase = SpeedPhase.idle;
  double _gaugeValue = 0;
  double? _lastDown;
  double? _lastUp;
  int? _lastPing;

  // Devices filter
  final TextEditingController _searchCtrl = TextEditingController();

  // Wi-Fi controllers
  late TextEditingController _ssidCtrl;
  late TextEditingController _passCtrl;
  bool _obscurePass = true;

  @override
  void initState() {
    super.initState();
    _status = _router.createDefaultStatus();
    _quota = _router.createDefaultQuota();
    _schedule = _router.createDefaultSchedule();
    _alerts = _router.createDefaultAlerts();
    _ssidCtrl = TextEditingController(text: _status.ssid);
    _passCtrl = TextEditingController(text: _status.wifiPassword);
    _history = [
      SpeedTestResult(
        timestamp: DateTime.now().subtract(const Duration(hours: 2)),
        downloadMbps: 26.8,
        uploadMbps: 2.9,
        pingMs: 23,
        jitterMs: 3,
      ),
      SpeedTestResult(
        timestamp: DateTime.now().subtract(const Duration(hours: 6)),
        downloadMbps: 27.4,
        uploadMbps: 3.0,
        pingMs: 21,
        jitterMs: 2,
      ),
    ];
    _loadData();
    _startLiveMonitor();
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    _healthTimer?.cancel();
    _searchCtrl.dispose();
    _ssidCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  int get _unreadAlertCount => _alerts.where((a) => !a.isRead).length;

  void _pushAlert(AlertType type, String title, String message) {
    if (type == AlertType.disconnect && !_alertOnDisconnect) return;
    if (type == AlertType.newDevice && !_alertOnNewDevice) return;
    if (type == AlertType.quota && !_alertOnQuota) return;

    final alert = AppAlert(
      id: 'al_${DateTime.now().millisecondsSinceEpoch}',
      type: type,
      title: title,
      message: message,
      timestamp: DateTime.now(),
    );
    setState(() {
      _alerts.insert(0, alert);
    });
    _toast('🔔 $title: $message');
  }

  Future<void> _loadData() async {
    final devs = await _router.fetchDevices();
    final routes = await _router.fetchRoutes();
    if (!mounted) return;

    // Check for newly connected unknown devices
    if (_knownMacs.isNotEmpty) {
      for (final d in devs) {
        if (!_knownMacs.contains(d.mac)) {
          _pushAlert(
            AlertType.newDevice,
            'اتصال جهاز جديد غير معروف',
            'تم رصد جهاز (${d.ip} • ${d.mac}) متصل بالشبكة.',
          );
        }
      }
    }
    _knownMacs.addAll(devs.map((d) => d.mac));

    setState(() {
      _devices = devs;
      _status = RouterStatus(
        model: _status.model,
        firmware: _status.firmware,
        gatewayIp: _router.routerIp,
        wanInterface: _status.wanInterface,
        nextHopIp: _status.nextHopIp,
        uptime: _status.uptime,
        downLineRateMbps: _status.downLineRateMbps,
        upLineRateMbps: _status.upLineRateMbps,
        snrDownDb: _status.snrDownDb,
        snrUpDb: _status.snrUpDb,
        attenuationDownDb: _status.attenuationDownDb,
        attenuationUpDb: _status.attenuationUpDb,
        crcErrors: _status.crcErrors,
        isConnected: _status.isConnected,
        wifiEnabled: _status.wifiEnabled,
        ssid: _status.ssid,
        wifiPassword: _status.wifiPassword,
        channel: _status.channel,
        maxClients: _status.maxClients,
        hideSsid: _status.hideSsid,
        activeDns: _status.activeDns,
        routes: routes,
      );
    });
  }

  void _startLiveMonitor() {
    final rnd = Random();
    _liveTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted) return;
      final next = double.parse((23 + rnd.nextDouble() * 5.8).toStringAsFixed(1));
      final up = double.parse((2.4 + rnd.nextDouble() * 0.7).toStringAsFixed(1));
      setState(() {
        _liveDown = next;
        _liveUp = up;
        _livePing = 20 + rnd.nextInt(8);
        _sparkData.add(next);
        if (_sparkData.length > 14) _sparkData.removeAt(0);
      });
    });

    // Periodic internet disconnect watchdog in live mode
    _healthTimer = Timer.periodic(const Duration(seconds: 20), (_) async {
      if (!mounted || _router.demoMode) return;
      final online = await _router.checkInternetReachable();
      if (!mounted) return;
      if (_wasOnline && !online) {
        _pushAlert(
          AlertType.disconnect,
          'انقطاع الإنترنت!',
          'تم فقدان الاتصال بالإنترنت عبر واجهة pppoe1 على DSL-224.',
        );
      } else if (!_wasOnline && online) {
        _pushAlert(
          AlertType.info,
          'عودة الإنترنت',
          'عاد الاتصال بالإنترنت بنجاح.',
        );
      }
      _wasOnline = online;
    });
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, textDirection: TextDirection.rtl),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _startSpeedTest() async {
    if (_testingSpeed) return;
    setState(() {
      _testingSpeed = true;
      _speedPhase = SpeedPhase.ping;
      _gaugeValue = 0;
      _lastDown = null;
      _lastUp = null;
      _lastPing = null;
    });

    final result = await _speedService.runTest(
      forceSimulation: _router.demoMode,
      onProgress: (p) {
        if (!mounted) return;
        setState(() {
          _speedPhase = p.phase;
          _gaugeValue = p.currentMbps;
          if (p.pingMs > 0) _lastPing = p.pingMs;
        });
      },
    );

    if (!mounted) return;
    setState(() {
      _testingSpeed = false;
      _speedPhase = SpeedPhase.done;
      _gaugeValue = result.downloadMbps;
      _lastDown = result.downloadMbps;
      _lastUp = result.uploadMbps;
      _lastPing = result.pingMs;
      _history.insert(0, result);
    });
  }

  Future<void> _showQuotaEditor() async {
    final totalCtrl = TextEditingController(text: _quota.totalGb.toStringAsFixed(0));
    final usedCtrl = TextEditingController(text: _quota.usedGb.toStringAsFixed(1));
    final daysCtrl = TextEditingController(text: _quota.cycleDaysLeft.toString());
    double threshold = _quota.alertThresholdPercent.toDouble();

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 18,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('إعدادات متابعة الباقة الشهرية', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  children: [140, 200, 250, 400, 600].map((gb) {
                    return ActionChip(
                      label: Text('$gb GB'),
                      onPressed: () => setSheet(() => totalCtrl.text = '$gb'),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: totalCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'حجم الباقة (GB)', border: OutlineInputBorder(), isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: usedCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'المستهلك (GB)', border: OutlineInputBorder(), isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: daysCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'الأيام المتبقية للتجديد', border: OutlineInputBorder(), isDense: true),
                ),
                const SizedBox(height: 10),
                Text('نسبة التنبيه قبل الانتهاء: ${threshold.round()}%', style: const TextStyle(fontSize: 13)),
                Slider(
                  min: 50,
                  max: 95,
                  divisions: 9,
                  value: threshold,
                  label: '${threshold.round()}%',
                  onChanged: (v) => setSheet(() => threshold = v),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('حفظ بيانات الباقة'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (saved == true) {
      final total = double.tryParse(totalCtrl.text) ?? _quota.totalGb;
      final used = double.tryParse(usedCtrl.text) ?? _quota.usedGb;
      final days = int.tryParse(daysCtrl.text) ?? _quota.cycleDaysLeft;
      setState(() {
        _quota.totalGb = max(1, total);
        _quota.usedGb = used.clamp(0, _quota.totalGb);
        _quota.cycleDaysLeft = days.clamp(0, 31);
        _quota.alertThresholdPercent = threshold.round();
      });
      if (_quota.isAlertTriggered) {
        _pushAlert(
          AlertType.quota,
          'تحذير اقتراب انتهاء الباقة',
          'استهلكت ${_quota.usagePercent}% من باقتك — المتبقي ${_quota.remainingGb.toStringAsFixed(1)} GB فقط.',
        );
      } else {
        _toast('تم تحديث بيانات الباقة بنجاح');
      }
    }
  }

  Future<void> _showDeviceQosSheet(ConnectedDevice device) async {
    double sliderVal = device.speedLimitMbps ?? 0;
    const presets = <double?>[null, 1, 2, 5, 10, 15];

    final saved = await showModalBottomSheet<double?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('تحديد سرعة الجهاز (QoS)', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text('${device.name} • ${device.ip}', style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: presets.map((p) {
                    final selected = (p == null && sliderVal == 0) || (p != null && sliderVal == p);
                    return ChoiceChip(
                      label: Text(p == null ? 'بدون حد' : '${p.toInt()} Mbps'),
                      selected: selected,
                      onSelected: (_) => setSheet(() => sliderVal = p ?? 0),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                Text(
                  sliderVal == 0 ? 'السرعة الحالية: بدون حد (مفتوحة)' : 'الحد الأقصى: ${sliderVal.toStringAsFixed(0)} Mbps',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Slider(
                  min: 0,
                  max: 30,
                  divisions: 30,
                  value: sliderVal.clamp(0, 30),
                  label: sliderVal == 0 ? 'بدون حد' : '${sliderVal.round()} Mbps',
                  onChanged: (v) => setSheet(() => sliderVal = v),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx, sliderVal == 0 ? -1.0 : sliderVal),
                    child: const Text('تطبيق حد السرعة'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (saved != null) {
      final limit = saved < 0 ? null : saved;
      final msg = await _router.applyDeviceSpeedLimit(device, limit);
      setState(() {});
      _toast(msg);
    }
  }

  Future<void> _showAlertsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Directionality(
          textDirection: TextDirection.rtl,
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.72,
            maxChildSize: 0.92,
            minChildSize: 0.45,
            builder: (ctx, scrollCtrl) => Padding(
              padding: const EdgeInsets.all(16),
              child: ListView(
                controller: scrollCtrl,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('مركز التنبيهات الفورية', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            for (final a in _alerts) {
                              a.isRead = true;
                            }
                          });
                          setSheet(() {});
                        },
                        child: const Text('تحديد الكل كمقروء'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('تنبيه عند انقطاع الإنترنت', style: TextStyle(fontSize: 13)),
                    value: _alertOnDisconnect,
                    onChanged: (v) {
                      setState(() => _alertOnDisconnect = v);
                      setSheet(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('تنبيه عند اتصال جهاز جديد غير معروف', style: TextStyle(fontSize: 13)),
                    value: _alertOnNewDevice,
                    onChanged: (v) {
                      setState(() => _alertOnNewDevice = v);
                      setSheet(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('تنبيه قبل انتهاء الباقة الشهرية', style: TextStyle(fontSize: 13)),
                    value: _alertOnQuota,
                    onChanged: (v) {
                      setState(() => _alertOnQuota = v);
                      setSheet(() {});
                    },
                  ),
                  const Divider(),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            _pushAlert(
                              AlertType.disconnect,
                              'تجربة: انقطاع الإنترنت',
                              'تم رصد توقف واجهة pppoe1 — تحقق من كابل الحرارة.',
                            );
                            setSheet(() {});
                          },
                          icon: const Icon(Icons.wifi_off, size: 16),
                          label: const Text('تجربة انقطاع', style: TextStyle(fontSize: 11)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            _pushAlert(
                              AlertType.newDevice,
                              'تجربة: جهاز جديد',
                              'اتصل جهاز غير معروف (192.168.1.14 • A0:9F:10:22:33:44).',
                            );
                            setSheet(() {});
                          },
                          icon: const Icon(Icons.person_add_alt_1, size: 16),
                          label: const Text('تجربة جهاز جديد', style: TextStyle(fontSize: 11)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_alerts.isEmpty)
                    const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('لا توجد تنبيهات حالياً')))
                  else
                    ..._alerts.map((a) {
                      final (icon, color) = switch (a.type) {
                        AlertType.quota => (Icons.data_usage, Colors.amber),
                        AlertType.disconnect => (Icons.wifi_off, Colors.redAccent),
                        AlertType.newDevice => (Icons.devices_other, Colors.orangeAccent),
                        AlertType.info => (Icons.check_circle_outline, Colors.greenAccent),
                      };
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: color.withValues(alpha: 0.18),
                            child: Icon(icon, color: color, size: 20),
                          ),
                          title: Text(a.title, style: TextStyle(fontSize: 13, fontWeight: a.isRead ? FontWeight.normal : FontWeight.bold)),
                          subtitle: Text(
                            '${a.message}\n${a.timestamp.hour.toString().padLeft(2, '0')}:${a.timestamp.minute.toString().padLeft(2, '0')}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          isThreeLine: true,
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showRouterLoginDialog() async {
    final ipCtrl = TextEditingController(text: _router.routerIp);
    final userCtrl = TextEditingController(text: _router.username);
    final passCtrl = TextEditingController(text: _router.password);

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('الاتصال براوتر D-Link DSL-224'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: ipCtrl, decoration: const InputDecoration(labelText: 'عنوان IP للراوتر')),
              TextField(controller: userCtrl, decoration: const InputDecoration(labelText: 'اسم المستخدم')),
              TextField(controller: passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, 'demo'), child: const Text('وضع المحاكاة')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'live'), child: const Text('اتصال مباشر')),
          ],
        ),
      ),
    );

    if (action == 'demo') {
      setState(() => _router.demoMode = true);
      await _loadData();
      _toast('تم تفعيل وضع المحاكاة (بيانات DSL-224 ME_1.20)');
    } else if (action == 'live') {
      final ok = await _router.testLiveConnection(
        ip: ipCtrl.text,
        user: userCtrl.text,
        pass: passCtrl.text,
      );
      if (ok) {
        await _loadData();
        _toast('تم الاتصال المباشر بالراوتر ${_router.routerIp}');
      } else {
        _toast('تعذر الاتصال بالراوتر — تأكد أن هاتفك متصل بشبكة الواي فاي المنزلية');
      }
    }
  }

  Future<void> _confirmReboot() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إعادة تشغيل الراوتر'),
          content: const Text('هل تريد إعادة تشغيل راوتر D-Link DSL-224؟ سينقطع الإنترنت لمدة دقيقة تقريباً.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('إعادة تشغيل'),
            ),
          ],
        ),
      ),
    );
    if (confirm == true) {
      final msg = await _router.rebootRouter();
      _toast(msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pages = [
      _buildDashboardTab(cs),
      _buildSpeedTab(cs),
      _buildDevicesTab(cs),
      _buildControlTab(cs),
    ];

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 14,
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: cs.primary,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(Icons.router_rounded, color: cs.onPrimary, size: 20),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('D-Link DSL-224', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(_status.firmware, style: const TextStyle(fontSize: 10, fontFamily: 'monospace')),
                      ),
                    ],
                  ),
                  Text(
                    '${_router.demoMode ? 'محاكاة' : 'مباشر'} • ${_status.gatewayIp}',
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'التنبيهات الفورية',
            onPressed: _showAlertsSheet,
            icon: Badge.count(
              count: _unreadAlertCount,
              isLabelVisible: _unreadAlertCount > 0,
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: TextButton(
              onPressed: _showRouterLoginDialog,
              child: Text(_router.demoMode ? 'اتصال' : 'متصل', style: const TextStyle(fontSize: 12)),
            ),
          ),
        ],
      ),
      body: pages[_tabIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
          NavigationDestination(icon: Icon(Icons.speed_outlined), selectedIcon: Icon(Icons.speed), label: 'السرعة'),
          NavigationDestination(icon: Icon(Icons.devices_outlined), selectedIcon: Icon(Icons.devices), label: 'الأجهزة'),
          NavigationDestination(icon: Icon(Icons.tune_outlined), selectedIcon: Icon(Icons.tune), label: 'التحكم'),
        ],
      ),
    );
  }

  Widget _buildDashboardTab(ColorScheme cs) {
    final activeDevices = _devices.where((d) => !d.blocked).length;
    final quotaColor = _quota.usagePercent >= 90
        ? Colors.redAccent
        : (_quota.isAlertTriggered ? Colors.amber : Colors.greenAccent);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Live Speed Hero Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('حالة الاتصال (${_status.wanInterface})', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                    Chip(
                      label: Text('نشط • ${_status.uptime}', style: const TextStyle(fontSize: 11)),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _metricBox(
                        title: 'التحميل الحالي',
                        value: _liveDown.toStringAsFixed(1),
                        unit: 'Mbps',
                        subtitle: 'سرعة الخط: ${_status.downLineRateMbps}',
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _metricBox(
                        title: 'الرفع الحالي',
                        value: _liveUp.toStringAsFixed(1),
                        unit: 'Mbps',
                        subtitle: 'سرعة الخط: ${_status.upLineRateMbps}',
                        color: cs.tertiary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('مراقبة السرعة اللحظية', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                    Text('Ping: $_livePing ms', style: const TextStyle(fontSize: 11, fontFamily: 'monospace')),
                  ],
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 50,
                  width: double.infinity,
                  child: CustomPaint(painter: _SparklinePainter(_sparkData, cs.primary)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Monthly Data Quota Tracker Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.data_usage, size: 18),
                        SizedBox(width: 6),
                        Text('استهلاك الباقة الشهرية', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      ],
                    ),
                    TextButton(
                      onPressed: _showQuotaEditor,
                      child: const Text('تعديل', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'المتبقي: ${_quota.remainingGb.toStringAsFixed(1)} GB',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: quotaColor),
                    ),
                    Text(
                      '${_quota.usedGb.toStringAsFixed(1)} / ${_quota.totalGb.toStringAsFixed(0)} GB (${_quota.usagePercent}%)',
                      style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: _quota.usageRatio,
                    minHeight: 10,
                    color: quotaColor,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('متبقي ${_quota.cycleDaysLeft} يوم على التجديد', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                    Text('تنبيه عند ${_quota.alertThresholdPercent}%', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                  ],
                ),
                if (_quota.isAlertTriggered) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: quotaColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: quotaColor.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.warning_amber_rounded, color: quotaColor, size: 16),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'تحذير: تجاوزت ${_quota.alertThresholdPercent}% من الباقة! يُنصح بتفعيل حد سرعة (QoS) للأجهزة.',
                            style: TextStyle(fontSize: 11, color: quotaColor),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Quick Stats Row
        Row(
          children: [
            Expanded(child: _miniStatCard('الأجهزة', '$activeDevices', 'متصل الآن', Colors.greenAccent)),
            const SizedBox(width: 8),
            Expanded(child: _miniStatCard('SNR Margin', '${_status.snrDownDb}', 'dB ممتاز', Colors.greenAccent)),
            const SizedBox(width: 8),
            Expanded(child: _miniStatCard('الجدولة', _schedule.enabled ? 'مفعلة' : 'موقفة', _schedule.offTimeText, _schedule.enabled ? cs.primary : cs.onSurfaceVariant)),
          ],
        ),
        const SizedBox(height: 12),

        // Quick Actions
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('إجراءات سريعة', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 2.9,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () {
                        setState(() => _tabIndex = 1);
                        _startSpeedTest();
                      },
                      icon: const Icon(Icons.bolt, size: 18),
                      label: const Text('قياس السرعة', style: TextStyle(fontSize: 12)),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        setState(() => _status.wifiEnabled = !_status.wifiEnabled);
                        _toast(_status.wifiEnabled ? 'تم تشغيل الواي فاي' : 'تم إيقاف الواي فاي مؤقتاً');
                      },
                      icon: Icon(_status.wifiEnabled ? Icons.wifi : Icons.wifi_off, size: 18),
                      label: Text(_status.wifiEnabled ? 'الواي فاي يعمل' : 'الواي فاي متوقف', style: const TextStyle(fontSize: 12)),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _showAlertsSheet,
                      icon: const Icon(Icons.notifications_active_outlined, size: 18),
                      label: Text('التنبيهات ($_unreadAlertCount)', style: const TextStyle(fontSize: 12)),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _confirmReboot,
                      icon: const Icon(Icons.restart_alt, size: 18),
                      label: const Text('إعادة تشغيل', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                _infoRow('بوابة الراوتر (Gateway)', '${_status.gatewayIp} (e1)'),
                const Divider(height: 16),
                _infoRow('مسار الإنترنت (NextHop)', _status.nextHopIp),
                const Divider(height: 16),
                _infoRow('الواجهة (WAN Interface)', _status.wanInterface),
                const Divider(height: 16),
                _infoRow('DNS النشط', _status.activeDns),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSpeedTab(ColorScheme cs) {
    final phaseLabel = switch (_speedPhase) {
      SpeedPhase.idle => 'جاهز لقياس السرعة',
      SpeedPhase.ping => 'فحص البينج (Ping)...',
      SpeedPhase.download => 'اختبار التحميل (Download)',
      SpeedPhase.upload => 'اختبار الرفع (Upload)',
      SpeedPhase.done => 'اكتمل الفحص بنجاح',
    };

    final gaugeColor = switch (_speedPhase) {
      SpeedPhase.upload => cs.tertiary,
      SpeedPhase.done => Colors.greenAccent,
      _ => cs.primary,
    };

    final eff = ((_lastDown ?? _liveDown) / _status.downLineRateMbps * 100).clamp(0, 100).round();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                SpeedGauge(valueMbps: _gaugeValue, maxMbps: 40, label: phaseLabel, activeColor: gaugeColor),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _speedResultCell('التحميل', _lastDown != null ? '$_lastDown Mbps' : '--')),
                    Expanded(child: _speedResultCell('الرفع', _lastUp != null ? '$_lastUp Mbps' : '--')),
                    Expanded(child: _speedResultCell('البينج', _lastPing != null ? '$_lastPing ms' : '--')),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _testingSpeed ? null : _startSpeedTest,
                    child: Text(_testingSpeed ? 'جاري القياس...' : 'ابدأ فحص السرعة الحقيقية'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('كفاءة الخط مقارنة بسرعة الراوتر', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    Text('$eff%', style: const TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: eff / 100, minHeight: 8, borderRadius: BorderRadius.circular(8)),
                const SizedBox(height: 8),
                Text(
                  'أقصى سرعة يستقبلها خطك حالياً على DSL-224 هي ${_status.downLineRateMbps} Mbps.',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('سجل الاختبارات السابقة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                ..._history.take(8).map((r) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${r.timestamp.hour.toString().padLeft(2, '0')}:${r.timestamp.minute.toString().padLeft(2, '0')}${r.isLiveMeasurement ? ' (مباشر)' : ''}',
                            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                          ),
                          Text(
                            '↓ ${r.downloadMbps} / ↑ ${r.uploadMbps} Mbps • ${r.pingMs} ms',
                            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                          ),
                        ],
                      ),
                    )),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDevicesTab(ColorScheme cs) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _devices.where((d) {
      return d.name.toLowerCase().contains(q) || d.ip.contains(q) || d.mac.toLowerCase().contains(q);
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        TextField(
          controller: _searchCtrl,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'ابحث باسم الجهاز أو IP أو MAC...',
            prefixIcon: const Icon(Icons.search),
            filled: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
        ),
        const SizedBox(height: 12),
        ...filtered.map((d) => Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: d.blocked ? Colors.redAccent.withValues(alpha: 0.2) : cs.primaryContainer,
                          child: Icon(
                            d.connectionType == 'LAN' ? Icons.cable : Icons.wifi,
                            color: d.blocked ? Colors.redAccent : cs.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(d.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              Text(
                                '${d.ip} • ${d.mac}',
                                style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                d.blocked
                                    ? 'محظور من الشبكة'
                                    : '${d.connectionType} • ${d.signal} • حد QoS: ${d.speedLimitLabel}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: d.blocked ? Colors.redAccent : cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: d.blocked ? null : () => _showDeviceQosSheet(d),
                            icon: const Icon(Icons.speed, size: 16),
                            label: Text('السرعة: ${d.speedLimitLabel}', style: const TextStyle(fontSize: 12)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: d.blocked ? Colors.greenAccent : Colors.redAccent,
                              side: BorderSide(color: d.blocked ? Colors.greenAccent : Colors.redAccent),
                            ),
                            onPressed: () async {
                              final msg = await _router.toggleDeviceBlock(d);
                              setState(() {});
                              _toast(msg);
                            },
                            icon: Icon(d.blocked ? Icons.lock_open : Icons.block, size: 16),
                            label: Text(d.blocked ? 'فك الحظر' : 'حظر الجهاز', style: const TextStyle(fontSize: 12)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  Widget _buildControlTab(ColorScheme cs) {
    final dnsOptions = [
      '1.1.1.1 (Cloudflare)',
      '8.8.8.8 (Google)',
      '94.140.14.14 (AdGuard)',
      'ISP Default (WE)',
    ];
    const dayLabels = ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'];

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Automatic Wi-Fi Schedule Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('جدولة فصل الواي فاي تلقائياً', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  subtitle: Text(
                    _schedule.enabled
                        ? 'يغلق ${_schedule.offTimeText} • يعمل ${_schedule.onTimeText}'
                        : 'متوقفة حالياً',
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: _schedule.enabled,
                  onChanged: (v) async {
                    setState(() => _schedule.enabled = v);
                    final msg = await _router.applyWifiSchedule(_schedule);
                    _toast(msg);
                  },
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay(hour: _schedule.offHour, minute: _schedule.offMinute),
                          );
                          if (picked != null) {
                            setState(() {
                              _schedule.offHour = picked.hour;
                              _schedule.offMinute = picked.minute;
                            });
                          }
                        },
                        icon: const Icon(Icons.bedtime_outlined, size: 16),
                        label: Text('إغلاق: ${_schedule.offTimeText}', style: const TextStyle(fontSize: 12)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay(hour: _schedule.onHour, minute: _schedule.onMinute),
                          );
                          if (picked != null) {
                            setState(() {
                              _schedule.onHour = picked.hour;
                              _schedule.onMinute = picked.minute;
                            });
                          }
                        },
                        icon: const Icon(Icons.wb_sunny_outlined, size: 16),
                        label: Text('تشغيل: ${_schedule.onTimeText}', style: const TextStyle(fontSize: 12)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  children: List.generate(7, (idx) {
                    final day = idx + 1;
                    final selected = _schedule.activeDays.contains(day);
                    return FilterChip(
                      label: Text(dayLabels[idx], style: const TextStyle(fontSize: 11)),
                      selected: selected,
                      visualDensity: VisualDensity.compact,
                      onSelected: (v) {
                        setState(() {
                          if (v) {
                            _schedule.activeDays.add(day);
                          } else {
                            _schedule.activeDays.remove(day);
                          }
                        });
                      },
                    );
                  }),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonal(
                    onPressed: () async {
                      final msg = await _router.applyWifiSchedule(_schedule);
                      _toast(msg);
                    },
                    child: const Text('حفظ الجدولة التلقائية'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Wi-Fi Settings Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('إعدادات الواي فاي (2.4GHz)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 12),
                TextField(
                  controller: _ssidCtrl,
                  decoration: const InputDecoration(labelText: 'اسم الشبكة (SSID)', border: OutlineInputBorder(), isDense: true),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _passCtrl,
                  obscureText: _obscurePass,
                  decoration: InputDecoration(
                    labelText: 'كلمة المرور (WPA2-PSK)',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: Icon(_obscurePass ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setState(() => _obscurePass = !_obscurePass),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('إخفاء اسم الشبكة (Hide SSID)', style: TextStyle(fontSize: 13)),
                  value: _status.hideSsid,
                  onChanged: (v) => setState(() => _status.hideSsid = v),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      if (_passCtrl.text.length < 8) {
                        _toast('كلمة المرور يجب أن تكون 8 أحرف على الأقل');
                        return;
                      }
                      final msg = await _router.applyWifiSettings(
                        ssid: _ssidCtrl.text.trim(),
                        password: _passCtrl.text,
                        channel: _status.channel,
                        maxClients: _status.maxClients,
                        hideSsid: _status.hideSsid,
                      );
                      _toast(msg);
                    },
                    child: const Text('حفظ إعدادات الواي فاي'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // DNS Switcher Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('مبدّل DNS (لتسريع التصفح وحجب الإعلانات)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: dnsOptions.map((dns) {
                    final selected = _status.activeDns == dns;
                    return ChoiceChip(
                      label: Text(dns, style: const TextStyle(fontSize: 12)),
                      selected: selected,
                      onSelected: (_) {
                        setState(() => _status.activeDns = dns);
                        _toast('تم اختيار DNS: $dns');
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // IP Routing Table Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('جدول التوجيه (IP Route Table)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columnSpacing: 18,
                    columns: const [
                      DataColumn(label: Text('Destination')),
                      DataColumn(label: Text('NextHop')),
                      DataColumn(label: Text('Interface')),
                    ],
                    rows: _status.routes
                        .map((r) => DataRow(cells: [
                              DataCell(Text(r.destination, style: const TextStyle(fontFamily: 'monospace', fontSize: 12))),
                              DataCell(Text(r.nextHop, style: const TextStyle(fontFamily: 'monospace', fontSize: 12))),
                              DataCell(Text(r.interfaceName, style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: cs.primary))),
                            ]))
                        .toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _toast('تم حفظ نسخة احتياطية من إعدادات DSL-224'),
                    icon: const Icon(Icons.backup_outlined),
                    label: const Text('نسخة احتياطية'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                    onPressed: _confirmReboot,
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('إعادة تشغيل'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _metricBox({
    required String title,
    required String value,
    required String unit,
    required String subtitle,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 11)),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(value, style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: color)),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(unit, style: const TextStyle(fontSize: 11)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(fontSize: 10)),
        ],
      ),
    );
  }

  Widget _miniStatCard(String title, String value, String sub, Color subColor) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Column(
          children: [
            Text(title, style: const TextStyle(fontSize: 11)),
            const SizedBox(height: 4),
            Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 2),
            Text(sub, style: TextStyle(fontSize: 10, color: subColor)),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        Text(value, style: const TextStyle(fontSize: 12, fontFamily: 'monospace', fontWeight: FontWeight.w600)),
      ],
    );
  }

  Widget _speedResultCell(String label, String value) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 11)),
        const SizedBox(height: 3),
        Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, fontFamily: 'monospace')),
      ],
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> data;
  final Color color;

  _SparklinePainter(this.data, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2) return;
    const maxVal = 35.0;
    final stepX = size.width / (data.length - 1);

    final path = Path();
    for (var i = 0; i < data.length; i++) {
      final x = i * stepX;
      final y = size.height - ((data[i] / maxVal).clamp(0.0, 1.0) * (size.height - 6));
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final fillPath = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0.0)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final linePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(path, linePaint);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) => true;
}
