import 'dart:io';
import 'dart:typed_data';

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

class CropImages extends StatefulWidget {
  final Uint8List file;
  final void Function(String imagePath)? onImageCropped;

  const CropImages({super.key, required this.file, this.onImageCropped});

  @override
  State<CropImages> createState() => _CropImagesState();
}

class _CropImagesState extends State<CropImages> {
  final _cropController = CropController();
  bool _isCropping = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Take a selfie')),
      body: Stack(
        children: [
          Crop(
            image: widget.file,
            // crop_your_image 2.x replaced `initialAreaBuilder` with
            // `initialRectBuilder`, which takes the image's rect as well as
            // the viewport's. The inset below is in viewport coordinates, as
            // it was before, so `imageRect` is unused.
            initialRectBuilder: InitialRectBuilder.withBuilder(
              (viewportRect, imageRect) => Rect.fromLTRB(
                viewportRect.left + 50,
                viewportRect.top + 150,
                viewportRect.right - 50,
                viewportRect.bottom - 150,
              ),
            ),
            controller: _cropController,
            onCropped: (result) async {
              // Capture navigator before async gaps to avoid using
              // a stale BuildContext after the widget may be unmounted.
              final navigator = Navigator.of(context);

              // 2.x reports failure as a value where 0.7 could only hand back
              // bytes. Worth handling rather than ignoring: the spinner below
              // is only ever cleared by leaving this screen, so a silent
              // failure would leave the button dead and the user stuck.
              if (result is! CropSuccess) {
                if (!mounted) return;
                setState(() => _isCropping = false);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('That crop did not work. Please try again.'),
                  ),
                );
                return;
              }

              final dir = await getApplicationDocumentsDirectory();
              final filePath = '${dir.path}/imagefedff.png';
              final savedFile =
                  await File(filePath).writeAsBytes(result.croppedImage);
              widget.onImageCropped?.call(savedFile.path);
              if (mounted) {
                // This screen and the picker beneath it, but only as far as
                // there is a stack to unwind: two unconditional pops assume
                // both are there, and take whatever else is underneath when
                // they are not.
                navigator.pop();
                if (navigator.canPop()) navigator.pop();
              }
            },
          ),
          const Positioned(
            left: 16,
            right: 16,
            bottom: 100,
            child: Text(
              'Kindly crop your face for a better experience — this helps us find the best results for you.',
              style: TextStyle(color: Colors.white),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: Colors.black,
        onPressed: _isCropping
            ? null
            : () {
                setState(() => _isCropping = true);
                _cropController.crop();
              },
        child: _isCropping
            ? const CircularProgressIndicator(color: Colors.white)
            : const Icon(Icons.crop),
      ),
    );
  }
}
