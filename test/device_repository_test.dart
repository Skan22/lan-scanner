import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lan_scanner/data/device_repository.dart';
import 'package:lan_scanner/models/device.dart';
import 'package:lan_scanner/models/device_event.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<DeviceRepository> openRepo() async {
  sqfliteFfiInit();
  await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath); // the in-memory DB is shared: start empty
  return DeviceRepository.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
}

void main() {
  test('saves a scan and reads it back', () async {
    final repo = await openRepo();
    final now = DateTime(2026, 11, 16, 10, 30);
    final tv = Device(id: 'host:tv', ip: '192.168.1.10', hostname: 'tv', firstSeen: now, lastSeen: now, isNew: true);

    await repo.saveScan(
      at: now,
      cidr: '192.168.1.0/24',
      devices: [tv],
      seen: {tv.id: tv.ip},
      events: [DeviceEvent(type: EventType.newDevice, at: now, deviceId: tv.id, detail: tv.ip)],
    );
    tv.label = 'Living room TV';
    await repo.saveDevice(tv);
    await repo.setSetting('onboarded', 'true');

    final devices = await repo.loadDevices();
    expect(devices.single.name, 'Living room TV');
    expect(devices.single.isNew, isTrue);
    expect(devices.single.firstSeen, now);
    expect((await repo.loadEvents()).single.type, EventType.newDevice);
    expect(await repo.getSetting('onboarded'), 'true');

    await repo.deleteDevice(tv.id);
    expect(await repo.loadDevices(), isEmpty);
    expect(await repo.loadEvents(), isEmpty);
  });

  test('rename saves the label and its history line together', () async {
    final repo = await openRepo();
    final now = DateTime(2026, 11, 19);
    final tv = Device(id: 'host:tv', ip: '192.168.1.10', hostname: 'tv', firstSeen: now, lastSeen: now);
    await repo.saveScan(at: now, cidr: '192.168.1.0/24', devices: [tv], seen: {tv.id: tv.ip}, events: []);

    tv.label = 'TV';
    await repo.rename(tv, DeviceEvent(type: EventType.renamed, at: now, deviceId: tv.id, detail: 'tv → TV'));
    expect((await repo.loadDevices()).single.label, 'TV');
    expect((await repo.loadEvents()).single.type, EventType.renamed);
  });

  test('a failed scan save leaves nothing half written', () async {
    final repo = await openRepo();
    final now = DateTime(2026, 11, 19);
    final tv = Device(id: 'host:tv', ip: '192.168.1.10', firstSeen: now, lastSeen: now);
    await repo.db.execute('DROP TABLE events'); // makes the last step of the transaction fail
    await expectLater(
        repo.saveScan(at: now, cidr: '192.168.1.0/24', devices: [tv], seen: {tv.id: tv.ip},
            events: [DeviceEvent(type: EventType.newDevice, at: now, deviceId: tv.id)]),
        throwsA(anything));
    expect(await repo.loadDevices(), isEmpty);
    expect(await repo.db.query('scans'), isEmpty);
    expect(await repo.db.query('sightings'), isEmpty);
  });

  test('clearing history keeps the devices and their names', () async {
    final repo = await openRepo();
    final now = DateTime(2026, 11, 19);
    final tv = Device(id: 'host:tv', ip: '192.168.1.10', label: 'TV', firstSeen: now, lastSeen: now);
    await repo.saveScan(at: now, cidr: '192.168.1.0/24', devices: [tv], seen: {tv.id: tv.ip},
        events: [DeviceEvent(type: EventType.scan, at: now)]);
    await repo.clearHistory();
    expect((await repo.loadDevices()).single.name, 'TV');
    expect(await repo.loadEvents(), isEmpty);
    expect(await repo.db.query('scans'), isEmpty);
  });

  test('trust is saved and survives a reload', () async {
    final repo = await openRepo();
    final now = DateTime(2026, 11, 19);
    final tv = Device(id: 'host:tv', ip: '192.168.1.10', firstSeen: now, lastSeen: now, isNew: true);
    await repo.saveScan(at: now, cidr: '192.168.1.0/24', devices: [tv], seen: {tv.id: tv.ip}, events: []);
    tv
      ..trusted = true
      ..isNew = false;
    await repo.setTrusted(tv);
    final back = (await repo.loadDevices()).single;
    expect([back.trusted, back.isNew], [true, false]);
  });

  test('settings: missing key is null, a new value replaces the old one', () async {
    final repo = await openRepo();
    expect(await repo.getSetting('notifications'), isNull);
    await repo.setSetting('notifications', 'true');
    await repo.setSetting('notifications', 'false');
    expect(await repo.getSetting('notifications'), 'false');
  });

  test('update from app 1.0.0: devices, names and events are kept', () async {
    sqfliteFfiInit();
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final dir = await Directory.systemTemp.createTemp('lan_scanner_v1');
    final path = '${dir.path}/v1.db';
    final old = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(version: 1, onCreate: (db, _) async {
      // The tables exactly as version 1.0.0 created them.
      await db.execute('CREATE TABLE devices(id TEXT PRIMARY KEY, ip TEXT NOT NULL, mac TEXT, hostname TEXT, vendor TEXT, '
          'label TEXT, first_seen INTEGER NOT NULL, last_seen INTEGER NOT NULL, is_online INTEGER NOT NULL, '
          'is_new INTEGER NOT NULL, trusted INTEGER NOT NULL DEFAULT 0)');
      await db.execute('CREATE TABLE events(id INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT NOT NULL, at INTEGER NOT NULL, '
          'device_id TEXT, detail TEXT)');
      await db.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    }));
    await old.insert('devices', {'id': 'ip:192.168.1.10', 'ip': '192.168.1.10', 'label': "Dad's phone",
        'first_seen': 1, 'last_seen': 2, 'is_online': 1, 'is_new': 0, 'trusted': 1});
    await old.insert('events', {'type': 'joined', 'at': 2, 'device_id': 'ip:192.168.1.10', 'detail': ''});
    await old.close();

    final repo = await DeviceRepository.open(factory: databaseFactoryFfi, path: path);
    final device = (await repo.loadDevices()).single;
    expect([device.name, device.trusted, device.openPorts, device.latencyMs], ["Dad's phone", true, isEmpty, isNull]);
    expect((await repo.loadEvents()).single.type, EventType.joined);
    device
      ..openPorts = [80, 443]
      ..latencyMs = 5;
    await repo.saveDevice(device);
    expect((await repo.loadDevices()).single.openPorts, [80, 443]);
    await repo.addToOutbox('{}');
    expect((await repo.loadOutbox()).single.payload, '{}');
    await repo.db.close();
    await dir.delete(recursive: true);
  });
}
