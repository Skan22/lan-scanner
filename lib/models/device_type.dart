import 'package:material_ui/material_ui.dart';

/// What kind of machine a device is. The hub uses the same seven names in its JSON.
enum DeviceType {
  router('Router', Icons.router),
  phone('Phone', Icons.smartphone),
  computer('Computer', Icons.computer),
  tv('TV', Icons.tv),
  printer('Printer', Icons.print),
  iot('Smart device', Icons.sensors),
  unknown('Unknown type', Icons.devices_other);

  const DeviceType(this.label, this.icon);

  final String label;
  final IconData icon;

  static DeviceType fromName(String? name) =>
      values.firstWhere((t) => t.name == name, orElse: () => unknown);

  static final _rules = <(DeviceType, RegExp)>[
    (printer, _words(r'printer|laserjet|officejet|deskjet|epson|canon|brother|lexmark|xerox')),
    (tv, _words(r'\btv\b|smart-?tv|bravia|chromecast|roku|fire ?tv|webos|androidtv|shield')),
    (phone, _words(r'iphone|ipad|android|galaxy|pixel|redmi|phone|oppo|vivo|oneplus|huawei-?p\d')),
    (computer, _words(r'desktop|laptop|macbook|imac|\bpc\b|-pc|thinkpad|workstation|server|raspberry|ubuntu')),
    (iot, _words(r'\besp|espressif|tuya|sonoff|shelly|philips hue|\bhue\b|camera|\bcam\b|nest|alexa|echo|'
        r'thermostat|\bplug\b|bulb|hikvision|dahua|xiaomi-?vacuum')),
    (router, _words(r'router|gateway|openwrt|livebox|freebox')),
  ];

  static RegExp _words(String pattern) => RegExp(pattern, caseSensitive: false);

  /// Best guess, strongest clue first: gateway address, then names, then open ports.
  static DeviceType classify({
    bool isGateway = false,
    String? hostname,
    String? vendor,
    List<int> openPorts = const [],
  }) {
    if (isGateway) return router;
    if (hostname == 'This phone') return phone;
    // The name a device gives itself says more than its maker: a "Samsung" can be a TV or a phone.
    for (final clue in [hostname, vendor]) {
      if (clue == null) continue;
      for (final (type, words) in _rules) {
        if (words.hasMatch(clue)) return type;
      }
    }
    if (openPorts.contains(9100) || openPorts.contains(631)) return printer;
    if (openPorts.contains(62078)) return phone;
    if (openPorts.contains(8009)) return tv;
    if (openPorts.contains(554)) return iot;
    if (openPorts.any(const {22, 139, 445, 3389}.contains)) return computer;
    return unknown;
  }
}
