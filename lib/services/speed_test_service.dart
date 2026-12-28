import 'dart:async';
import 'dart:io';
import 'dart:math';

import '../models/router_models.dart';

enum SpeedPhase { idle, ping, download, upload, done }

class SpeedProgress {
  final SpeedPhase phase;
  final double currentMbps;
  final int pingMs;
  final double progress; // 0..1

  const SpeedProgress({
    required this.phase,
    required this.currentMbps,
    required this.pingMs,
    required this.progress,
  });
}

class SpeedTestService {
  /// Runs a real HTTP speed test against Cloudflare's public speed endpoint.
  /// If offline or blocked, gracefully falls back to a realistic DSL simulation.
  Future<SpeedTestResult> runTest({
    required void Function(SpeedProgress) onProgress,
    bool forceSimulation = false,
  }) async {
    if (!forceSimulation) {
      try {
        return await _runLiveTest(onProgress: onProgress);
      } catch (_) {
        // Fallback smoothly when sandbox/device has no external internet
      }
    }
    return _runSimulatedTest(onProgress: onProgress);
  }

  Future<SpeedTestResult> _runLiveTest({
    required void Function(SpeedProgress) onProgress,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      // 1. Ping measurement
      onProgress(const SpeedProgress(
        phase: SpeedPhase.ping,
        currentMbps: 0,
        pingMs: 0,
        progress: 0.1,
      ));
      final samples = <int>[];
      for (var i = 0; i < 3; i++) {
        final sw = Stopwatch()..start();
        final req = await client.getUrl(
          Uri.parse('https://speed.cloudflare.com/__down?bytes=0'),
        );
        final res = await req.close().timeout(const Duration(seconds: 4));
        await res.drain<void>();
        sw.stop();
        samples.add(sw.elapsedMilliseconds);
      }
      final ping = (samples.reduce((a, b) => a + b) / samples.length).round();
      final maxS = samples.reduce(max);
      final minS = samples.reduce(min);
      final jitter = (maxS - minS).clamp(1, 999);

      // 2. Download measurement (5 MB stream)
      const downloadBytes = 5 * 1024 * 1024;
      final dlReq = await client.getUrl(
        Uri.parse('https://speed.cloudflare.com/__down?bytes=$downloadBytes'),
      );
      final dlRes = await dlReq.close().timeout(const Duration(seconds: 12));
      final dlSw = Stopwatch()..start();
      var received = 0;
      double latestDlMbps = 0;
      await for (final chunk in dlRes) {
        received += chunk.length;
        final elapsedSec = dlSw.elapsedMilliseconds / 1000.0;
        if (elapsedSec > 0.1) {
          latestDlMbps = (received * 8) / (elapsedSec * 1000000);
          onProgress(SpeedProgress(
            phase: SpeedPhase.download,
            currentMbps: latestDlMbps,
            pingMs: ping,
            progress: 0.15 + (received / downloadBytes) * 0.55,
          ));
        }
      }
      dlSw.stop();
      final finalDown = double.parse(latestDlMbps.toStringAsFixed(1));

      // 3. Upload measurement (1 MB payload)
      const uploadBytes = 1024 * 1024;
      final payload = List<int>.filled(uploadBytes, 42);
      final ulReq = await client.postUrl(
        Uri.parse('https://speed.cloudflare.com/__up'),
      );
      final ulSw = Stopwatch()..start();
      ulReq.contentLength = uploadBytes;
      ulReq.add(payload);
      final ulRes = await ulReq.close().timeout(const Duration(seconds: 12));
      await ulRes.drain<void>();
      ulSw.stop();
      final ulSec = max(0.1, ulSw.elapsedMilliseconds / 1000.0);
      final finalUp = double.parse(
        ((uploadBytes * 8) / (ulSec * 1000000)).toStringAsFixed(1),
      );

      onProgress(SpeedProgress(
        phase: SpeedPhase.done,
        currentMbps: finalDown,
        pingMs: ping,
        progress: 1.0,
      ));

      return SpeedTestResult(
        timestamp: DateTime.now(),
        downloadMbps: finalDown,
        uploadMbps: finalUp,
        pingMs: ping,
        jitterMs: jitter,
        isLiveMeasurement: true,
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<SpeedTestResult> _runSimulatedTest({
    required void Function(SpeedProgress) onProgress,
  }) async {
    final rnd = Random();
    final ping = 20 + rnd.nextInt(9);
    final jitter = 2 + rnd.nextInt(4);
    final targetDown = 25.4 + rnd.nextDouble() * 4.0;
    final targetUp = 2.5 + rnd.nextDouble() * 0.5;

    onProgress(SpeedProgress(
      phase: SpeedPhase.ping,
      currentMbps: 0,
      pingMs: ping,
      progress: 0.1,
    ));
    await Future.delayed(const Duration(milliseconds: 350));

    for (var i = 1; i <= 18; i++) {
      final val = max(0.8, (targetDown * (i / 18)) + (rnd.nextDouble() - 0.5) * 1.4);
      onProgress(SpeedProgress(
        phase: SpeedPhase.download,
        currentMbps: double.parse(val.toStringAsFixed(1)),
        pingMs: ping,
        progress: 0.1 + (i / 18) * 0.55,
      ));
      await Future.delayed(const Duration(milliseconds: 90));
    }

    for (var i = 1; i <= 10; i++) {
      final val = max(0.3, (targetUp * (i / 10)) + (rnd.nextDouble() - 0.5) * 0.25);
      onProgress(SpeedProgress(
        phase: SpeedPhase.upload,
        currentMbps: double.parse(val.toStringAsFixed(1)),
        pingMs: ping,
        progress: 0.65 + (i / 10) * 0.35,
      ));
      await Future.delayed(const Duration(milliseconds: 90));
    }

    final finalDown = double.parse(targetDown.toStringAsFixed(1));
    final finalUp = double.parse(targetUp.toStringAsFixed(1));
    onProgress(SpeedProgress(
      phase: SpeedPhase.done,
      currentMbps: finalDown,
      pingMs: ping,
      progress: 1.0,
    ));

    return SpeedTestResult(
      timestamp: DateTime.now(),
      downloadMbps: finalDown,
      uploadMbps: finalUp,
      pingMs: ping,
      jitterMs: jitter,
      isLiveMeasurement: false,
    );
  }
}
