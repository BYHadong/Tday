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
    final usable = <String>{
      for (final c in candidates)
        if (!_isVirtual(c.interfaceName) &&
            !c.address.startsWith('127.') &&
            LanHostGuard.isAllowedLanHost(c.address))
          c.address,
    }.toList();
    usable.sort((a, b) => _score(a).compareTo(_score(b)));
    return usable;
  }

  static int _score(String address) {
    if (address.startsWith('192.168.')) return 0;
    if (address.startsWith('10.')) return 1;
    return 2;
  }
}
