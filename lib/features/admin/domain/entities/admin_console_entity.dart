class AdminRecord {
  const AdminRecord({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.metrics,
    required this.raw,
    this.createdAt,
  });

  final String id;
  final String title;
  final String subtitle;
  final String status;
  final Map<String, String> metrics;
  final Map<String, dynamic> raw;

  /// When the row was made, parsed rather than printed.
  ///
  /// This used to travel inside [metrics] as whatever string the server sent,
  /// which put `2026-09-10T01:53:18.694Z` on the face of every row in the
  /// console. A timestamp is only useful to an operator once it is in her
  /// language and her calendar, and the data layer has neither, so the parsed
  /// moment comes through here and the widget formats it.
  final DateTime? createdAt;

  /// Reads a field off the untyped record.
  ///
  /// The console is deliberately generic — one screen renders twelve different
  /// tables — so an action that needs to seed a form with the row's current
  /// value has to reach into the raw JSON. Doing it through one accessor keeps
  /// the casts and the `null` handling in a single place.
  String? field(String key) {
    final value = raw[key];
    if (value == null) return null;
    return value.toString();
  }

  bool? flag(String key) {
    final value = raw[key];
    return value is bool ? value : null;
  }
}

class AdminConsoleSection {
  const AdminConsoleSection({
    required this.key,
    required this.title,
    required this.records,
    this.summary = const {},
    this.page = 1,
    this.total = 0,
    this.hasMore = false,
  });

  final String key;
  final String title;
  final List<AdminRecord> records;
  final Map<String, String> summary;

  /// Which page [records] came from, and whether the server is holding more.
  ///
  /// The console used to render whatever single page the API returned and say
  /// nothing about the rest, so "25 users" and "25 of 11,402 users" looked
  /// identical on screen. [total] is what makes the difference sayable.
  final int page;
  final int total;
  final bool hasMore;

  AdminConsoleSection appending(AdminConsoleSection next) {
    return AdminConsoleSection(
      key: key,
      title: title,
      records: [...records, ...next.records],
      summary: next.summary,
      page: next.page,
      total: next.total,
      hasMore: next.hasMore,
    );
  }
}

/// One answer from the console's search box.
class AdminSearchHit {
  const AdminSearchHit({
    required this.section,
    required this.id,
    required this.title,
    required this.subtitle,
    required this.query,
  });

  factory AdminSearchHit.fromJson(Map<String, dynamic> json) => AdminSearchHit(
    section: '${json['section'] ?? ''}',
    id: '${json['id'] ?? ''}',
    title: '${json['title'] ?? ''}',
    subtitle: json['subtitle'] as String?,
    query: '${json['query'] ?? ''}',
  );

  /// The section key that opens it — `users`, `orders`, `products`, `support`.
  final String section;
  final String id;
  final String title;
  final String? subtitle;

  /// What the section is searched for once it opens.
  final String query;
}

/// Whether the audit trail's hash chain still closes.
class AdminAuditVerdict {
  const AdminAuditVerdict({
    required this.intact,
    required this.lines,
    required this.pruned,
    required this.headHash,
    required this.headSeq,
    required this.alteredAt,
    required this.brokenAt,
    required this.unexplainedRemovalAt,
    required this.unchained,
  });

  factory AdminAuditVerdict.fromJson(Map<String, dynamic> json) =>
      AdminAuditVerdict(
        intact: json['intact'] == true,
        lines: (json['lines'] as num?)?.toInt() ?? 0,
        pruned: (json['pruned'] as num?)?.toInt() ?? 0,
        unchained: (json['unchained'] as num?)?.toInt() ?? 0,
        headHash: json['head_hash'] as String?,
        headSeq: json['head_seq'] as String?,
        alteredAt: json['altered_at'] as String?,
        brokenAt: json['broken_at'] as String?,
        unexplainedRemovalAt: json['unexplained_removal_at'] as String?,
      );

  final bool intact;
  final int lines;
  final int pruned;
  final int unchained;

  /// The newest line's hash: worth writing down outside the system.
  final String? headHash;
  final String? headSeq;

  /// The first line whose fields no longer match its hash.
  final String? alteredAt;

  /// The first line that does not point at the one before it.
  final String? brokenAt;

  /// The first line removed that retention would not have removed.
  final String? unexplainedRemovalAt;
}

/// A file the server handed over, to be saved or shared.
class AdminExportFile {
  const AdminExportFile({required this.bytes, required this.filename});

  final List<int> bytes;
  final String filename;
}

/// One value a setting has held.
class AdminSettingVersion {
  const AdminSettingVersion({
    required this.id,
    required this.value,
    required this.sensitive,
    required this.changedByName,
    required this.restoredFrom,
    required this.current,
    required this.createdAt,
  });

  factory AdminSettingVersion.fromJson(Map<String, dynamic> json) =>
      AdminSettingVersion(
        id: '${json['id'] ?? ''}',
        value: json['value'],
        sensitive: json['sensitive'] == true,
        changedByName: json['changed_by_name'] as String?,
        restoredFrom: json['restored_from'] as String?,
        current: json['current'] == true,
        createdAt: DateTime.tryParse('${json['created_at'] ?? ''}')?.toLocal(),
      );

  final String id;

  /// Null for a version written while the setting was sensitive.
  final Object? value;
  final bool sensitive;
  final String? changedByName;
  final String? restoredFrom;
  final bool current;
  final DateTime? createdAt;
}
