import 'package:sqflite/sqflite.dart';

import '../models/device.dart';
import '../models/device_event.dart';

/// Everything the app remembers, in one SQLite file on the phone. Nothing leaves it.
class DeviceRepository {
  DeviceRepository(this.db);

  final Database db;

  static Future<DeviceRepository> open({DatabaseFactory? factory, String? path}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? '${await f.getDatabasesPath()}/lan_scanner.db';
    final db = await f.openDatabase(dbPath,
        options: OpenDatabaseOptions(version: 1, onCreate: (db, _) => createTables(db)));
    return DeviceRepository(db);
  }

  static Future<void> createTables(Database db) async {
    await db.execute('''CREATE TABLE devices(
      id TEXT PRIMARY KEY, ip TEXT NOT NULL, mac TEXT, hostname TEXT, vendor TEXT, label TEXT,
      first_seen INTEGER NOT NULL, last_seen INTEGER NOT NULL,
      is_online INTEGER NOT NULL, is_new INTEGER NOT NULL, trusted INTEGER NOT NULL DEFAULT 0)''');
    await db.execute('''CREATE TABLE scans(
      id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER NOT NULL, cidr TEXT NOT NULL, found INTEGER NOT NULL)''');
    await db.execute('''CREATE TABLE sightings(
      scan_id INTEGER NOT NULL REFERENCES scans(id) ON DELETE CASCADE,
      device_id TEXT NOT NULL, ip TEXT NOT NULL)''');
    await db.execute('''CREATE TABLE events(
      id INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT NOT NULL, at INTEGER NOT NULL,
      device_id TEXT, detail TEXT)''');
    await db.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
  }

  Future<List<Device>> loadDevices() async =>
      (await db.query('devices')).map(Device.fromMap).toList();

  Future<List<DeviceEvent>> loadEvents({int limit = 300}) async =>
      (await db.query('events', orderBy: 'at DESC, id DESC', limit: limit))
          .map(DeviceEvent.fromMap)
          .toList();

  Future<void> saveDevice(Device device) =>
      db.insert('devices', device.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> setTrusted(Device device) => db.update('devices', {'trusted': device.trusted ? 1 : 0, 'is_new': device.isNew ? 1 : 0},
      where: 'id = ?', whereArgs: [device.id]);

  /// The new label and its "renamed" history line are saved together or not at all.
  Future<void> rename(Device device, DeviceEvent event) => db.transaction((txn) async {
        await txn.update('devices', {'label': device.label}, where: 'id = ?', whereArgs: [device.id]);
        await txn.insert('events', event.toMap());
      });

  Future<void> deleteDevice(String id) => db.transaction((txn) async {
        await txn.delete('devices', where: 'id = ?', whereArgs: [id]);
        await txn.delete('events', where: 'device_id = ?', whereArgs: [id]);
        await txn.delete('sightings', where: 'device_id = ?', whereArgs: [id]);
      });

  /// Saves one finished scan in a single transaction: devices, the scan, who was seen, events.
  Future<void> saveScan({
    required DateTime at,
    required String cidr,
    required Iterable<Device> devices,
    required Map<String, String> seen, // device id → IP in this scan
    required List<DeviceEvent> events,
  }) =>
      db.transaction((txn) async {
        for (final d in devices) {
          await txn.insert('devices', d.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
        }
        final scanId = await txn.insert(
            'scans', {'at': at.millisecondsSinceEpoch, 'cidr': cidr, 'found': seen.length});
        for (final entry in seen.entries) {
          await txn.insert('sightings', {'scan_id': scanId, 'device_id': entry.key, 'ip': entry.value});
        }
        for (final e in events) {
          await txn.insert('events', e.toMap());
        }
      });

  Future<void> clearHistory() => db.transaction((txn) async {
        await txn.delete('events');
        await txn.delete('sightings');
        await txn.delete('scans');
      });

  Future<String?> getSetting(String key) async {
    final rows = await db.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setSetting(String key, String value) => db.insert(
      'settings', {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace);
}
