import 'dart:convert';

enum CallDirection { incoming, outgoing, missed }

class CallRecord {
  final String id;
  final String number;
  final String displayName;
  final CallDirection direction;
  final DateTime timestamp;
  final int durationSeconds;

  const CallRecord({
    required this.id,
    required this.number,
    required this.displayName,
    required this.direction,
    required this.timestamp,
    required this.durationSeconds,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'number': number,
        'displayName': displayName,
        'direction': direction.name,
        'timestamp': timestamp.toIso8601String(),
        'durationSeconds': durationSeconds,
      };

  factory CallRecord.fromJson(Map<String, dynamic> json) {
    return CallRecord(
      id: json['id'] as String? ?? '',
      number: json['number'] as String? ?? '',
      displayName: json['displayName'] as String? ?? '',
      direction: CallDirection.values.firstWhere(
        (CallDirection e) => e.name == json['direction'],
        orElse: () => CallDirection.outgoing,
      ),
      timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ??
          DateTime.now(),
      durationSeconds: json['durationSeconds'] as int? ?? 0,
    );
  }

  static String encodeList(List<CallRecord> items) =>
      jsonEncode(items.map((CallRecord e) => e.toJson()).toList());

  static List<CallRecord> decodeList(String raw) {
    if (raw.isEmpty) return <CallRecord>[];
    final List<dynamic> list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((dynamic e) => CallRecord.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}

class QuickContact {
  final String id;
  final String name;
  final String number;

  const QuickContact({
    required this.id,
    required this.name,
    required this.number,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'number': number,
      };

  factory QuickContact.fromJson(Map<String, dynamic> json) {
    return QuickContact(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      number: json['number'] as String? ?? '',
    );
  }

  static String encodeList(List<QuickContact> items) =>
      jsonEncode(items.map((QuickContact e) => e.toJson()).toList());

  static List<QuickContact> decodeList(String raw) {
    if (raw.isEmpty) return <QuickContact>[];
    final List<dynamic> list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((dynamic e) => QuickContact.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
