/// Tiện ích xử lý thời gian dùng chung cho các model và giao diện.
DateTime parseSqliteDateTime(String? raw) {
  if (raw == null || raw.isEmpty) return DateTime.now();
  final isoParsed = DateTime.tryParse(raw);
  if (isoParsed != null) return isoParsed.toLocal();

  // SQLite CURRENT_TIMESTAMP mặc định có dạng "YYYY-MM-DD HH:MM:SS" theo UTC.
  final normalized = '${raw.replaceFirst(' ', 'T')}Z';
  return DateTime.tryParse(normalized)?.toLocal() ?? DateTime.now();
}
