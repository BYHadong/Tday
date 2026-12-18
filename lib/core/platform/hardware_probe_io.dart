import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'llm_runtime_models.dart';

const Duration _probeTimeout = Duration(seconds: 8);
const int _bytesPerMb = 1024 * 1024;
const int _kbPerMb = 1024;

/// Reads GPU, VRAM and RAM with the tools each desktop OS ships with.
///
/// Every probe is best effort: a missing tool leaves that value `null`.
/// Returns `null` on phones, where the local LLM does not run.
Future<HardwareProfile?> probeHardware() async {
  if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    return null;
  }
  final nvidia = await _nvidiaGpu();
  return HardwareProfile(
    gpuName: nvidia?.name ?? await _fallbackGpuName(),
    vramMb: nvidia?.vramMb,
    ramMb: await _totalRamMb(),
  );
}

/// Parses `nvidia-smi --query-gpu=name,memory.total --format=csv,...` output
/// (`NVIDIA GeForce RTX 4060, 8188`). Public for tests.
({String name, int vramMb})? parseNvidiaSmi(String output) {
  final line = const LineSplitter()
      .convert(output)
      .firstWhere((l) => l.contains(','), orElse: () => '');
  final comma = line.lastIndexOf(',');
  if (comma < 0) return null;
  final vram = int.tryParse(line.substring(comma + 1).trim());
  final name = line.substring(0, comma).trim();
  if (vram == null || name.isEmpty) return null;
  return (name: name, vramMb: vram);
}

Future<({String name, int vramMb})?> _nvidiaGpu() async {
  final out = await _run('nvidia-smi', [
    '--query-gpu=name,memory.total',
    '--format=csv,noheader,nounits',
  ]);
  return out == null ? null : parseNvidiaSmi(out);
}

Future<String?> _fallbackGpuName() async {
  if (!Platform.isWindows) return null;
  final out = await _powershell(
    '(Get-CimInstance Win32_VideoController | Select-Object -First 1).Name',
  );
  final name = out?.trim();
  return name == null || name.isEmpty ? null : name;
}

Future<int?> _totalRamMb() async {
  if (Platform.isWindows) {
    final out = await _powershell(
      '(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory',
    );
    final bytes = int.tryParse(out?.trim() ?? '');
    return bytes == null ? null : bytes ~/ _bytesPerMb;
  }
  if (Platform.isMacOS) {
    final bytes = int.tryParse(
      (await _run('sysctl', ['-n', 'hw.memsize']))?.trim() ?? '',
    );
    return bytes == null ? null : bytes ~/ _bytesPerMb;
  }
  try {
    final meminfo = await File('/proc/meminfo').readAsString();
    final match = RegExp(r'MemTotal:\s+(\d+)\s+kB').firstMatch(meminfo);
    final kb = int.tryParse(match?.group(1) ?? '');
    return kb == null ? null : kb ~/ _kbPerMb;
  } on FileSystemException {
    return null;
  }
}

Future<String?> _powershell(String command) =>
    _run('powershell', ['-NoProfile', '-NonInteractive', '-Command', command]);

Future<String?> _run(String executable, List<String> args) async {
  try {
    final result = await Process.run(
      executable,
      args,
      stdoutEncoding: utf8,
    ).timeout(_probeTimeout);
    final out = result.stdout;
    return result.exitCode == 0 && out is String ? out : null;
  } on ProcessException {
    return null;
  } on TimeoutException {
    return null;
  }
}
