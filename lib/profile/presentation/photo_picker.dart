import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/app_error.dart';
import '../../core/widgets/design_widgets.dart';
import '../../core/widgets/inline_message.dart';
import '../../core/widgets/primary_button.dart';
import '../../core/widgets/secondary_button.dart';
import '../../auth/application/auth_controller.dart';
import '../data/photo_diagnostics.dart';
import 'photo_session_guard.dart';

final chooseProfilePhotoProvider =
    Provider<Future<Uint8List?> Function(BuildContext)>(
      (ref) => chooseProfilePhoto,
    );

/// Gallery -> user-controlled square crop -> 512px JPEG, with no EXIF metadata.
Future<Uint8List?> chooseProfilePhoto(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final ownerId = container.read(authControllerProvider).profile?.id;
  if (ownerId == null) return null;
  final picker = ImagePicker();
  XFile? file;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    final lost = await picker.retrieveLostData();
    file = lost.files?.firstOrNull;
    if (lost.exception != null) {
      throw const AppException(
        'The photo could not be recovered. Please choose it again.',
      );
    }
  }
  file ??= await photoStep(
    'pick',
    () => picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 2048,
      maxHeight: 2048,
      imageQuality: 95,
      requestFullMetadata: false,
    ),
  );
  if (file == null) return null;
  final selected = file;
  if (await photoStep('read_bytes', selected.length) > 15 * 1024 * 1024) {
    throw const AppException('Choose a smaller photo (under 15MB).');
  }
  final source = await photoStep('read_bytes', selected.readAsBytes);
  final bytes = await photoStep(
    'resize',
    () => compute(prepareCropImage, source),
  );
  if (!context.mounted) return null;
  return showAppBottomSheet<Uint8List>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => PhotoSessionGuard(
      ownerId: ownerId,
      child: _SquareCrop(bytes: bytes),
    ),
  );
}

Uint8List prepareCropImage(Uint8List bytes) {
  final decoded = _decodePhoto(bytes);
  if (decoded == null) {
    throw const AppException('Choose a JPEG or PNG photo.');
  }
  final oriented = img.bakeOrientation(decoded);
  final smaller = oriented.width > 2048 || oriented.height > 2048
      ? img.copyResize(
          oriented,
          width: oriented.width >= oriented.height ? 2048 : null,
          height: oriented.height > oriented.width ? 2048 : null,
        )
      : oriented;
  return img.encodeJpg(smaller, quality: 95);
}

Uint8List encodeProfilePhoto(Uint8List bytes) {
  final decoded = _decodePhoto(bytes);
  if (decoded == null) throw const AppException('Choose a JPEG or PNG photo.');
  final oriented = img.bakeOrientation(decoded);
  final side = oriented.width < oriented.height
      ? oriented.width
      : oriented.height;
  final square = img.copyCrop(
    oriented,
    x: (oriented.width - side) ~/ 2,
    y: (oriented.height - side) ~/ 2,
    width: side,
    height: side,
  );
  final resized = img.copyResize(square, width: 512, height: 512);
  // A fresh image discards EXIF, GPS and other metadata from the source photo.
  final clean = img.Image(width: 512, height: 512, numChannels: 3);
  img.compositeImage(clean, resized);
  for (final quality in [90, 80, 65, 50, 35]) {
    final jpeg = img.encodeJpg(clean, quality: quality);
    if (jpeg.length < 300 * 1024) return jpeg;
  }
  throw const AppException(
    'This photo could not be reduced under 300KB. Please choose another.',
  );
}

img.Image? _decodePhoto(Uint8List bytes) {
  try {
    return img.decodeImage(bytes);
  } catch (_) {
    // Corrupt/unsupported files are a photo error, not a network failure.
    throw const AppException('Choose a valid JPEG or PNG photo.');
  }
}

class _SquareCrop extends StatefulWidget {
  const _SquareCrop({required this.bytes});
  final Uint8List bytes;
  @override
  State<_SquareCrop> createState() => _SquareCropState();
}

class _SquareCropState extends State<_SquareCrop> {
  final _controller = CropController();
  bool _ready = false, _busy = false;
  String? _error;

  Future<void> _cropped(CropResult result) async {
    try {
      if (result is! CropSuccess) {
        throw const AppException(
          'Could not crop this photo. Choose a JPEG or PNG photo.',
        );
      }
      final jpeg = await photoStep(
        'encode',
        () => compute(encodeProfilePhoto, result.croppedImage),
      );
      if (mounted) Navigator.pop(context, jpeg);
    } catch (error) {
      if (mounted) {
        // Reporting is best effort and must not delay the retry controls.
        ProviderScope.containerOf(
          context,
          listen: false,
        ).read(photoDiagnosticsProvider).record(error, 'crop');
        setState(() {
          _busy = false;
          _error = photoUploadMessage;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .8,
      child: Padding(
        padding: AppTheme.screenPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Crop profile photo',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              'Move the square to frame your photo.',
              style: AppTheme.requestMetadata,
            ),
            const SizedBox(height: 16),
            Expanded(
              child: AbsorbPointer(
                absorbing: _busy,
                child: Crop(
                  image: widget.bytes,
                  controller: _controller,
                  aspectRatio: 1,
                  baseColor: AppTheme.canvas,
                  maskColor: AppTheme.photoCropMask,
                  cornerDotBuilder: (size, edge) =>
                      const DotControl(color: AppTheme.canvas),
                  progressIndicator: const Center(
                    child: CircularProgressIndicator(),
                  ),
                  onStatusChanged: (status) {
                    if (mounted) {
                      setState(() => _ready = status == CropStatus.ready);
                    }
                  },
                  onCropped: _cropped,
                ),
              ),
            ),
            if (_error != null) InlineMessage(_error!, isError: true),
            const SizedBox(height: 16),
            PrimaryButton(
              label: _busy ? 'Preparing photo...' : 'Use photo',
              isLoading: _busy,
              onPressed: !_ready || _busy
                  ? null
                  : () {
                      setState(() => _busy = true);
                      _controller.crop();
                    },
            ),
            SecondaryButton(
              label: 'Cancel',
              onPressed: _busy ? null : () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    ),
  );
}
