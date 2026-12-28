class RouteEntry {
  final String destination;
  final String subnetMask;
  final String nextHop;
  final String interfaceName;

  const RouteEntry({
    required this.destination,
    required this.subnetMask,
    required this.nextHop,
    required this.interfaceName,
  });
}

class ConnectedDevice {
  final String id;
  final String name;
  final String ip;
  final String mac;
  final String connectionType; // Wi-Fi or LAN
  final String signal;
  final double speedMbps;
  bool blocked;
  double? speedLimitMbps; // null = غير محدود

  ConnectedDevice({
    required this.id,
    required this.name,
    required this.ip,
    required this.mac,
    required this.connectionType,
    required this.signal,
    required this.speedMbps,
    this.blocked = false,
    this.speedLimitMbps,
  });

  String get speedLimitLabel => speedLimitMbps == null
      ? 'بدون حد'
      : '${speedLimitMbps!.toStringAsFixed(speedLimitMbps! % 1 == 0 ? 0 : 1)} Mbps';
}

class QuotaInfo {
  double totalGb;
  double usedGb;
  int alertThresholdPercent;
  int cycleDaysLeft;
  double dailyAverageGb;

  QuotaInfo({
    required this.totalGb,
    required this.usedGb,
    this.alertThresholdPercent = 80,
    this.cycleDaysLeft = 11,
    this.dailyAverageGb = 6.2,
  });

  double get remainingGb => (totalGb - usedGb).clamp(0.0, totalGb);
  double get usageRatio => totalGb <= 0 ? 0.0 : (usedGb / totalGb).clamp(0.0, 1.0);
  int get usagePercent => (usageRatio * 100).round();
  bool get isAlertTriggered => usagePercent >= alertThresholdPercent;
}

class WifiSchedule {
  bool enabled;
  int offHour;
  int offMinute;
  int onHour;
  int onMinute;
  Set<int> activeDays; // 1 = Mon .. 7 = Sun

  WifiSchedule({
    this.enabled = false,
    this.offHour = 1,
    this.offMinute = 0,
    this.onHour = 7,
    this.onMinute = 0,
    Set<int>? activeDays,
  }) : activeDays = activeDays ?? {1, 2, 3, 4, 5, 6, 7};

  String formatTime(int h, int m) =>
      '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

  String get offTimeText => formatTime(offHour, offMinute);
  String get onTimeText => formatTime(onHour, onMinute);
}

enum AlertType { quota, disconnect, newDevice, info }

class AppAlert {
  final String id;
  final AlertType type;
  final String title;
  final String message;
  final DateTime timestamp;
  bool isRead;

  AppAlert({
    required this.id,
    required this.type,
    required this.title,
    required this.message,
    required this.timestamp,
    this.isRead = false,
  });
}

class SpeedTestResult {
  final DateTime timestamp;
  final double downloadMbps;
  final double uploadMbps;
  final int pingMs;
  final int jitterMs;
  final bool isLiveMeasurement;

  const SpeedTestResult({
    required this.timestamp,
    required this.downloadMbps,
    required this.uploadMbps,
    required this.pingMs,
    required this.jitterMs,
    this.isLiveMeasurement = false,
  });
}

class RouterStatus {
  final String model;
  final String firmware;
  final String gatewayIp;
  final String wanInterface;
  final String nextHopIp;
  final String uptime;
  final double downLineRateMbps;
  final double upLineRateMbps;
  final double snrDownDb;
  final double snrUpDb;
  final double attenuationDownDb;
  final double attenuationUpDb;
  final int crcErrors;
  final bool isConnected;
  bool wifiEnabled;
  String ssid;
  String wifiPassword;
  String channel;
  int maxClients;
  bool hideSsid;
  String activeDns;
  final List<RouteEntry> routes;

  RouterStatus({
    required this.model,
    required this.firmware,
    required this.gatewayIp,
    required this.wanInterface,
    required this.nextHopIp,
    required this.uptime,
    required this.downLineRateMbps,
    required this.upLineRateMbps,
    required this.snrDownDb,
    required this.snrUpDb,
    required this.attenuationDownDb,
    required this.attenuationUpDb,
    required this.crcErrors,
    required this.isConnected,
    required this.wifiEnabled,
    required this.ssid,
    required this.wifiPassword,
    required this.channel,
    required this.maxClients,
    required this.hideSsid,
    required this.activeDns,
    required this.routes,
  });
}
