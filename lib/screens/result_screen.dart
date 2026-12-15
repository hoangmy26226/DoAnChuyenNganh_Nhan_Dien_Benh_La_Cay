import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/constants.dart';
import '../core/date_utils.dart';
import '../data/disease_repository.dart';
import '../data/scan_repository.dart';
import '../models/detection.dart';
import '../models/scan_record.dart';
import '../services/image_storage_service.dart';
import '../widgets/bbox_painter.dart';
import '../widgets/disease_card.dart';
import '../widgets/empty_state.dart';
import 'feedback_screen.dart';

/// Màn hình hiển thị kết quả nhận diện: ảnh kèm bbox, danh sách phát hiện và khuyến nghị.
class ResultScreen extends StatefulWidget {
  /// Bản ghi lần quét (đã lưu trong SQLite).
  final ScanRecord scanRecord;

  /// Kích thước ảnh gốc nếu đã biết trước để tránh đọc lại từ đĩa.
  final Size? initialImageSize;

  final DiseaseRepository? diseaseRepository;
  final ScanRepository? scanRepository;

  /// Tùy chọn ghi đè điều hướng sang màn Báo sai (hữu ích khi test).
  final Future<void> Function(BuildContext context, ScanRecord scan)?
      onReportWrong;

  const ResultScreen({
    super.key,
    required this.scanRecord,
    this.initialImageSize,
    this.diseaseRepository,
    this.scanRepository,
    this.onReportWrong,
  });

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  final ImageStorageService _imageStorageService = ImageStorageService();

  Size? _imageSize;
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    _imageSize = widget.initialImageSize;
    if (_imageSize == null) {
      _loadImageSize();
    }
  }

  Future<void> _loadImageSize() async {
    try {
      final size = await _imageStorageService.readImageSize(
        widget.scanRecord.imagePath,
      );
      if (!mounted || size == null) return;
      setState(() {
        _imageSize = Size(size.width, size.height);
      });
    } catch (_) {
      // Nếu không đọc được kích thước thì UI bên dưới sẽ hiển thị thông báo phù hợp.
    }
  }

  String _sourceLabel(String source) {
    return switch (source) {
      ScanSource.camera => 'Chụp ảnh',
      ScanSource.gallery => 'Thư viện',
      ScanSource.realtime => 'Thời gian thực',
      _ => source,
    };
  }

  void _handleImageTap(TapDownDetails details, Size renderSize) {
    final detections = widget.scanRecord.detections;
    if (detections.isEmpty || renderSize.isEmpty) return;

    final nx = details.localPosition.dx / renderSize.width;
    final ny = details.localPosition.dy / renderSize.height;

    for (var i = 0; i < detections.length; i++) {
      final d = detections[i];
      if (nx >= d.x && nx <= d.x + d.w && ny >= d.y && ny <= d.y + d.h) {
        setState(() {
          _selectedIndex = i;
        });
        return;
      }
    }
  }

  Future<void> _handleReportWrong() async {
    if (widget.onReportWrong != null) {
      await widget.onReportWrong!(context, widget.scanRecord);
      return;
    }
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => FeedbackScreen(
          scanRecord: widget.scanRecord,
          diseaseRepository: widget.diseaseRepository ?? DiseaseRepository(),
          scanRepository: widget.scanRepository ?? ScanRepository(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final detections = widget.scanRecord.detections;
    final hasValidSelection =
        detections.isNotEmpty && _selectedIndex < detections.length;
    final selectedDetection =
        hasValidSelection ? detections[_selectedIndex] : null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kết quả nhận diện'),
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
        actions: [
          if (widget.scanRecord.inferenceMs != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Chip(
                  label: Text('${widget.scanRecord.inferenceMs} ms'),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildNoticeBanner(),
          const SizedBox(height: 12),
          _buildImageWithBoxes(),
          const SizedBox(height: 8),
          _buildMetaRow(),
          const SizedBox(height: 16),
          if (detections.isEmpty)
            const Card(
              child: EmptyState(
                icon: Icons.search_off,
                title: AppConstants.noDetectionMessage,
                subtitle:
                    'Đảm bảo lá cà chua nằm rõ trong khung hình và đủ ánh sáng.',
              ),
            )
          else ...[
            Text(
              'Phát hiện (${detections.length})',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < detections.length; i++) ...[
              DiseaseCard(
                detection: detections[i],
                isSelected: i == _selectedIndex,
                onTap: () {
                  setState(() {
                    _selectedIndex = i;
                  });
                },
              ),
              const SizedBox(height: 8),
            ],
            if (selectedDetection != null) ...[
              const SizedBox(height: 8),
              _buildDiseaseDetails(selectedDetection),
            ],
          ],
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: _handleReportWrong,
            icon: const Icon(Icons.flag_outlined),
            label: const Text('Dự đoán sai'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppConstants.errorColor,
              side: const BorderSide(color: AppConstants.errorColor),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _buildNoticeBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppConstants.lightGreenSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: AppConstants.primaryGreen.withValues(alpha: 0.3),
        ),
      ),
      child: const Row(
        children: [
          Icon(
            Icons.info_outline,
            size: 18,
            color: AppConstants.primaryGreen,
          ),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              AppConstants.tomatoOnlyNotice,
              style: TextStyle(
                color: AppConstants.primaryGreen,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImageWithBoxes() {
    final imageFile = File(widget.scanRecord.imagePath);
    if (!imageFile.existsSync()) {
      return Container(
        height: 220,
        decoration: BoxDecoration(
          color: Colors.grey.shade200,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const EmptyState(
          icon: Icons.broken_image_outlined,
          title: 'Không tìm thấy ảnh đã lưu',
          subtitle: 'File ảnh có thể đã bị xóa khỏi bộ nhớ.',
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth;
          const maxH = 320.0;
          final sourceSize = _imageSize ?? const Size(4, 3);
          final fitted = applyBoxFit(
            BoxFit.contain,
            sourceSize,
            Size(maxW, maxH),
          );
          final renderSize = fitted.destination;

          return Center(
            child: GestureDetector(
              onTapDown: (details) => _handleImageTap(details, renderSize),
              child: SizedBox(
                width: renderSize.width,
                height: renderSize.height,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.file(
                      imageFile,
                      fit: BoxFit.fill,
                      errorBuilder: (_, _, _) => const Center(
                        child: Text(
                          'Ảnh lỗi, không thể hiển thị',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                    CustomPaint(
                      painter: BboxPainter(
                        detections: widget.scanRecord.detections,
                        selectedIndex: _selectedIndex,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMetaRow() {
    final formattedTime = formatDateTimeVi(widget.scanRecord.createdAt);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          'Nguồn: ${_sourceLabel(widget.scanRecord.source)}',
          style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
        ),
        Text(
          formattedTime,
          style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
        ),
      ],
    );
  }

  Widget _buildDiseaseDetails(Detection detection) {
    final disease = detection.disease;
    if (disease == null) {
      return const SizedBox.shrink();
    }

    final accentColor = disease.isHealthy
        ? AppConstants.healthyBoxColor
        : AppConstants.diseaseBoxColor;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  disease.isHealthy
                      ? Icons.check_circle_outline
                      : Icons.medical_information_outlined,
                  color: accentColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${disease.nameVi} (${detection.confidencePercent}%)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: accentColor,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            _buildDetailSection(
              icon: Icons.visibility_outlined,
              title: 'Triệu chứng',
              content: disease.symptoms,
            ),
            const SizedBox(height: 12),
            _buildDetailSection(
              icon: Icons.healing_outlined,
              title: 'Cách xử lý',
              content: disease.treatment,
            ),
            const SizedBox(height: 12),
            _buildDetailSection(
              icon: Icons.shield_outlined,
              title: 'Phòng ngừa',
              content: disease.prevention,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailSection({
    required IconData icon,
    required String title,
    required String content,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 17, color: AppConstants.primaryGreen),
            const SizedBox(width: 6),
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          content.isEmpty ? 'Chưa có thông tin.' : content,
          style: const TextStyle(fontSize: 14, height: 1.4),
        ),
      ],
    );
  }
}
