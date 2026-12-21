enum EventType { newDevice, joined, left, ipChanged, renamed, scan }

/// One line of history: a device came, left, changed IP, was renamed, or a scan finished.
class DeviceEvent {
  const DeviceEvent({
    required this.type,
    required this.at,
    this.deviceId,
    this.detail = '',
  });

  final EventType type;
  final DateTime at;
  final String? deviceId; // null for scan events
  final String detail;

  Map<String, Object?> toMap() => {
        'type': type.name,
        'at': at.millisecondsSinceEpoch,
        'device_id': deviceId,
        'detail': detail,
      };

  factory DeviceEvent.fromMap(Map<String, Object?> m) => DeviceEvent(
        type: EventType.values.byName(m['type'] as String),
        at: DateTime.fromMillisecondsSinceEpoch(m['at'] as int),
        deviceId: m['device_id'] as String?,
        detail: (m['detail'] as String?) ?? '',
      );
}
