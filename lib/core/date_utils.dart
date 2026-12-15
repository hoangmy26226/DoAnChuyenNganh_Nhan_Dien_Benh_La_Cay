/// Tiện ích xử lý thời gian dùng chung cho các model và giao diện.
DateTime parseSqliteDateTime(String? raw) {
  if (raw == null || raw.isEmpty) return DateTime.now();
  final isoParsed = DateTime.tryParse(raw);
  if (isoParsed != null) return isoParsed.toLocal();

  // SQLite CURRENT_TIMESTAMP mặc định có dạng "YYYY-MM-DD HH:MM:SS" theo UTC.
  final normalized = '${raw.replaceFirst(' ', 'T')}Z';
  return DateTime.tryParse(normalized)?.toLocal() ?? DateTime.now();
}

/// Định dạng [DateTime] thành chuỗi `dd/MM/yyyy HH:mm` để hiển thị tiếng Việt.
String formatDateTimeVi(DateTime dt) {
  final day = dt.day.toString().padLeft(2, '0');
  final month = dt.month.toString().padLeft(2, '0');
  final hour = dt.hour.toString().padLeft(2, '0');
  final minute = dt.minute.toString().padLeft(2, '0');
  return '$day/$month/${dt.year} $hour:$minute';
}
