import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/constants.dart';
import '../data/disease_repository.dart';
import '../data/scan_repository.dart';
import '../models/detection.dart';
import '../models/scan_record.dart';
import '../services/detector_service.dart';
import '../services/image_storage_service.dart';
import '../services/tflite_detector.dart';
import 'result_screen.dart';
import '../widgets/bbox_painter.dart';

/// Theo dõi một đối tượng qua các khung hình liên tiếp để chống nhấp nháy.
class _TrackedBox {
  final Detection detection;
  final int consecutiveFrames;

  const _TrackedBox({
    required this.detection,
    required this.consecutiveFrames,
  });
}

/// Bộ làm mượt khung phát hiện cho chế độ quét thời gian thực:
/// - Chỉ hiển thị hộp khi xuất hiện ở ít nhất [minConsecutiveFrames] khung liên tiếp (cùng lớp, IoU >= [matchIouThreshold]).
/// - Giữ lại các hộp đã xác nhận tối đa [holdDuration] (~300ms) nếu khung kế tiếp tạm thời bị hụt.
class RealtimeDetectionSmoother {
  final int minConsecutiveFrames;
  final Duration holdDuration;
  final double matchIouThreshold;

  List<_TrackedBox> _previousTracks = const [];
  List<Detection> _lastConfirmed = const [];
  DateTime? _lastConfirmedAt;

  RealtimeDetectionSmoother({
    this.minConsecutiveFrames = 2,
    this.holdDuration = const Duration(milliseconds: 300),
    this.matchIouThreshold = 0.3,
  });

  /// Cập nhật kết quả thô của khung hình mới và trả về danh sách hộp đã làm mượt để vẽ.
  List<Detection> update(List<Detection> rawDetections, {DateTime? now}) {
    final timestamp = now ?? DateTime.now();

    final usedPrevIndices = <int>{};
    final nextTracks = <_TrackedBox>[];

    for (final det in rawDetections) {
      var bestPrevIndex = -1;
      var bestIou = 0.0;

      for (var i = 0; i < _previousTracks.length; i++) {
        if (usedPrevIndices.contains(i)) continue;
        final prev = _previousTracks[i].detection;
        if (prev.classIndex != det.classIndex) continue;

        final iou = TfliteDetector.computeIoU(
          det.x,
          det.y,
          det.x + det.w,
          det.y + det.h,
          prev.x,
          prev.y,
          prev.x + prev.w,
          prev.y + prev.h,
        );
        if (iou >= matchIouThreshold && iou > bestIou) {
          bestIou = iou;
          bestPrevIndex = i;
        }
      }

      if (bestPrevIndex >= 0) {
        usedPrevIndices.add(bestPrevIndex);
        nextTracks.add(
          _TrackedBox(
            detection: det,
            consecutiveFrames: _previousTracks[bestPrevIndex].consecutiveFrames + 1,
          ),
        );
      } else {
        nextTracks.add(
          _TrackedBox(detection: det, consecutiveFrames: 1),
        );
      }
    }

    _previousTracks = nextTracks;

    final confirmed = nextTracks
        .where((track) => track.consecutiveFrames >= minConsecutiveFrames)
        .map((track) => track.detection)
        .toList();

    if (confirmed.isNotEmpty) {
      _lastConfirmed = confirmed;
      _lastConfirmedAt = timestamp;
      return confirmed;
    }

    if (_lastConfirmed.isNotEmpty &&
        _lastConfirmedAt != null &&
        timestamp.difference(_lastConfirmedAt!) <= holdDuration) {
      return _lastConfirmed;
    }

    _lastConfirmed = const [];
    _lastConfirmedAt = null;
    return const [];
  }

  /// Xóa trạng thái lịch sử khung khi tạm dừng hoặc khởi động lại luồng camera.
  void reset() {
    _previousTracks = const [];
    _lastConfirmed = const [];
    _lastConfirmedAt = null;
  }
}

/// Màn hình quét bệnh lá cà chua theo thời gian thực qua luồng camera trực tiếp.
class RealtimeScreen extends StatefulWidget {
  final DetectorService detector;
  final DiseaseRepository? diseaseRepository;
  final ScanRepository scanRepository;
  final ImageStorageService imageStorageService;

  /// Callback thông báo sau khi đã lưu một lần quét mới vào SQLite.
  final VoidCallback? onScanSaved;

  /// Callback ghi đè màn Báo sai từ màn Kết quả (hữu ích khi test).
  final Future<void> Function(BuildContext context, ScanRecord scan)?
      onReportWrong;

  const RealtimeScreen({
    super.key,
    required this.detector,
    this.diseaseRepository,
    required this.scanRepository,
    required this.imageStorageService,
    this.onScanSaved,
    this.onReportWrong,
  });

  @override
  State<RealtimeScreen> createState() => _RealtimeScreenState();
}

class _RealtimeScreenState extends State<RealtimeScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  CameraDescription? _cameraDescription;

  bool _isInitializing = true;
  bool _permissionDenied = false;
  String? _errorMessage;

  bool _isStreaming = false;
  bool _isInferring = false;
  bool _isCapturing = false;
  bool _isOnResultScreen = false;
  Future<void>? _inFlightInference;

  final RealtimeDetectionSmoother _smoother = RealtimeDetectionSmoother();
  final Queue<DateTime> _recentFrameTimes = Queue<DateTime>();

  List<Detection> _displayedDetections = const [];
  int _lastInferenceMs = 0;
  double _currentFps = 0.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCameraFlow();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _releaseCameraSync();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isOnResultScreen) return;

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _disposeCamera();
    } else if (state == AppLifecycleState.resumed) {
      if (_controller == null && !_isInitializing) {
        _initCameraFlow();
      }
    }
  }

  /// Xin quyền camera, khởi tạo [CameraController] ở mức trung bình (YUV420) và bật imageStream.
  Future<void> _initCameraFlow() async {
    if (!mounted) return;
    setState(() {
      _isInitializing = true;
      _permissionDenied = false;
      _errorMessage = null;
    });

    final granted = await _requestCameraPermission();
    if (!mounted) return;
    if (!granted) {
      setState(() {
        _isInitializing = false;
        _permissionDenied = true;
      });
      return;
    }

    try {
      if (!widget.detector.isInitialized) {
        await widget.detector.initialize();
      }

      final cameras = await availableCameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        setState(() {
          _isInitializing = false;
          _errorMessage = 'Thiết bị không tìm thấy camera khả dụng.';
        });
        return;
      }

      final selectedCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        selectedCamera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );

      await controller.initialize();
      try {
        await controller.lockCaptureOrientation(DeviceOrientation.portraitUp);
      } catch (_) {
        // Một số camera ảo (emulator) không hỗ trợ khóa hướng chụp; bỏ qua an toàn.
      }

      if (!mounted) {
        await controller.dispose();
        return;
      }

      _cameraDescription = selectedCamera;
      _controller = controller;
      _smoother.reset();
      _recentFrameTimes.clear();

      setState(() {
        _isInitializing = false;
        _displayedDetections = const [];
        _lastInferenceMs = 0;
        _currentFps = 0.0;
      });

      await _startImageStreamIfNeeded();
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorMessage =
            'Không thể khởi động camera (${e.code}): ${e.description ?? "Lỗi không xác định"}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = 'Không thể mở chế độ quét thời gian thực: $e';
      });
    }
  }

  Future<bool> _requestCameraPermission() async {
    var status = await Permission.camera.status;
    if (status.isGranted) return true;
    status = await Permission.camera.request();
    return status.isGranted;
  }

  Future<void> _startImageStreamIfNeeded() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _isStreaming ||
        _isCapturing ||
        _isOnResultScreen) {
      return;
    }

    try {
      _isStreaming = true;
      await controller.startImageStream(_onCameraImage);
    } catch (e) {
      _isStreaming = false;
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Không thể bật luồng hình ảnh camera: $e';
      });
    }
  }

  Future<void> _stopImageStreamIfRunning() async {
    final controller = _controller;
    if (controller == null || !_isStreaming) return;
    _isStreaming = false;
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (_) {
      // Bỏ qua nếu stream đã dừng trước đó.
    }
  }

  Future<void> _disposeCamera() async {
    await _stopImageStreamIfRunning();
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      try {
        await controller.dispose();
      } catch (_) {
        // Bỏ qua lỗi giải phóng camera khi màn đang đóng.
      }
    }
  }

  void _releaseCameraSync() {
    final controller = _controller;
    _controller = null;
    _isStreaming = false;
    if (controller != null) {
      unawaited(() async {
        try {
          if (controller.value.isStreamingImages) {
            await controller.stopImageStream();
          }
        } catch (_) {}
        try {
          await controller.dispose();
        } catch (_) {}
      }());
    }
  }

  /// Callback nhận từng khung YUV420 từ camera.
  /// Nếu khung trước đang suy luận thì BỎ khung mới ngay lập tức (không xếp hàng đợi).
  void _onCameraImage(CameraImage image) {
    if (_isInferring || _isCapturing || !_isStreaming || !mounted) {
      return;
    }

    _isInferring = true;
    final sensorOrientation = _cameraDescription?.sensorOrientation ?? 90;
    final isFrontCamera =
        _cameraDescription?.lensDirection == CameraLensDirection.front;

    final future = _runFrameInference(
      image,
      sensorOrientation: sensorOrientation,
      isFrontCamera: isFrontCamera,
    );
    _inFlightInference = future;
    future.whenComplete(() {
      if (_inFlightInference == future) {
        _inFlightInference = null;
      }
      _isInferring = false;
    });
  }

  Future<void> _runFrameInference(
    CameraImage image, {
    required int sensorOrientation,
    required bool isFrontCamera,
  }) async {
    try {
      final result = await widget.detector.detectFrame(
        image,
        sensorOrientation: sensorOrientation,
      );
      if (!mounted || _isCapturing || !_isStreaming) return;

      final mappedDetections = isFrontCamera
          ? result.detections
              .map(
                (d) => Detection(
                  id: d.id,
                  scanId: d.scanId,
                  diseaseId: d.diseaseId,
                  classIndex: d.classIndex,
                  confidence: d.confidence,
                  x: (1.0 - (d.x + d.w)).clamp(0.0, 1.0),
                  y: d.y,
                  w: d.w,
                  h: d.h,
                  disease: d.disease,
                ),
              )
              .toList()
          : result.detections;

      final now = DateTime.now();
      final smoothed = _smoother.update(mappedDetections, now: now);
      final fps = _recordFrameAndComputeFps(now);

      setState(() {
        _displayedDetections = smoothed;
        _lastInferenceMs = result.inferenceMs;
        _currentFps = fps;
      });
    } catch (e) {
      debugPrint('[REALTIME] Lỗi suy luận khung hình: $e');
    }
  }

  /// Tính FPS trung bình trượt theo cửa sổ 2 giây gần nhất.
  double _recordFrameAndComputeFps(DateTime now) {
    _recentFrameTimes.addLast(now);
    final cutoff = now.subtract(const Duration(seconds: 2));
    while (_recentFrameTimes.isNotEmpty &&
        _recentFrameTimes.first.isBefore(cutoff)) {
      _recentFrameTimes.removeFirst();
    }
    if (_recentFrameTimes.length < 2) {
      return _lastInferenceMs > 0 ? 1000.0 / _lastInferenceMs : 0.0;
    }
    final spanMs =
        now.difference(_recentFrameTimes.first).inMilliseconds;
    if (spanMs <= 0) return 0.0;
    return (_recentFrameTimes.length - 1) * 1000.0 / spanMs;
  }

  /// Dừng stream, chụp ảnh chất lượng đầy đủ, chạy `detect(File)`, lưu SQLite rồi mở [ResultScreen].
  Future<void> _handleCaptureAndSave() async {
    final controller = _controller;
    if (_isCapturing ||
        controller == null ||
        !controller.value.isInitialized) {
      return;
    }

    setState(() {
      _isCapturing = true;
    });

    StoredImageInfo? stored;
    XFile? capturedFile;
    try {
      await _stopImageStreamIfRunning();

      // Chờ khung hình đang chạy trong worker isolate hoàn tất trước khi suy luận ảnh chụp.
      final pending = _inFlightInference;
      if (pending != null) {
        try {
          await pending.timeout(const Duration(seconds: 3));
        } catch (_) {}
      }

      capturedFile = await controller.takePicture();
      stored = await widget.imageStorageService.saveScanImage(
        File(capturedFile.path),
      );
      final detectionResult = await widget.detector.detect(stored.file);

      final savedScan = await widget.scanRepository.saveScan(
        imagePath: stored.file.path,
        source: ScanSource.realtime,
        inferenceMs: detectionResult.inferenceMs,
        detections: detectionResult.detections,
      );

      widget.onScanSaved?.call();

      // Xóa file ảnh tạm do plugin camera tạo ra để tiết kiệm bộ nhớ.
      if (capturedFile.path != stored.file.path) {
        try {
          final tempFile = File(capturedFile.path);
          if (await tempFile.exists()) {
            await tempFile.delete();
          }
        } catch (_) {}
      }

      if (!mounted) return;
      _isOnResultScreen = true;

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

      _isOnResultScreen = false;
      if (!mounted) return;

      _smoother.reset();
      _recentFrameTimes.clear();
      setState(() {
        _isCapturing = false;
        _displayedDetections = const [];
      });

      if (_controller == null || !_controller!.value.isInitialized) {
        await _initCameraFlow();
      } else {
        await _startImageStreamIfNeeded();
      }
    } catch (e) {
      _isOnResultScreen = false;
      if (stored != null) {
        await widget.imageStorageService.deleteImage(stored.file.path);
      }
      if (!mounted) return;
      setState(() {
        _isCapturing = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Không thể chụp và lưu ảnh: $e'),
          backgroundColor: AppConstants.errorColor,
        ),
      );
      await _startImageStreamIfNeeded();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_permissionDenied) {
      return _buildPermissionDeniedView();
    }
    if (_errorMessage != null) {
      return _buildErrorView(_errorMessage!);
    }
    if (_isInitializing ||
        _controller == null ||
        !_controller!.value.isInitialized) {
      return _buildLoadingView();
    }

    return _buildLiveCameraView();
  }

  Widget _buildLoadingView() {
    return SafeArea(
      child: Stack(
        children: [
          const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: Colors.white),
                SizedBox(height: 16),
                Text(
                  'Đang khởi động camera...',
                  style: TextStyle(color: Colors.white, fontSize: 15),
                ),
              ],
            ),
          ),
          Positioned(
            top: 8,
            left: 8,
            child: IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              tooltip: 'Quay lại',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionDeniedView() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back, color: Colors.white),
              ),
            ),
            const Spacer(),
            const Icon(
              Icons.no_photography_outlined,
              size: 64,
              color: Colors.white70,
            ),
            const SizedBox(height: 16),
            const Text(
              'Chưa có quyền truy cập Camera',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Ứng dụng cần quyền Camera để quét bệnh lá cà chua theo thời gian thực. '
              'Vui lòng mở Cài đặt và bật quyền Camera cho ứng dụng.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, height: 1.4),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: _initCameraFlow,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                  ),
                  child: const Text('Thử lại'),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: openAppSettings,
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text('Mở Cài đặt'),
                ),
              ],
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorView(String message) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back, color: Colors.white),
              ),
            ),
            const Spacer(),
            const Icon(
              Icons.error_outline,
              size: 60,
              color: Colors.orangeAccent,
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _initCameraFlow,
              icon: const Icon(Icons.refresh),
              label: const Text('Thử lại'),
            ),
            const Spacer(),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveCameraView() {
    final controller = _controller!;
    final sensorOrientation = _cameraDescription?.sensorOrientation ?? 90;
    final previewSize = controller.value.previewSize ?? const Size(640, 480);

    // Kích thước khung preview sau khi xoay theo cảm biến (portrait khi 90/270 độ).
    final isQuarterTurn =
        sensorOrientation == 90 || sensorOrientation == 270;
    final displayW = isQuarterTurn ? previewSize.height : previewSize.width;
    final displayH = isQuarterTurn ? previewSize.width : previewSize.height;
    final previewAspect = displayW / displayH;

    return Stack(
      fit: StackFit.expand,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final screenW = constraints.maxWidth;
            final screenH = constraints.maxHeight;
            final screenAspect = screenW / screenH;

            // Tính hình chữ nhật phủ kín màn hình (BoxFit.cover) dùng chung cho cả CameraPreview và BboxPainter.
            final double renderW;
            final double renderH;
            if (screenAspect > previewAspect) {
              renderW = screenW;
              renderH = screenW / previewAspect;
            } else {
              renderH = screenH;
              renderW = screenH * previewAspect;
            }
            final offsetX = (screenW - renderW) / 2.0;
            final offsetY = (screenH - renderH) / 2.0;
            final visibleBounds = Rect.fromLTWH(
              -offsetX,
              -offsetY,
              screenW,
              screenH,
            );

            return ClipRect(
              child: Stack(
                children: [
                  Positioned(
                    left: offsetX,
                    top: offsetY,
                    width: renderW,
                    height: renderH,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CameraPreview(controller),
                        IgnorePointer(
                          child: CustomPaint(
                            painter: BboxPainter(
                              detections: _displayedDetections,
                              visibleBounds: visibleBounds,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        // Thanh trên: nút quay lại + thông số FPS / ms ở góc phải.
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Material(
                      color: Colors.black54,
                      shape: const CircleBorder(),
                      child: IconButton(
                        onPressed: _isCapturing
                            ? null
                            : () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        tooltip: 'Quay lại',
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_currentFps.toStringAsFixed(1)} FPS  |  $_lastInferenceMs ms',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.center,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black45,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Text(
                      AppConstants.tomatoOnlyNotice,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        // Thanh dưới: trạng thái phát hiện + nút "Chụp và lưu".
        Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_displayedDetections.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        '${_displayedDetections.first.displayName} '
                        '(${_displayedDetections.first.confidencePercent}%)',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _isCapturing ? null : _handleCaptureAndSave,
                      icon: const Icon(Icons.camera_alt),
                      label: Text(
                        _isCapturing ? 'Đang chụp và phân tích...' : 'Chụp và lưu',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppConstants.primaryGreen,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        textStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_isCapturing)
          const Positioned.fill(
            child: ColoredBox(
              color: Colors.black45,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.white),
                    SizedBox(height: 12),
                    Text(
                      'Đang lưu và phân tích ảnh...',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
