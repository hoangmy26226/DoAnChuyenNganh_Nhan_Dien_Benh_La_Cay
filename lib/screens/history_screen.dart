import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/constants.dart';
import '../core/date_utils.dart';
import '../data/disease_repository.dart';
import '../data/scan_repository.dart';
import '../models/scan_record.dart';
import '../services/export_service.dart';
import '../services/image_storage_service.dart';
import '../widgets/empty_state.dart';
import 'result_screen.dart';

/// Màn hình Lịch sử: xem lại các lần quét, vuốt xóa và xuất gói dữ liệu phản hồi.
class HistoryScreen extends StatefulWidget {
  final ScanRepository scanRepository;
  final DiseaseRepository diseaseRepository;
  final ImageStorageService imageStorageService;
  final ExportService exportService;

  /// Token tăng mỗi khi có lần quét mới để tự động tải lại danh sách.
  final int refreshToken;

  const HistoryScreen({
    super.key,
    required this.scanRepository,
    required this.diseaseRepository,
    required this.imageStorageService,
    required this.exportService,
    this.refreshToken = 0,
  });

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<ScanRecord> _scans = const [];
  int _pendingFeedbackCount = 0;
  bool _isLoading = true;
  bool _isExporting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didUpdateWidget(covariant HistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) {
      _loadData();
    }
  }

  Future<void> _loadData() async {
    try {
      final results = await Future.wait([
        widget.scanRepository.getAllScans(),
        widget.scanRepository.countPendingFeedbacks(),
      ]);
      if (!mounted) return;
      setState(() {
        _scans = results[0] as List<ScanRecord>;
        _pendingFeedbackCount = results[1] as int;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Không tải được lịch sử: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _exportPendingFeedbacks() async {
    if (_isExporting) return;
    setState(() {
      _isExporting = true;
    });

    try {
      final exportResult =
          await widget.exportService.exportAndSharePendingFeedbacks();
      if (!mounted) return;

      if (exportResult == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Chưa có dữ liệu phản hồi mới cần xuất.'),
          ),
        );
      } else if (exportResult.markedAsExported) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Đã xuất ${exportResult.exportedCount} phản hồi (${exportResult.imageCount} ảnh).',
            ),
            backgroundColor: AppConstants.primaryGreen,
          ),
        );
        await _loadData();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã hủy chia sẻ, phản hồi vẫn ở trạng thái chờ xuất.'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lỗi khi xuất dữ liệu phản hồi: $e'),
          backgroundColor: AppConstants.errorColor,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isExporting = false;
        });
      }
    }
  }

  Future<bool> _confirmDeleteScan(ScanRecord scan) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa lần quét này?'),
        content: const Text(
          'Bản ghi lịch sử và ảnh lưu trữ của lần quét sẽ bị xóa khỏi thiết bị.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppConstants.errorColor,
            ),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _deleteScan(ScanRecord scan) async {
    final scanId = scan.id;
    setState(() {
      _scans = _scans.where((item) => item.id != scanId).toList();
    });

    try {
      if (scanId != null) {
        await widget.scanRepository.deleteScan(scanId);
      }
      await widget.imageStorageService.deleteImage(scan.imagePath);
      final pending = await widget.scanRepository.countPendingFeedbacks();
      if (!mounted) return;
      setState(() {
        _pendingFeedbackCount = pending;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã xóa lần quét và file ảnh.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Không thể xóa hoàn toàn: $e'),
          backgroundColor: AppConstants.errorColor,
        ),
      );
      await _loadData();
    }
  }

  Future<void> _openScanResult(ScanRecord scan) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ResultScreen(
          scanRecord: scan,
          diseaseRepository: widget.diseaseRepository,
          scanRepository: widget.scanRepository,
        ),
      ),
    );
    await _loadData();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _isExporting ? null : _exportPendingFeedbacks,
              icon: _isExporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.archive_outlined),
              label: Text(
                _isExporting
                    ? 'Đang đóng gói zip...'
                    : 'Xuất dữ liệu phản hồi ($_pendingFeedbackCount)',
              ),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
            ),
          ),
        ),
        Expanded(
          child: _buildBody(),
        ),
      ],
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorMessage != null) {
      return EmptyState(
        icon: Icons.error_outline,
        title: _errorMessage!,
        action: FilledButton(
          onPressed: _loadData,
          child: const Text('Thử lại'),
        ),
      );
    }
    if (_scans.isEmpty) {
      return const EmptyState(
        icon: Icons.history,
        title: 'Chưa có lịch sử quét',
        subtitle:
            'Chụp ảnh hoặc chọn ảnh lá cà chua ở mục Quét để lưu kết quả tại đây.',
      );
    }

    return RefreshIndicator(
      onRefresh: _loadData,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        itemCount: _scans.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final scan = _scans[index];
          final primary = scan.primaryDetection;
          final isHealthy = primary?.disease?.isHealthy ?? false;
          final title = primary != null
              ? primary.displayName
              : 'Không nhận diện được';
          final badgeColor = primary == null
              ? Colors.grey
              : (isHealthy
                  ? AppConstants.healthyBoxColor
                  : AppConstants.diseaseBoxColor);

          return Dismissible(
            key: ValueKey('scan_${scan.id ?? index}_${scan.imagePath}'),
            direction: DismissDirection.endToStart,
            confirmDismiss: (_) => _confirmDeleteScan(scan),
            onDismissed: (_) => _deleteScan(scan),
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                color: AppConstants.errorColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Icon(Icons.delete_outline, color: Colors.white),
                  SizedBox(width: 6),
                  Text(
                    'Xóa',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            child: Card(
              elevation: 0,
              margin: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: Colors.grey.shade300),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.all(10),
                onTap: () => _openScanResult(scan),
                leading: _buildThumbnail(scan.imagePath),
                title: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    formatDateTimeVi(scan.createdAt),
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade700,
                    ),
                  ),
                ),
                trailing: primary != null
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          '${primary.confidencePercent}%',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      )
                    : const Icon(Icons.chevron_right),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildThumbnail(String imagePath) {
    final file = File(imagePath);
    if (!file.existsSync()) {
      return Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: Colors.grey.shade200,
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(Icons.broken_image_outlined, color: Colors.grey),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.file(
        file,
        width: 56,
        height: 56,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          width: 56,
          height: 56,
          color: Colors.grey.shade200,
          child: const Icon(Icons.broken_image_outlined, color: Colors.grey),
        ),
      ),
    );
  }
}
