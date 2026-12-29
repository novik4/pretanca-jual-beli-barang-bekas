import 'dart:async';
import 'dart:html' as html;
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

Future<XFile?> ambilKamera() async {
  final mediaDevices = html.window.navigator.mediaDevices;
  if (mediaDevices == null) return null;

  late final html.MediaStream stream;
  try {
    stream = await mediaDevices.getUserMedia({
      'video': {'facingMode': 'environment'},
      'audio': false,
    });
  } catch (_) {
    return null;
  }
  final video = html.VideoElement()
    ..autoplay = true
    ..muted = true
    ..setAttribute('playsinline', 'true');
  video.srcObject = stream;

  final overlay = html.DivElement()
    ..style.position = 'fixed'
    ..style.zIndex = '100000'
    ..style.top = '0'
    ..style.right = '0'
    ..style.bottom = '0'
    ..style.left = '0'
    ..style.background = 'rgba(0, 0, 0, 0.92)'
    ..style.display = 'flex'
    ..style.flexDirection = 'column'
    ..style.alignItems = 'center'
    ..style.justifyContent = 'center';

  video.style
    ..width = 'min(92vw, 430px)'
    ..maxHeight = '70vh'
    ..objectFit = 'cover'
    ..borderRadius = '16px';

  final actions = html.DivElement()
    ..style.marginTop = '16px'
    ..style.display = 'flex'
    ..style.gap = '12px';

  final ambil = html.ButtonElement()
    ..text = 'Ambil Foto'
    ..style.padding = '12px 20px'
    ..style.border = '0'
    ..style.borderRadius = '12px'
    ..style.background = '#4A1B3A'
    ..style.color = 'white';
  final batal = html.ButtonElement()
    ..text = 'Batal'
    ..style.padding = '12px 20px'
    ..style.border = '0'
    ..style.borderRadius = '12px'
    ..style.background = '#FFBBCC';

  actions.children.addAll([batal, ambil]);
  overlay.children.addAll([video, actions]);
  html.document.body?.children.add(overlay);

  await video.onLoadedMetadata.first;
  await video.play();

  final completer = Completer<XFile?>();

  batal.onClick.listen((_) {
    for (final track in stream.getTracks()) {
      track.stop();
    }
    overlay.remove();
    completer.complete(null);
  });

  ambil.onClick.listen((_) async {
    final width = video.videoWidth == 0 ? 1280 : video.videoWidth;
    final height = video.videoHeight == 0 ? 720 : video.videoHeight;
    final canvas = html.CanvasElement(width: width, height: height);
    canvas.context2D.drawImage(video, 0, 0);
    final blob = await canvas.toBlob('image/jpeg', 0.75);
    final reader = html.FileReader();
    reader.readAsArrayBuffer(blob);
    await reader.onLoad.first;
    final result = reader.result;
    final bytes = result is ByteBuffer
        ? Uint8List.view(result)
        : Uint8List.fromList(List<int>.from(result as List));

    for (final track in stream.getTracks()) {
      track.stop();
    }
    overlay.remove();
    completer.complete(
      XFile.fromData(
        bytes,
        name: 'kamera_${DateTime.now().millisecondsSinceEpoch}.jpg',
        mimeType: 'image/jpeg',
      ),
    );
  });

  return completer.future;
}
