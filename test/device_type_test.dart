import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/models/device_type.dart';

void main() {
  test('guesses the type from the gateway, names, maker and ports', () {
    DeviceType of({bool gw = false, String? host, String? vendor, List<int> ports = const []}) =>
        DeviceType.classify(isGateway: gw, hostname: host, vendor: vendor, openPorts: ports);
    expect(of(gw: true, host: 'DESKTOP-1'), DeviceType.router); // the gateway address is certain
    expect(of(host: 'Samsung-TV', vendor: 'Samsung'), DeviceType.tv);
    expect(of(host: 'Sarras-iPhone'), DeviceType.phone);
    expect(of(host: 'DESKTOP-N9RF9JC'), DeviceType.computer);
    expect(of(vendor: 'Espressif'), DeviceType.iot);
    expect(of(ports: [80, 9100]), DeviceType.printer);
    expect(of(ports: [62078]), DeviceType.phone);
    expect(of(ports: [445]), DeviceType.computer);
    expect(of(ports: [80]), DeviceType.unknown);
    expect(DeviceType.fromName('something-new'), DeviceType.unknown);
  });
}
