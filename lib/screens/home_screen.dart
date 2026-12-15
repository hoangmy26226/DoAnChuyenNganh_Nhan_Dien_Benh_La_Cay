import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/constants.dart';
import '../data/disease_repository.dart';
import '../data/scan_repository.dart';
import '../models/scan_record.dart';
import '../services/detector_service.dart';
import '../services/image_storage_service.dart';
import 'realtime_screen.dart';
import 'result_screen.dart';

/// Màn hình Trang chủ: chọn chụp ảnh, chọn từ thư viện hoặc quét thời gian thực.
class HomeScreen extends StatefulWidget {
  final DetectorService detector;
  final DiseaseRepository? diseaseRepository;
  final ScanRepository scanRepository;
  final ImageStorageService imageStorageService;

  /// Callback thông báo sau khi đã lưu một lần quét mới vào SQLite.
  final VoidCallback? onScanSaved;

  /// Callback mở màn hình Báo sai từ Kết quả (hữu ích khi test).
  final Future<void> Function(BuildContext context, ScanRecord scan)?
      onReportWrong;

  /// Callback mở màn hình Quét thời gian thực (tùy chọn ghi đè khi test).
  final VoidCallback? onOpenRealtime;

  final ImagePicker? imagePicker;

  /// Thông báo lỗi/cảnh báo nạp model nếu có khi khởi động.
  final String? startupWarning;

  const HomeScreen({
    super.key,
    required this.detector,
    this.diseaseRepository,
    required this.scanRepository,
    required this.imageStorageService,
    this.onScanSaved,
    this.onReportWrong,
    this.onOpenRealtime,
    this.imagePicker,
    this.startupWarning,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final ImagePicker _picker;
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    _picker = widget.imagePicker ?? ImagePicker();
  }

  Future<void> _pickAndDetect(ImageSource imageSource) async {
    if (_isProcessing) return;

    if (imageSource == ImageSource.camera) {
      final allowed = await _ensureCameraPermission();
      if (!allowed) return;
    }

    XFile? picked;
    try {
      picked = await _picker.pickImage(
        source: imageSource,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 92,
      );
    } on PlatformException catch (e) {
      if (!mounted) return;
      final code = e.code.toLowerCase();
      if (code.contains('denied') || code.contains('access')) {
        await _showPermissionDeniedDialog(
          title: imageSource == ImageSource.camera
              ? 'Chưa có quyền Camera'
              : 'Chưa có quyền truy cập Ảnh',
          message:
              'Vui lòng cấp quyền trong Cài đặt thiết bị để sử dụng chức năng này.',
        );
      } else {
        _showErrorMessage('Không thể mở nguồn ảnh: ${e.message ?? e.code}');
      }
      return;
    } catch (e) {
      if (!mounted) return;
      _showErrorMessage('Không thể chọn ảnh: $e');
      return;
    }

    if (picked == null || !mounted) return;

    await _processImageFile(
      File(picked.path),
      source: imageSource == ImageSource.camera
          ? ScanSource.camera
          : ScanSource.gallery,
    );
  }

  /// Kiểm tra và xin quyền Camera; nếu bị từ chối thì hướng dẫn mở Cài đặt.
  Future<bool> _ensureCameraPermission() async {
    var status = await Permission.camera.status;
    if (status.isGranted) return true;

    status = await Permission.camera.request();
    if (status.isGranted) return true;

    if (!mounted) return false;
    await _showPermissionDeniedDialog(
      title: 'Cần quyền Camera',
      message:
          'Ứng dụng cần quyền Camera để chụp ảnh lá cà chua. Hãy mở Cài đặt để bật quyền.',
    );
    return false;
  }

  Future<void> _processImageFile(
    File sourceFile, {
    required String source,
  }) async {
    setState(() {
      _isProcessing = true;
    });

    StoredImageInfo? stored;
    try {
      stored = await widget.imageStorageService.saveScanImage(sourceFile);
      final detectionResult = await widget.detector.detect(stored.file);

      final savedScan = await widget.scanRepository.saveScan(
        imagePath: stored.file.path,
        source: source,
        inferenceMs: detectionResult.inferenceMs,
        detections: detectionResult.detections,
      );

      widget.onScanSaved?.call();
      if (!mounted) return;

      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ResultScreen(
            scanRecord: savedScan,
            initialImageSize: stored!.size,
            diseaseRepository: widget.diseaseRepository,
            scanRepository: widget.scanRepository,
            onReportWrong: widget.onReportWrong,
          ),
        ),
      );
    } on FormatException {
      if (stored != null) {
        await widget.imageStorageService.deleteImage(stored.file.path);
      }
      if (!mounted) return;
      _showErrorMessage(
        'Ảnh bị lỗi hoặc không đọc được. Vui lòng chọn ảnh khác.',
      );
    } on FileSystemException {
      if (stored != null) {
        await widget.imageStorageService.deleteImage(stored.file.path);
      }
      if (!mounted) return;
      _showErrorMessage('Không thể đọc file ảnh đã chọn.');
    } catch (e) {
      if (stored != null) {
        await widget.imageStorageService.deleteImage(stored.file.path);
      }
      if (!mounted) return;
      _showErrorMessage('Có lỗi xảy ra khi phân tích ảnh: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  Future<void> _handleRealtimePressed() async {
    if (widget.onOpenRealtime != null) {
      widget.onOpenRealtime!();
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RealtimeScreen(
          detector: widget.detector,
          diseaseRepository: widget.diseaseRepository,
          scanRepository: widget.scanRepository,
          imageStorageService: widget.imageStorageService,
          onScanSaved: widget.onScanSaved,
          onReportWrong: widget.onReportWrong,
        ),
      ),
    );
  }

  Future<void> _showPermissionDeniedDialog({
    required String title,
    required String message,
  }) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await openAppSettings();
            },
            child: const Text('Mở Cài đặt'),
          ),
        ],
      ),
    );
  }

  void _showErrorMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppConstants.errorColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (widget.startupWarning != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppConstants.errorColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppConstants.errorColor.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: AppConstants.errorColor,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.startupWarning!,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppConstants.errorColor,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppConstants.lightGreenSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppConstants.primaryGreen.withValues(alpha: 0.25),
                ),
              ),
              child: Column(
                children: [
                  const Icon(
                    Icons.eco,
                    size: 64,
                    color: AppConstants.primaryGreen,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    AppConstants.appName,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Chụp hoặc chọn ảnh lá cà chua để AI khoanh vùng bệnh và gợi ý cách xử lý offline.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey.shade800,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed:
                  _isProcessing ? null : () => _pickAndDetect(ImageSource.camera),
              icon: const Icon(Icons.camera_alt_outlined),
              label: const Text('Chụp ảnh'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: _isProcessing
                  ? null
                  : () => _pickAndDetect(ImageSource.gallery),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Chọn từ thư viện'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _isProcessing ? null : _handleRealtimePressed,
              icon: const Icon(Icons.videocam_outlined),
              label: const Text('Quét thời gian thực'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                foregroundColor: colorScheme.primary,
                side: BorderSide(color: colorScheme.primary),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 16,
                  color: Colors.grey.shade700,
                ),
                const SizedBox(width: 6),
                Text(
                  AppConstants.tomatoOnlyNotice,
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey.shade700,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ],
        ),
        if (_isProcessing)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black45,
              child: Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 20,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 14),
                        Text(
                          'Đang phân tích ảnh...',
                          style: TextStyle(
                            color: Colors.grey.shade900,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
