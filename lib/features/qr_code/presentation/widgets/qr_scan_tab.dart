import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loci/core/constants/app_text_style.dart';
import 'package:loci/core/theme/theme_extention.dart';
import 'package:loci/features/checkin/presentation/widgets/camera_permission_view.dart';
import 'package:loci/features/checkin/presentation/widgets/scanner_overlay.dart';
import 'package:loci/core/utils/show_snackbar.dart';
import 'package:loci/features/qr_code/presentation/controllers/my_qr_code_controller.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

enum _CameraPermission { checking, granted, denied, permanentlyDenied }

/// Starts the camera after mount and stops on dispose — avoids racing `start()`.
class _QrCameraPreview extends StatefulWidget {
  const _QrCameraPreview({required this.controller, required this.onDetect});

  final MobileScannerController controller;
  final void Function(String code) onDetect;

  @override
  State<_QrCameraPreview> createState() => _QrCameraPreviewState();
}

class _QrCameraPreviewState extends State<_QrCameraPreview> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startCamera());
  }

  Future<void> _startCamera() async {
    if (!mounted || widget.controller.value.isRunning) return;

    try {
      await widget.controller.start();
    } on MobileScannerException catch (e) {
      if (e.errorCode != MobileScannerErrorCode.controllerInitializing) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted || widget.controller.value.isRunning) return;
      await widget.controller.start();
    }
  }

  Future<void> _stopCamera() async {
    try {
      await widget.controller.stop();
    } on MobileScannerException {
      // Already stopped.
    }
  }

  @override
  void dispose() {
    _stopCamera();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MobileScanner(
      controller: widget.controller,
      onDetect: (capture) {
        final code = capture.barcodes.firstOrNull?.rawValue ?? '';
        widget.onDetect(code);
      },
    );
  }
}

class QrScanTab extends StatefulWidget {
  const QrScanTab({
    super.key,
    required this.controller,
    required this.scannerController,
    required this.isActive,
  });

  final MyQrCodeController controller;
  final MobileScannerController scannerController;
  final bool isActive;

  @override
  State<QrScanTab> createState() => _QrScanTabState();
}

class _QrScanTabState extends State<QrScanTab> with WidgetsBindingObserver {
  final Rx<_CameraPermission> _cameraPermission =
      _CameraPermission.checking.obs;
  final RxBool _torchOn = false.obs;
  final RxBool _isProcessingScan = false.obs;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _requestCameraPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.isActive) return;
    if (state == AppLifecycleState.resumed) {
      _refreshCameraPermission();
    }
  }

  Future<void> _requestCameraPermission() async {
    _cameraPermission.value = _CameraPermission.checking;
    var status = await Permission.camera.status;
    if (!status.isGranted &&
        !status.isPermanentlyDenied &&
        !status.isRestricted) {
      status = await Permission.camera.request();
    }
    _applyPermission(status);
  }

  Future<void> _refreshCameraPermission() async {
    _applyPermission(await Permission.camera.status);
  }

  void _applyPermission(PermissionStatus status) {
    if (status.isGranted || status.isLimited) {
      _cameraPermission.value = _CameraPermission.granted;
      return;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      _cameraPermission.value = _CameraPermission.permanentlyDenied;
      return;
    }
    _cameraPermission.value = _CameraPermission.denied;
  }

  Future<void> _restartCamera() async {
    if (!mounted || !widget.isActive) return;
    if (_cameraPermission.value != _CameraPermission.granted) return;
    try {
      if (!widget.scannerController.value.isRunning) {
        await widget.scannerController.start();
      }
    } on MobileScannerException catch (e) {
      if (e.errorCode != MobileScannerErrorCode.controllerInitializing) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (mounted &&
          widget.isActive &&
          !widget.scannerController.value.isRunning) {
        await widget.scannerController.start();
      }
    }
  }

  Future<void> _onQrDetected(String code, {bool fromPhoto = false}) async {
    if (code.isEmpty ||
        _isProcessingScan.value ||
        widget.controller.isConnecting ||
        !widget.isActive) {
      return;
    }

    _isProcessingScan.value = true;
    try {
      if (!fromPhoto) await widget.scannerController.stop();
      final result = await widget.controller.connectViaQr(code);
      if (!mounted || !widget.isActive) return;

      if (result != null && result.isAlreadyConnected) {
        await Future<void>.delayed(const Duration(milliseconds: 900));
        await _restartCamera();
      } else if (result == null) {
        await _restartCamera();
      } else {
        // Success closes the scanner. If the screen is still showing after
        // that (nothing to go back to), turn the camera back on instead of
        // leaving a black square.
        await Future<void>.delayed(const Duration(milliseconds: 800));
        await _restartCamera();
      }
    } on MobileScannerException {
      // Ignore stop/start races while processing a scan.
    } finally {
      _isProcessingScan.value = false;
    }
  }

  /// Reads a QR from a saved picture — e.g. the card another member saved
  /// with "Download" and sent over. Works without the camera.
  Future<void> _scanFromPhoto() async {
    if (_isProcessingScan.value || widget.controller.isConnecting) return;
    final XFile? picked;
    try {
      picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    } catch (_) {
      SnackbarService.error('Could not open your photos');
      return;
    }
    if (picked == null || !mounted) return;

    _isProcessingScan.value = true;
    String code = '';
    try {
      final capture = await widget.scannerController.analyzeImage(
        picked.path,
        formats: const [BarcodeFormat.qrCode],
      );
      code = capture?.barcodes.firstOrNull?.rawValue?.trim() ?? '';
    } on UnsupportedError {
      // mobile_scanner cannot read image files on the iOS Simulator.
      _isProcessingScan.value = false;
      SnackbarService.error("This device can't read QR codes from photos");
      return;
    } catch (e) {
      debugPrint('QR photo scan failed: $e');
      code = '';
    } finally {
      _isProcessingScan.value = false;
    }
    if (!mounted) return;
    if (code.isEmpty) {
      SnackbarService.error('No QR code found in that photo');
      return;
    }
    await _onQrDetected(code, fromPhoto: true);
  }

  /// Debug builds only: type or paste a code instead of scanning one.
  Future<void> _scanFromTypedCode() async {
    final input = TextEditingController();
    final code = await Get.dialog<String>(
      AlertDialog(
        title: const Text('Enter a QR code (debug)'),
        content: TextField(
          key: const Key('qr_debug_code_field'),
          controller: input,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
        ),
        actions: [
          TextButton(onPressed: Get.back, child: const Text('Cancel')),
          TextButton(
            onPressed: () => Get.back(result: input.text.trim()),
            child: const Text('Scan'),
          ),
        ],
      ),
    );
    // Not disposed here: the dialog's field still uses it while it animates
    // out. It is garbage once the dialog is gone.
    if (!mounted || code == null || code.isEmpty) return;
    await _onQrDetected(code, fromPhoto: true);
  }

  Future<void> _toggleTorch() async {
    await widget.scannerController.toggleTorch();
    _torchOn.value = !_torchOn.value;
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      switch (_cameraPermission.value) {
        case _CameraPermission.checking:
          return const Center(child: CircularProgressIndicator());
        case _CameraPermission.denied:
        case _CameraPermission.permanentlyDenied:
          final permissionView = CameraPermissionView(
            permanentlyDenied:
                _cameraPermission.value == _CameraPermission.permanentlyDenied,
            onAllow: _requestCameraPermission,
            onOpenSettings: openAppSettings,
            title: 'Camera access needed',
            description:
                _cameraPermission.value == _CameraPermission.permanentlyDenied
                ? 'Enable camera access in Settings to scan connection QR codes.'
                : 'We need your camera to scan another member\'s QR code.',
          );
          // A saved QR picture can still be read without the camera.
          return Column(
            children: [
              Expanded(child: permissionView),
              _scanFromPhotoButton(context.colorScheme),
              const SizedBox(height: 24),
            ],
          );
        case _CameraPermission.granted:
          return _buildScanner(context);
      }
    });
  }

  Widget _buildScanner(BuildContext context) {
    final colorScheme = context.colorScheme;
    final side = (MediaQuery.sizeOf(context).width - 72).clamp(220.0, 300.0);
    final showCamera = widget.isActive;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'Scan to connect',
            style: AppTextStyle.textLg(
              color: colorScheme.onSurface,
              weight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Point your camera at a member\'s or community\'s QR code',
            textAlign: TextAlign.center,
            style: AppTextStyle.textSm(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 28),
          SizedBox(
            width: side,
            height: side,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (showCamera)
                    _QrCameraPreview(
                      controller: widget.scannerController,
                      onDetect: _onQrDetected,
                    )
                  else
                    ColoredBox(color: colorScheme.surfaceContainerHighest),
                  if (showCamera)
                    Container(color: Colors.black.withValues(alpha: 0.15)),
                  if (showCamera) const ScannerOverlay(),
                  Obx(() {
                    final busy =
                        widget.controller.isConnecting ||
                        _isProcessingScan.value;
                    if (!busy) return const SizedBox.shrink();
                    return Container(
                      color: Colors.black54,
                      child: const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          _scanFromPhotoButton(colorScheme),
          if (showCamera)
            Obx(
              () => TextButton.icon(
                onPressed: _toggleTorch,
                icon: Icon(
                  _torchOn.value ? Icons.flashlight_on : Icons.flashlight_off,
                  size: 20,
                ),
                label: Text(
                  _torchOn.value ? 'Turn off flashlight' : 'Turn on flashlight',
                  style: AppTextStyle.textSm(color: colorScheme.primary),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _scanFromPhotoButton(ColorScheme colorScheme) {
    return Obx(
      () => TextButton.icon(
        key: const Key('qr_scan_from_photo'),
        onPressed: widget.controller.isConnecting || _isProcessingScan.value
            ? null
            : _scanFromPhoto,
        // Debug builds only: type a code. Simulators have no camera and
        // cannot read photos, so this is how QA reaches the post-scan flow.
        onLongPress: kDebugMode ? _scanFromTypedCode : null,
        icon: const Icon(Icons.photo_library_outlined, size: 20),
        label: Text(
          'Scan from photo',
          style: AppTextStyle.textSm(color: colorScheme.primary),
        ),
      ),
    );
  }
}
