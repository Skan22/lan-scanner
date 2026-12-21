/// An IPv4 network such as 192.168.1.0/24, and the host addresses inside it.
class SubnetCalculator {
  const SubnetCalculator._(this.cidr, this.network, this.prefixLength, this.hostCount);

  final String cidr;
  final int network; // network address as a 32-bit number
  final int prefixLength;
  final int hostCount;

  factory SubnetCalculator.fromCidr(String cidr) {
    final trimmed = cidr.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('CIDR cannot be empty');
    }

    final parts = trimmed.split('/');
    if (parts.length != 2) {
      throw ArgumentError.value(cidr, 'cidr', 'CIDR must be in the form 192.168.1.0/24');
    }

    final prefix = int.tryParse(parts[1]);
    if (prefix == null || prefix < 0 || prefix > 32) {
      throw ArgumentError.value(cidr, 'cidr', 'CIDR prefix must be between 0 and 32');
    }

    final ip = parseIPv4(parts[0]);
    if (ip == null) {
      throw ArgumentError.value(cidr, 'cidr', 'CIDR address must be a valid IPv4 address');
    }

    final network = ip & _maskFor(prefix);
    return SubnetCalculator._('${formatIPv4(network)}/$prefix', network, prefix, _hostCountForPrefix(prefix));
  }

  /// The subnet a device is on, from its IP and netmask (what Android gives us).
  factory SubnetCalculator.fromIpAndMask(String ip, String mask) {
    final m = parseIPv4(mask);
    if (m == null) {
      throw ArgumentError.value(mask, 'mask', 'Netmask must be a valid IPv4 address');
    }
    final prefix = m.toRadixString(2).replaceAll('0', '').length;
    if (_maskFor(prefix) != m) {
      throw ArgumentError.value(mask, 'mask', 'Netmask bits must be contiguous');
    }
    return SubnetCalculator.fromCidr('$ip/$prefix');
  }

  /// Every usable host address, e.g. .1 to .254 for a /24.
  List<String> hosts() {
    if (prefixLength >= 31) {
      return [for (var i = 0; i < hostCount; i++) formatIPv4(network + i)];
    }
    return [for (var i = 1; i <= hostCount; i++) formatIPv4(network + i)];
  }

  static int? parseIPv4(String value) {
    final segments = value.trim().split('.');
    if (segments.length != 4) {
      return null;
    }

    var total = 0;
    for (final segment in segments) {
      final octet = int.tryParse(segment);
      if (octet == null || octet < 0 || octet > 255) {
        return null;
      }
      total = (total << 8) | octet;
    }
    return total;
  }

  static String formatIPv4(int value) =>
      [24, 16, 8, 0].map((shift) => (value >> shift) & 0xFF).join('.');

  static int _maskFor(int prefix) =>
      prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;

  static int _hostCountForPrefix(int prefixLength) {
    if (prefixLength >= 31) {
      return prefixLength == 31 ? 2 : 1;
    }
    return (1 << (32 - prefixLength)) - 2;
  }
}
