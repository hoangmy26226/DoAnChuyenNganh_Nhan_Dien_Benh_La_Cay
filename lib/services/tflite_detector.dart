import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import '../core/constants.dart';
import '../data/disease_repository.dart';
import '../models/detection.dart';
import '../models/disease.dart';
import 'detector_service.dart';

/// Thông tin biến đổi letterbox dùng để quy đổi tọa độ bbox về ảnh gốc.
class LetterboxMeta {
  /// Chiều rộng ảnh gốc (sau khi áp dụng xoay EXIF).
  final int originalWidth;

  /// Chiều cao ảnh gốc (sau khi áp dụng xoay EXIF).
  final int originalHeight;

  /// Kích thước cạnh ảnh đầu vào model (640).
  final int inputSize;

  /// Tỉ lệ thu phóng đồng nhất giữa ảnh gốc và ảnh trong khung letterbox.
  final double scale;

  /// Số pixel đệm bên trái.
  final int padLeft;

  /// Số pixel đệm phía trên.
  final int padTop;

  const LetterboxMeta({
    required this.originalWidth,
    required this.originalHeight,
    required this.inputSize,
    required this.scale,
    required this.padLeft,
    required this.padTop,
  });
}

/// Dữ liệu tiền xử lý đầu vào gồm tensor NCHW float32 và thông tin letterbox.
class PreprocessedInput {
  /// Tensor phẳng NCHW `[1, 3, 640, 640]` (R, G, B chia 255.0).
  final Float32List tensor;

  /// Thông tin letterbox để đổi tọa độ đầu ra về ảnh gốc.
  final LetterboxMeta meta;

  const PreprocessedInput({
    required this.tensor,
    required this.meta,
  });
}

/// Thống kê khoảng giá trị tọa độ thô đầu ra (cố định `coordMode = normalized(0..1)`).
class OutputCoordStats {
  /// Khoảng hợp lệ kỳ vọng của tọa độ chuẩn hóa trước khi kẹp vào khung ảnh.
  static const double expectedMinCoord = 0.0;
  static const double expectedMaxCoord = 1.2;

  final double cxMin;
  final double cxMax;
  final double cyMin;
  final double cyMax;
  final double wMin;
  final double wMax;
  final double hMin;
  final double hMax;
  final double scoreMax;

  const OutputCoordStats({
    required this.cxMin,
    required this.cxMax,
    required this.cyMin,
    required this.cyMax,
    required this.wMin,
    required this.wMax,
    required this.hMin,
    required this.hMax,
    required this.scoreMax,
  });

  /// `true` nếu có giá trị `cx, cy, w, h` nằm ngoài khoảng `0..1.2`.
  bool get hasOutOfRangeCoords =>
      cxMin < expectedMinCoord ||
      cyMin < expectedMinCoord ||
      wMin < expectedMinCoord ||
      hMin < expectedMinCoord ||
      cxMax > expectedMaxCoord ||
      cyMax > expectedMaxCoord ||
      wMax > expectedMaxCoord ||
      hMax > expectedMaxCoord;

  @override
  String toString() {
    return 'cx=[${cxMin.toStringAsFixed(3)}..${cxMax.toStringAsFixed(3)}], '
        'cy=[${cyMin.toStringAsFixed(3)}..${cyMax.toStringAsFixed(3)}], '
        'w=[${wMin.toStringAsFixed(3)}..${wMax.toStringAsFixed(3)}], '
        'h=[${hMin.toStringAsFixed(3)}..${hMax.toStringAsFixed(3)}], '
        'maxScore=${scoreMax.toStringAsFixed(4)}, '
        'coordMode=normalized(0..1)';
  }
}

/// Kết quả giải mã thuần Dart (dùng chung trong worker isolate và unit test).
class DecodedYoloOutput {
  final List<Detection> detections;
  final OutputCoordStats stats;

  const DecodedYoloOutput({
    required this.detections,
    required this.stats,
  });
}

/// Ứng viên hộp phát hiện trung gian theo tọa độ pixel `(x1, y1, x2, y2)` trong khung 640x640.
class _BoxCandidate {
  final int classIndex;
  final double confidence;
  final double x1;
  final double y1;
  final double x2;
  final double y2;

  const _BoxCandidate({
    required this.classIndex,
    required this.confidence,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
  });
}

/// Bộ nhận diện bệnh lá cà chua chạy offline bằng TFLite (`assets/models/best.tflite`).
///
/// Thông số tensor thực tế đã đo trên `best.tflite` (Android emulator-5554, `tflite_flutter 0.12.1`):
/// - Input  : `[1, 3, 640, 640]` `float32` (NCHW: `[batch, channel(RGB), y, x]`, chia 255.0)
/// - Output : `[1, 14, 8400]` `float32` (4 tọa độ `cx, cy, w, h` + 10 điểm lớp; không objectness, cần NMS IoU 0.45)
/// - Tọa độ đầu ra đã chuẩn hóa `0..1` theo khung 640x640 (đo thực tế: `cx=[0.006..0.992]`, `cy=[0.012..1.039]`, `w=[0.013..0.974]`, `h=[0.011..0.682]`).
class TfliteDetector implements DetectorService {
  static const List<int> expectedInputShape = [
    1,
    3,
    AppConstants.modelInputSize,
    AppConstants.modelInputSize,
  ];
  static const List<int> expectedOutputShape = [
    1,
    4 + AppConstants.numClasses,
    8400,
  ];
  static const int numAnchors = 8400;

  final DiseaseRepository _diseaseRepository;
  final String modelAssetPath;

  Map<int, Disease> _diseaseMap = const {};
  bool _initialized = false;

  Isolate? _workerIsolate;
  SendPort? _workerSendPort;
  ReceivePort? _mainReceivePort;
  StreamSubscription<dynamic>? _responseSub;
  int _nextRequestId = 0;
  final Map<int, Completer<Map<String, dynamic>>> _pendingRequests = {};

  /// Shape và kiểu dữ liệu thực tế đo từ model sau khi nạp.
  List<int>? inputShape;
  String? inputType;
  List<int>? outputShape;
  String? outputType;

  TfliteDetector({
    DiseaseRepository? diseaseRepository,
    this.modelAssetPath = AppConstants.modelAssetPath,
  }) : _diseaseRepository = diseaseRepository ?? DiseaseRepository();

  @override
  bool get isInitialized => _initialized;

  @override
  Future<void> initialize() async {
    if (_initialized) return;

    final assetData = await rootBundle.load(modelAssetPath);
    final modelBytes = assetData.buffer.asUint8List(
      assetData.offsetInBytes,
      assetData.lengthInBytes,
    );

    _diseaseMap = await _diseaseRepository.getMapByClassIndex();

    final readyCompleter = Completer<SendPort>();
    _mainReceivePort = ReceivePort();
    _responseSub = _mainReceivePort!.listen((message) {
      if (message is SendPort) {
        if (!readyCompleter.isCompleted) {
          readyCompleter.complete(message);
        }
        return;
      }
      if (message is Map<String, dynamic>) {
        final reqId = message['id'] as int?;
        if (reqId != null) {
          final completer = _pendingRequests.remove(reqId);
          completer?.complete(message);
        }
      }
    });

    _workerIsolate = await Isolate.spawn(
      _tfliteWorkerEntryPoint,
      _mainReceivePort!.sendPort,
      debugName: 'TfliteDetectorWorker',
    );
    _workerSendPort = await readyCompleter.future;

    final initResponse = await _sendWorkerRequest({
      'cmd': 'init',
      'modelBytes': TransferableTypedData.fromList([modelBytes]),
    });

    if (initResponse['ok'] != true) {
      await dispose();
      throw StateError(
        'Không thể nạp model TFLite: ${initResponse['error']}',
      );
    }

    inputShape = (initResponse['inputShape'] as List<dynamic>).cast<int>();
    inputType = initResponse['inputType'] as String;
    outputShape = (initResponse['outputShape'] as List<dynamic>).cast<int>();
    outputType = initResponse['outputType'] as String;

    debugPrint(
      '[TFLITE] Input tensor : shape=$inputShape, dtype=$inputType',
    );
    debugPrint(
      '[TFLITE] Output tensor: shape=$outputShape, dtype=$outputType',
    );

    final inputValid = listEquals(inputShape, expectedInputShape) &&
        inputType!.toLowerCase().contains('float32');
    final outputValid = listEquals(outputShape, expectedOutputShape) &&
        outputType!.toLowerCase().contains('float32');

    if (!inputValid || !outputValid) {
      final mismatchMsg =
          'Shape/dtype model không khớp đặc tả! '
          'Thực tế: input=$inputShape ($inputType), output=$outputShape ($outputType); '
          'Kỳ vọng: input=$expectedInputShape (float32), output=$expectedOutputShape (float32).';
      await dispose();
      throw StateError(mismatchMsg);
    }

    _initialized = true;
  }

  @override
  Future<DetectionResult> detect(File imageFile) async {
    if (!_initialized) {
      await initialize();
    }

    if (!await imageFile.exists()) {
      throw FileSystemException(
        'Không tìm thấy file ảnh để nhận diện',
        imageFile.path,
      );
    }

    final response = await _sendWorkerRequest({
      'cmd': 'detectFile',
      'imagePath': imageFile.path,
      'confidenceThreshold': AppConstants.confidenceThreshold,
      'iouThreshold': AppConstants.nmsIouThreshold,
      'classAgnosticIouThreshold': AppConstants.classAgnosticNmsIouThreshold,
    });

    if (response['ok'] != true) {
      final errType = response['errorType'] as String? ?? 'Error';
      final errMsg = response['error'] as String? ?? 'Lỗi không xác định';
      if (errType == 'FormatException') {
        throw FormatException(errMsg);
      }
      throw StateError(errMsg);
    }

    final result = _parseWorkerDetectionResponse(response);
    final coordLog = response['coordStats'] as String;
    final hasOutOfRangeCoords = response['hasOutOfRangeCoords'] as bool? ?? false;

    debugPrint('[TFLITE] File: ${imageFile.path} | inference=${result.inferenceMs}ms');
    debugPrint('[TFLITE] Coords: $coordLog');
    if (hasOutOfRangeCoords) {
      debugPrint(
        '[TFLITE WARNING] Tọa độ đầu ra nằm ngoài khoảng '
        '${OutputCoordStats.expectedMinCoord}..${OutputCoordStats.expectedMaxCoord}: $coordLog',
      );
    }
    final topCount = math.min(3, result.detections.length);
    if (topCount == 0) {
      debugPrint('[TFLITE] Top detections: 0 (không có hộp >= ${AppConstants.confidenceThreshold})');
    } else {
      for (var i = 0; i < topCount; i++) {
        final d = result.detections[i];
        debugPrint(
          '[TFLITE] Top ${i + 1}: ${d.displayName} '
          '(${d.disease?.labelEn ?? "class=${d.classIndex}"}) '
          'conf=${(d.confidence * 100).toStringAsFixed(1)}% '
          'bbox=[x=${d.x.toStringAsFixed(3)}, y=${d.y.toStringAsFixed(3)}, '
          'w=${d.w.toStringAsFixed(3)}, h=${d.h.toStringAsFixed(3)}]',
        );
      }
    }

    return result;
  }

  @override
  Future<DetectionResult> detectFrame(
    CameraImage image, {
    int sensorOrientation = 0,
  }) async {
    if (!_initialized) {
      await initialize();
    }

    if (image.planes.length < 2) {
      throw FormatException(
        'Khung hình camera không đủ plane YUV420 (${image.planes.length} plane).',
      );
    }

    final yPlane = image.planes[0];
    final uPlane = image.planes[1];
    final hasThirdPlane = image.planes.length >= 3;
    final vPlane = hasThirdPlane ? image.planes[2] : uPlane;

    final response = await _sendWorkerRequest({
      'cmd': 'detectYuv420',
      'width': image.width,
      'height': image.height,
      'sensorOrientation': sensorOrientation,
      'yBytes': TransferableTypedData.fromList([yPlane.bytes]),
      'uBytes': TransferableTypedData.fromList([uPlane.bytes]),
      'vBytes': hasThirdPlane
          ? TransferableTypedData.fromList([vPlane.bytes])
          : null,
      'yRowStride': yPlane.bytesPerRow,
      'yPixelStride': yPlane.bytesPerPixel ?? 1,
      'uRowStride': uPlane.bytesPerRow,
      'uPixelStride': uPlane.bytesPerPixel ?? 1,
      'vRowStride': vPlane.bytesPerRow,
      'vPixelStride': vPlane.bytesPerPixel ?? 1,
      'isInterleavedUvTwoPlane': !hasThirdPlane,
      'confidenceThreshold': AppConstants.confidenceThreshold,
      'iouThreshold': AppConstants.nmsIouThreshold,
      'classAgnosticIouThreshold': AppConstants.classAgnosticNmsIouThreshold,
    });

    if (response['ok'] != true) {
      final errType = response['errorType'] as String? ?? 'Error';
      final errMsg = response['error'] as String? ?? 'Lỗi không xác định';
      if (errType == 'FormatException') {
        throw FormatException(errMsg);
      }
      throw StateError(errMsg);
    }

    final hasOutOfRangeCoords = response['hasOutOfRangeCoords'] as bool? ?? false;
    if (hasOutOfRangeCoords) {
      debugPrint(
        '[TFLITE WARNING] Tọa độ khung realtime ngoài khoảng '
        '${OutputCoordStats.expectedMinCoord}..${OutputCoordStats.expectedMaxCoord}: '
        '${response['coordStats']}',
      );
    }

    return _parseWorkerDetectionResponse(response);
  }

  /// Ánh xạ dữ liệu phát hiện thô từ worker isolate thành [DetectionResult] gắn thông tin bệnh.
  DetectionResult _parseWorkerDetectionResponse(Map<String, dynamic> response) {
    final inferenceMs = response['inferenceMs'] as int;
    final rawList = (response['detections'] as List<dynamic>)
        .cast<Map<String, dynamic>>();

    final detections = rawList.map((item) {
      final classIndex = item['classIndex'] as int;
      final disease = _diseaseMap[classIndex];
      return Detection(
        classIndex: classIndex,
        diseaseId: disease?.id,
        confidence: (item['confidence'] as num).toDouble(),
        x: (item['x'] as num).toDouble(),
        y: (item['y'] as num).toDouble(),
        w: (item['w'] as num).toDouble(),
        h: (item['h'] as num).toDouble(),
        disease: disease,
      );
    }).toList();

    return DetectionResult(
      detections: detections,
      inferenceMs: inferenceMs,
    );
  }

  @override
  Future<void> dispose() async {
    _initialized = false;
    final sendPort = _workerSendPort;
    _workerSendPort = null;

    if (sendPort != null) {
      try {
        await _sendWorkerRequestWithPort(sendPort, {'cmd': 'dispose'})
            .timeout(const Duration(seconds: 2));
      } catch (_) {
        // Bỏ qua nếu worker đã dừng trước đó.
      }
    }

    for (final completer in _pendingRequests.values) {
      if (!completer.isCompleted) {
        completer.complete({'ok': false, 'error': 'Detector đã đóng'});
      }
    }
    _pendingRequests.clear();

    await _responseSub?.cancel();
    _responseSub = null;
    _mainReceivePort?.close();
    _mainReceivePort = null;

    _workerIsolate?.kill(priority: Isolate.immediate);
    _workerIsolate = null;
  }

  Future<Map<String, dynamic>> _sendWorkerRequest(
    Map<String, dynamic> payload,
  ) {
    final sendPort = _workerSendPort;
    if (sendPort == null) {
      throw StateError('Worker isolate chưa khởi tạo.');
    }
    return _sendWorkerRequestWithPort(sendPort, payload);
  }

  Future<Map<String, dynamic>> _sendWorkerRequestWithPort(
    SendPort sendPort,
    Map<String, dynamic> payload,
  ) {
    final reqId = ++_nextRequestId;
    final completer = Completer<Map<String, dynamic>>();
    _pendingRequests[reqId] = completer;
    sendPort.send({...payload, 'id': reqId});
    return completer.future;
  }

  /// Tiền xử lý ảnh tĩnh: áp dụng xoay EXIF, letterbox về 640x640 (đệm 114),
  /// chuyển RGB chia 255.0 và xếp theo NCHW `[1, 3, 640, 640]` (`[0][c][y][x]`).
  static PreprocessedInput preprocessImage(
    img.Image rawImage, {
    int inputSize = AppConstants.modelInputSize,
    int padValue = AppConstants.letterboxPadValue,
  }) {
    // Áp dụng hướng xoay EXIF để ảnh suy luận khớp hướng hiển thị của Flutter.
    final oriented = img.bakeOrientation(rawImage);
    final origW = oriented.width;
    final origH = oriented.height;
    if (origW <= 0 || origH <= 0) {
      throw const FormatException('Kích thước ảnh không hợp lệ');
    }

    final scale = math.min(inputSize / origW, inputSize / origH);
    final newW = math.max(1, (origW * scale).round());
    final newH = math.max(1, (origH * scale).round());
    final padLeft = (inputSize - newW) ~/ 2;
    final padTop = (inputSize - newH) ~/ 2;

    final resized = img.copyResize(
      oriented,
      width: newW,
      height: newH,
      interpolation: img.Interpolation.linear,
    );

    final planeSize = inputSize * inputSize;
    final tensor = Float32List(3 * planeSize);
    final padNorm = padValue / 255.0;
    tensor.fillRange(0, tensor.length, padNorm);

    final maxChannel = resized.maxChannelValue;
    final channelScale = maxChannel > 0 ? 1.0 / maxChannel : (1.0 / 255.0);

    for (var y = 0; y < newH; y++) {
      final dstRowOffset = (y + padTop) * inputSize + padLeft;
      for (var x = 0; x < newW; x++) {
        final pixel = resized.getPixel(x, y);
        final dstIdx = dstRowOffset + x;
        tensor[dstIdx] = pixel.r * channelScale;
        tensor[planeSize + dstIdx] = pixel.g * channelScale;
        tensor[2 * planeSize + dstIdx] = pixel.b * channelScale;
      }
    }

    return PreprocessedInput(
      tensor: tensor,
      meta: LetterboxMeta(
        originalWidth: origW,
        originalHeight: origH,
        inputSize: inputSize,
        scale: scale,
        padLeft: padLeft,
        padTop: padTop,
      ),
    );
  }

  /// Tiền xử lý khung hình YUV420 từ camera trực tiếp: chuyển YUV420 -> RGB (BT.601),
  /// xoay theo [sensorOrientation] (0, 90, 180, 270 độ theo chiều kim đồng hồ),
  /// letterbox về [inputSize]x[inputSize] (đệm 114) và xếp theo NCHW `[1, 3, 640, 640]`.
  ///
  /// Có thể truyền [reuseBuffer] để tái sử dụng bộ nhớ giữa các khung hình trong worker isolate.
  static PreprocessedInput preprocessYuv420({
    required Uint8List yBytes,
    required Uint8List uBytes,
    required Uint8List vBytes,
    required int width,
    required int height,
    required int yRowStride,
    required int uRowStride,
    required int vRowStride,
    int yPixelStride = 1,
    int uPixelStride = 1,
    int vPixelStride = 1,
    int uOffset = 0,
    int vOffset = 0,
    int sensorOrientation = 0,
    int inputSize = AppConstants.modelInputSize,
    int padValue = AppConstants.letterboxPadValue,
    Float32List? reuseBuffer,
  }) {
    if (width <= 0 || height <= 0) {
      throw const FormatException('Kích thước khung hình YUV420 không hợp lệ');
    }
    if (yBytes.isEmpty || uBytes.isEmpty || vBytes.isEmpty) {
      throw const FormatException('Dữ liệu plane YUV420 bị rỗng');
    }

    final normalizedRotation = ((sensorOrientation % 360) + 360) % 360;
    final isQuarterTurn = normalizedRotation == 90 || normalizedRotation == 270;
    final rotW = isQuarterTurn ? height : width;
    final rotH = isQuarterTurn ? width : height;

    final scale = math.min(inputSize / rotW, inputSize / rotH);
    final newW = math.max(1, (rotW * scale).round());
    final newH = math.max(1, (rotH * scale).round());
    final padLeft = (inputSize - newW) ~/ 2;
    final padTop = (inputSize - newH) ~/ 2;

    final planeSize = inputSize * inputSize;
    final requiredLen = 3 * planeSize;
    final tensor = (reuseBuffer != null && reuseBuffer.length == requiredLen)
        ? reuseBuffer
        : Float32List(requiredLen);

    final padNorm = padValue / 255.0;
    tensor.fillRange(0, requiredLen, padNorm);

    // Ánh xạ sẵn tọa độ đầu ra trong vùng ảnh letterbox về tọa độ ảnh đã xoay.
    final oxLookup = Int32List(newW);
    for (var dx = 0; dx < newW; dx++) {
      var ox = ((dx + 0.5) / scale).floor();
      if (ox < 0) {
        ox = 0;
      } else if (ox >= rotW) {
        ox = rotW - 1;
      }
      oxLookup[dx] = ox;
    }

    final oyLookup = Int32List(newH);
    for (var dy = 0; dy < newH; dy++) {
      var oy = ((dy + 0.5) / scale).floor();
      if (oy < 0) {
        oy = 0;
      } else if (oy >= rotH) {
        oy = rotH - 1;
      }
      oyLookup[dy] = oy;
    }

    final yMaxIdx = yBytes.length - 1;
    final uMaxIdx = uBytes.length - 1;
    final vMaxIdx = vBytes.length - 1;
    const inv255 = 1.0 / 255.0;

    for (var dy = 0; dy < newH; dy++) {
      final oy = oyLookup[dy];
      final dstRowOffset = (dy + padTop) * inputSize + padLeft;

      for (var dx = 0; dx < newW; dx++) {
        final ox = oxLookup[dx];

        // Đổi ngược từ tọa độ ảnh hiển thị (ox, oy) về tọa độ cảm biến gốc (sx, sy).
        final int sx;
        final int sy;
        switch (normalizedRotation) {
          case 90:
            sx = oy;
            sy = height - 1 - ox;
          case 180:
            sx = width - 1 - ox;
            sy = height - 1 - oy;
          case 270:
            sx = width - 1 - oy;
            sy = ox;
          default:
            sx = ox;
            sy = oy;
        }

        var yIdx = sy * yRowStride + sx * yPixelStride;
        if (yIdx > yMaxIdx) yIdx = yMaxIdx;

        final uvX = sx >> 1;
        final uvY = sy >> 1;
        var uIdx = uOffset + uvY * uRowStride + uvX * uPixelStride;
        if (uIdx > uMaxIdx) uIdx = uMaxIdx;
        var vIdx = vOffset + uvY * vRowStride + uvX * vPixelStride;
        if (vIdx > vMaxIdx) vIdx = vMaxIdx;

        final yVal = yBytes[yIdx];
        final uVal = uBytes[uIdx] - 128;
        final vVal = vBytes[vIdx] - 128;

        // Quy đổi YUV -> RGB chuẩn BT.601 (tối ưu số nguyên).
        var r = yVal + ((1436 * vVal) >> 10);
        var g = yVal - ((352 * uVal + 731 * vVal) >> 10);
        var b = yVal + ((1815 * uVal) >> 10);

        if (r < 0) {
          r = 0;
        } else if (r > 255) {
          r = 255;
        }
        if (g < 0) {
          g = 0;
        } else if (g > 255) {
          g = 255;
        }
        if (b < 0) {
          b = 0;
        } else if (b > 255) {
          b = 255;
        }

        final dstIdx = dstRowOffset + dx;
        tensor[dstIdx] = r * inv255;
        tensor[planeSize + dstIdx] = g * inv255;
        tensor[2 * planeSize + dstIdx] = b * inv255;
      }
    }

    return PreprocessedInput(
      tensor: tensor,
      meta: LetterboxMeta(
        originalWidth: rotW,
        originalHeight: rotH,
        inputSize: inputSize,
        scale: scale,
        padLeft: padLeft,
        padTop: padTop,
      ),
    );
  }

  /// Giải mã tensor đầu ra `[1, 14, 8400]` (index kênh `c` của ô `i` = `c * 8400 + i`),
  /// lọc confidence >= [confidenceThreshold], chạy NMS theo từng lớp với [iouThreshold],
  /// sau đó chạy thêm lượt NMS không phân biệt lớp với [classAgnosticIouThreshold] (>= 0.5),
  /// đổi tọa độ về ảnh gốc và chuẩn hóa bbox `0..1`.
  static DecodedYoloOutput decodeOutputTensor(
    Float32List output, {
    required LetterboxMeta meta,
    int numClasses = AppConstants.numClasses,
    int anchors = numAnchors,
    double confidenceThreshold = AppConstants.confidenceThreshold,
    double iouThreshold = AppConstants.nmsIouThreshold,
    double classAgnosticIouThreshold = AppConstants.classAgnosticNmsIouThreshold,
  }) {
    final channels = 4 + numClasses;
    final expectedLen = channels * anchors;
    if (output.length < expectedLen) {
      throw ArgumentError(
        'Độ dài output tensor không hợp lệ: ${output.length} < $expectedLen',
      );
    }

    var cxMin = double.infinity;
    var cxMax = double.negativeInfinity;
    var cyMin = double.infinity;
    var cyMax = double.negativeInfinity;
    var wMin = double.infinity;
    var wMax = double.negativeInfinity;
    var hMin = double.infinity;
    var hMax = double.negativeInfinity;
    var globalScoreMax = double.negativeInfinity;

    for (var i = 0; i < anchors; i++) {
      final cx = output[i];
      final cy = output[anchors + i];
      final w = output[2 * anchors + i];
      final h = output[3 * anchors + i];
      if (cx < cxMin) cxMin = cx;
      if (cx > cxMax) cxMax = cx;
      if (cy < cyMin) cyMin = cy;
      if (cy > cyMax) cyMax = cy;
      if (w < wMin) wMin = w;
      if (w > wMax) wMax = w;
      if (h < hMin) hMin = h;
      if (h > hMax) hMax = h;
    }

    // Cố định coordMode = normalized(0..1) theo kết quả đo thực tế trên best.tflite.
    final coordScale = meta.inputSize.toDouble();

    final candidatesByClass = <int, List<_BoxCandidate>>{};

    for (var i = 0; i < anchors; i++) {
      var bestClass = -1;
      var bestScore = double.negativeInfinity;

      for (var c = 0; c < numClasses; c++) {
        final score = output[(4 + c) * anchors + i];
        if (score > bestScore) {
          bestScore = score;
          bestClass = c;
        }
      }

      if (bestScore > globalScoreMax) {
        globalScoreMax = bestScore;
      }
      if (bestClass < 0 || bestScore < confidenceThreshold) {
        continue;
      }

      final cx = output[i] * coordScale;
      final cy = output[anchors + i] * coordScale;
      final bw = output[2 * anchors + i] * coordScale;
      final bh = output[3 * anchors + i] * coordScale;
      if (bw <= 0 || bh <= 0) continue;

      final x1 = cx - bw / 2.0;
      final y1 = cy - bh / 2.0;
      final x2 = cx + bw / 2.0;
      final y2 = cy + bh / 2.0;

      candidatesByClass.putIfAbsent(bestClass, () => []).add(
            _BoxCandidate(
              classIndex: bestClass,
              confidence: bestScore,
              x1: x1,
              y1: y1,
              x2: x2,
              y2: y2,
            ),
          );
    }

    final classWiseKept = <_BoxCandidate>[];
    for (final entry in candidatesByClass.entries) {
      classWiseKept.addAll(
        _runNms(entry.value, iouThreshold, suppressAtEqual: false),
      );
    }

    // Lượt NMS không phân biệt lớp (IoU >= 0.5): hai hộp chồng nhau dù khác lớp chỉ giữ hộp điểm cao hơn.
    final keptBoxes = _runNms(
      classWiseKept,
      classAgnosticIouThreshold,
      suppressAtEqual: true,
    );

    final origW = meta.originalWidth.toDouble();
    final origH = meta.originalHeight.toDouble();
    final detections = <Detection>[];

    for (final box in keptBoxes) {
      final origX1 = ((box.x1 - meta.padLeft) / meta.scale).clamp(0.0, origW);
      final origY1 = ((box.y1 - meta.padTop) / meta.scale).clamp(0.0, origH);
      final origX2 = ((box.x2 - meta.padLeft) / meta.scale).clamp(0.0, origW);
      final origY2 = ((box.y2 - meta.padTop) / meta.scale).clamp(0.0, origH);

      final origBw = origX2 - origX1;
      final origBh = origY2 - origY1;
      if (origBw <= 0.5 || origBh <= 0.5) continue;

      detections.add(
        Detection(
          classIndex: box.classIndex,
          confidence: box.confidence.clamp(0.0, 1.0),
          x: (origX1 / origW).clamp(0.0, 1.0),
          y: (origY1 / origH).clamp(0.0, 1.0),
          w: (origBw / origW).clamp(0.0, 1.0),
          h: (origBh / origH).clamp(0.0, 1.0),
        ),
      );
    }

    return DecodedYoloOutput(
      detections: detections,
      stats: OutputCoordStats(
        cxMin: cxMin.isFinite ? cxMin : 0,
        cxMax: cxMax.isFinite ? cxMax : 0,
        cyMin: cyMin.isFinite ? cyMin : 0,
        cyMax: cyMax.isFinite ? cyMax : 0,
        wMin: wMin.isFinite ? wMin : 0,
        wMax: wMax.isFinite ? wMax : 0,
        hMin: hMin.isFinite ? hMin : 0,
        hMax: hMax.isFinite ? hMax : 0,
        scoreMax: globalScoreMax.isFinite ? globalScoreMax : 0,
      ),
    );
  }

  /// Tính Intersection over Union (IoU) giữa hai hộp `(x1, y1, x2, y2)`.
  static double computeIoU(
    double ax1,
    double ay1,
    double ax2,
    double ay2,
    double bx1,
    double by1,
    double bx2,
    double by2,
  ) {
    final interX1 = math.max(ax1, bx1);
    final interY1 = math.max(ay1, by1);
    final interX2 = math.min(ax2, bx2);
    final interY2 = math.min(ay2, by2);

    final interW = math.max(0.0, interX2 - interX1);
    final interH = math.max(0.0, interY2 - interY1);
    final interArea = interW * interH;
    if (interArea <= 0) return 0.0;

    final areaA = math.max(0.0, ax2 - ax1) * math.max(0.0, ay2 - ay1);
    final areaB = math.max(0.0, bx2 - bx1) * math.max(0.0, by2 - by1);
    final unionArea = areaA + areaB - interArea;
    if (unionArea <= 0) return 0.0;
    return interArea / unionArea;
  }

  /// Chạy Non-Maximum Suppression cho danh sách ứng viên (dùng chung cho từng lớp và toàn cục).
  static List<_BoxCandidate> _runNms(
    List<_BoxCandidate> boxes,
    double iouThreshold, {
    required bool suppressAtEqual,
  }) {
    if (boxes.length <= 1) return List<_BoxCandidate>.from(boxes);
    final sorted = List<_BoxCandidate>.from(boxes)
      ..sort((a, b) => b.confidence.compareTo(a.confidence));

    final kept = <_BoxCandidate>[];
    final suppressed = List<bool>.filled(sorted.length, false);

    for (var i = 0; i < sorted.length; i++) {
      if (suppressed[i]) continue;
      final current = sorted[i];
      kept.add(current);

      for (var j = i + 1; j < sorted.length; j++) {
        if (suppressed[j]) continue;
        final other = sorted[j];
        final iou = computeIoU(
          current.x1,
          current.y1,
          current.x2,
          current.y2,
          other.x1,
          other.y1,
          other.x2,
          other.y2,
        );
        final shouldSuppress =
            suppressAtEqual ? iou >= iouThreshold : iou > iouThreshold;
        if (shouldSuppress) {
          suppressed[j] = true;
        }
      }
    }
    return kept;
  }
}

/// Điểm vào của worker isolate sở hữu [Interpreter] để tiền xử lý, suy luận và hậu xử lý
/// hoàn toàn ngoài UI thread.
void _tfliteWorkerEntryPoint(SendPort mainSendPort) {
  final workerReceivePort = ReceivePort();
  mainSendPort.send(workerReceivePort.sendPort);

  Interpreter? interpreter;
  Float32List? reusableInputBuffer;

  /// Chạy suy luận trên tensor đầu vào đã tiền xử lý và gửi kết quả về main isolate.
  void runInferenceAndReply({
    required Interpreter activeInterpreter,
    required int? reqId,
    required PreprocessedInput preprocessed,
    required double confThreshold,
    required double iouThreshold,
    required double classAgnosticIouThreshold,
  }) {
    final inTensor = activeInterpreter.getInputTensor(0);
    final outTensor = activeInterpreter.getOutputTensor(0);

    // Chép trực tiếp buffer Float32 NCHW vào bộ nhớ tensor đầu vào.
    inTensor.data = preprocessed.tensor.buffer.asUint8List();

    final stopwatch = Stopwatch()..start();
    activeInterpreter.invoke();
    stopwatch.stop();

    // Sao chép byte đầu ra để đảm bảo căn lề 4-byte cho Float32List.
    final outBytes = Uint8List.fromList(outTensor.data);
    final outFloat32 = outBytes.buffer.asFloat32List();

    final decoded = TfliteDetector.decodeOutputTensor(
      outFloat32,
      meta: preprocessed.meta,
      confidenceThreshold: confThreshold,
      iouThreshold: iouThreshold,
      classAgnosticIouThreshold: classAgnosticIouThreshold,
    );

    mainSendPort.send({
      'id': reqId,
      'ok': true,
      'inferenceMs': stopwatch.elapsedMilliseconds,
      'coordStats': decoded.stats.toString(),
      'hasOutOfRangeCoords': decoded.stats.hasOutOfRangeCoords,
      'detections': decoded.detections
          .map(
            (d) => {
              'classIndex': d.classIndex,
              'confidence': d.confidence,
              'x': d.x,
              'y': d.y,
              'w': d.w,
              'h': d.h,
            },
          )
          .toList(),
    });
  }

  workerReceivePort.listen((dynamic message) {
    if (message is! Map<String, dynamic>) return;
    final reqId = message['id'] as int?;
    final cmd = message['cmd'] as String?;

    try {
      if (cmd == 'init') {
        final transferable = message['modelBytes'] as TransferableTypedData;
        final modelBytes = transferable.materialize().asUint8List();

        final options = InterpreterOptions()..threads = 4;
        interpreter = Interpreter.fromBuffer(modelBytes, options: options);
        reusableInputBuffer = Float32List(
          3 * AppConstants.modelInputSize * AppConstants.modelInputSize,
        );

        final inTensor = interpreter!.getInputTensor(0);
        final outTensor = interpreter!.getOutputTensor(0);

        mainSendPort.send({
          'id': reqId,
          'ok': true,
          'inputShape': inTensor.shape,
          'inputType': inTensor.type.toString(),
          'outputShape': outTensor.shape,
          'outputType': outTensor.type.toString(),
        });
      } else if (cmd == 'detectFile') {
        final activeInterpreter = interpreter;
        if (activeInterpreter == null) {
          throw StateError('Interpreter chưa được khởi tạo trong worker.');
        }

        final imagePath = message['imagePath'] as String;
        final confThreshold = (message['confidenceThreshold'] as num).toDouble();
        final iouThreshold = (message['iouThreshold'] as num).toDouble();
        final classAgnosticIouThreshold =
            (message['classAgnosticIouThreshold'] as num?)?.toDouble() ??
            AppConstants.classAgnosticNmsIouThreshold;

        final bytes = File(imagePath).readAsBytesSync();
        if (bytes.isEmpty) {
          throw const FormatException('File ảnh rỗng hoặc không hợp lệ');
        }
        final decodedImage = img.decodeImage(bytes);
        if (decodedImage == null) {
          throw const FormatException('Không giải mã được định dạng ảnh');
        }

        final preprocessed = TfliteDetector.preprocessImage(decodedImage);
        runInferenceAndReply(
          activeInterpreter: activeInterpreter,
          reqId: reqId,
          preprocessed: preprocessed,
          confThreshold: confThreshold,
          iouThreshold: iouThreshold,
          classAgnosticIouThreshold: classAgnosticIouThreshold,
        );
      } else if (cmd == 'detectYuv420') {
        final activeInterpreter = interpreter;
        if (activeInterpreter == null) {
          throw StateError('Interpreter chưa được khởi tạo trong worker.');
        }

        final yBytes = (message['yBytes'] as TransferableTypedData)
            .materialize()
            .asUint8List();
        final uBytes = (message['uBytes'] as TransferableTypedData)
            .materialize()
            .asUint8List();
        final vTransferable = message['vBytes'] as TransferableTypedData?;
        final isInterleavedTwoPlane =
            message['isInterleavedUvTwoPlane'] as bool? ?? false;
        final vBytes = vTransferable != null
            ? vTransferable.materialize().asUint8List()
            : uBytes;

        final width = message['width'] as int;
        final height = message['height'] as int;
        final sensorOrientation = message['sensorOrientation'] as int? ?? 0;
        final yRowStride = message['yRowStride'] as int;
        final yPixelStride = message['yPixelStride'] as int? ?? 1;
        final uRowStride = message['uRowStride'] as int;
        final uPixelStride = message['uPixelStride'] as int? ?? 1;
        final vRowStride = message['vRowStride'] as int;
        final vPixelStride = message['vPixelStride'] as int? ?? 1;
        final confThreshold = (message['confidenceThreshold'] as num).toDouble();
        final iouThreshold = (message['iouThreshold'] as num).toDouble();
        final classAgnosticIouThreshold =
            (message['classAgnosticIouThreshold'] as num?)?.toDouble() ??
            AppConstants.classAgnosticNmsIouThreshold;

        final preprocessed = TfliteDetector.preprocessYuv420(
          yBytes: yBytes,
          uBytes: uBytes,
          vBytes: vBytes,
          width: width,
          height: height,
          yRowStride: yRowStride,
          yPixelStride: yPixelStride,
          uRowStride: uRowStride,
          uPixelStride: isInterleavedTwoPlane ? 2 : uPixelStride,
          vRowStride: vRowStride,
          vPixelStride: isInterleavedTwoPlane ? 2 : vPixelStride,
          uOffset: 0,
          vOffset: isInterleavedTwoPlane ? 1 : 0,
          sensorOrientation: sensorOrientation,
          reuseBuffer: reusableInputBuffer,
        );

        runInferenceAndReply(
          activeInterpreter: activeInterpreter,
          reqId: reqId,
          preprocessed: preprocessed,
          confThreshold: confThreshold,
          iouThreshold: iouThreshold,
          classAgnosticIouThreshold: classAgnosticIouThreshold,
        );
      } else if (cmd == 'dispose') {
        interpreter?.close();
        interpreter = null;
        reusableInputBuffer = null;
        mainSendPort.send({'id': reqId, 'ok': true});
        workerReceivePort.close();
      }
    } on FormatException catch (e) {
      mainSendPort.send({
        'id': reqId,
        'ok': false,
        'errorType': 'FormatException',
        'error': e.message,
      });
    } catch (e, st) {
      mainSendPort.send({
        'id': reqId,
        'ok': false,
        'errorType': e.runtimeType.toString(),
        'error': '$e\n$st',
      });
    }
  });
}
