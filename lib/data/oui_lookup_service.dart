/// MAC prefix → maker, from `assets/oui.csv` (built from Wireshark's `manuf` list).
class OuiLookupService {
  OuiLookupService(this._table);

  /// Parses lines like `F0D1A9,Apple`.
  factory OuiLookupService.fromCsv(String csv) {
    final table = <String, String>{};
    for (final line in csv.split('\n')) {
      final comma = line.indexOf(',');
      if (comma == 6) table[line.substring(0, 6)] = line.substring(7).trim();
    }
    return OuiLookupService(table);
  }

  final Map<String, String> _table;

  String? vendorFor(String? mac) {
    if (mac == null) return null;
    final prefix = mac.replaceAll(RegExp('[:-]'), '').toUpperCase();
    final firstByte = prefix.length < 6 ? null : int.tryParse(prefix.substring(0, 2), radix: 16);
    if (firstByte == null) return null;
    // Bit 2 of the first byte = locally administered = a random "private" MAC, no vendor.
    if (firstByte & 0x02 != 0) return null;
    return _table[prefix.substring(0, 6)];
  }
}
