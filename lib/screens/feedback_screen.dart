import 'package:material_ui/material_ui.dart';

import '../core/constants.dart';
import '../data/disease_repository.dart';
import '../data/scan_repository.dart';
import '../models/disease.dart';
import '../models/scan_record.dart';

/// Màn hình Báo sai: cho phép chọn bệnh thực tế (hoặc "Không rõ") và nhập ghi chú.
class FeedbackScreen extends StatefulWidget {
  final ScanRecord scanRecord;
  final DiseaseRepository diseaseRepository;
  final ScanRepository scanRepository;

  const FeedbackScreen({
    super.key,
    required this.scanRecord,
    required this.diseaseRepository,
    required this.scanRepository,
  });

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  final TextEditingController _noteController = TextEditingController();

  List<Disease> _diseases = const [];
  int? _selectedUserDiseaseId;
  bool _isLoadingDiseases = true;
  bool _isSubmitting = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadDiseases();
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _loadDiseases() async {
    try {
      final diseases = await widget.diseaseRepository.getAllDiseases();
      if (!mounted) return;
      setState(() {
        _diseases = diseases;
        _isLoadingDiseases = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Không tải được danh sách bệnh: $e';
        _isLoadingDiseases = false;
      });
    }
  }

  Future<void> _submitFeedback() async {
    if (_isSubmitting) return;
    final scanId = widget.scanRecord.id;
    if (scanId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Không xác định được mã lần quét để lưu phản hồi.'),
          backgroundColor: AppConstants.errorColor,
        ),
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      final primary = widget.scanRecord.primaryDetection;
      final predictedDiseaseId =
          primary?.diseaseId ?? primary?.disease?.id;

      await widget.scanRepository.saveFeedback(
        scanId: scanId,
        predictedDiseaseId: predictedDiseaseId,
        userDiseaseId: _selectedUserDiseaseId,
        note: _noteController.text,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(AppConstants.feedbackSuccessMessage),
          backgroundColor: AppConstants.primaryGreen,
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Không thể lưu phản hồi: $e'),
          backgroundColor: AppConstants.errorColor,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.scanRecord.primaryDetection;
    final predictedSummary = primary != null
        ? '${primary.displayName} (${primary.confidencePercent}%)'
        : AppConstants.noDetectionMessage;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Báo dự đoán sai'),
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      ),
      body: _isLoadingDiseases
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_loadError!, textAlign: TextAlign.center),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      elevation: 0,
                      color: AppConstants.lightGreenSurface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: AppConstants.primaryGreen.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Dự đoán hiện tại của hệ thống',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.black54,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              predictedSummary,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'Nhãn đúng thực tế',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int?>(
                      initialValue: _selectedUserDiseaseId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text(AppConstants.unknownDiseaseLabel),
                        ),
                        ..._diseases.map(
                          (disease) => DropdownMenuItem<int?>(
                            value: disease.id,
                            child: Text(disease.nameVi),
                          ),
                        ),
                      ],
                      onChanged: _isSubmitting
                          ? null
                          : (value) {
                              setState(() {
                                _selectedUserDiseaseId = value;
                              });
                            },
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'Ghi chú thêm',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _noteController,
                      enabled: !_isSubmitting,
                      maxLines: 4,
                      decoration: InputDecoration(
                        hintText:
                            'Ví dụ: lá có đốm trắng mặt dưới, bị chụp ngược sáng...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: _isSubmitting ? null : _submitFeedback,
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send_outlined),
                      label: Text(_isSubmitting ? 'Đang gửi...' : 'Gửi'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        textStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
