import 'package:image_picker/image_picker.dart';

Future<XFile?> ambilKamera() => ImagePicker().pickImage(
  source: ImageSource.camera,
  preferredCameraDevice: CameraDevice.rear,
  maxWidth: 1280,
  imageQuality: 75,
);
