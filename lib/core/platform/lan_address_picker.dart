import 'lan_sync_service.dart';

/// One IPv4 address of one network interface.
class LanAddressCandidate {
  const LanAddressCandidate(this.interfaceName, this.address);

  final String interfaceName;
  final String address;
}

/// Picks which of this machine's addresses the phone should connect to.
///
/// Virtual adapters (WSL/Hyper-V, VirtualBox, VMware, Docker, VPN tunnels)
/// also have private addresses that the phone cannot reach, so they are
/// dropped, and typical home-router ranges are ranked first.
abstract final class LanAddressPicker {
  static const List<String> _virtualMarkers = [
    'vethernet',
    'virtualbox',
    'vmware',
    'vmnet',
    'vbox',
    'docker',
    'hyper-v',
    'wsl',
    'loopback',
    'local area connection*',
    '로컬 영역 연결*',
    'radmin',
    'hamachi',
    'nordlynx',
    'bluetooth',
  ];

  static const List<String> _vpnMarkers = [
    'tun',
    'tap',
    'wg',
    'wireguard',
    'tailscale',
    'zerotier',
    'utun',
  ];

  /// Whether [name] is a VPN tunnel interface.
  static bool isVpnInterface(String name) {
    final lower = name.toLowerCase();
    return _vpnMarkers.any(lower.contains);
  }

  static bool _isVirtual(String name) {
    final lower = name.toLowerCase();
    return _virtualMarkers.any(lower.contains) || isVpnInterface(name);
  }

  /// Usable private LAN addresses, best candidate first, without duplicates.
  static List<String> rank(List<LanAddressCandidate> candidates) {
    final bestByAddress = <String, int>{};
    for (final c in candidates) {
      if (_isVirtual(c.interfaceName) ||
          c.address.startsWith('127.') ||
          !LanHostGuard.isAllowedLanHost(c.address)) {
        continue;
      }
      final score = _score(c.interfaceName, c.address);
      final prev = bestByAddress[c.address];
      if (prev == null || score < prev) {
        bestByAddress[c.address] = score;
      }
    }
    final usable = bestByAddress.keys.toList();
    usable.sort(
      (a, b) => (bestByAddress[a] ?? 99).compareTo(bestByAddress[b] ?? 99),
    );
    return usable;
  }

  static int _score(String interfaceName, String address) {
    final subnetScore = address.startsWith('192.168.137.')
        ? 30
        : address.startsWith('192.168.')
        ? 0
        : address.startsWith('10.')
        ? 10
        : 20;
    final lower = interfaceName.toLowerCase();
    final isPrimaryPhysical =
        lower.contains('ethernet') ||
        lower.contains('이더넷') ||
        lower.contains('wi-fi') ||
        lower.contains('wifi') ||
        lower.contains('wlan');
    return subnetScore + (isPrimaryPhysical ? 0 : 1);
  }
}
