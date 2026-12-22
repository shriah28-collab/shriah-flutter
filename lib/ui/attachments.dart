import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;
import 'package:url_launcher/url_launcher.dart';

import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';

class PickedFile {
  final String name;
  final Uint8List bytes;
  PickedFile(this.name, this.bytes);
  String get ext => name.contains('.') ? name.split('.').last.toLowerCase() : 'bin';
  String get contentType => ext == 'pdf' ? 'application/pdf' : (ext == 'png' ? 'image/png' : (ext == 'webp' ? 'image/webp' : 'image/jpeg'));
}

/// Image from camera/gallery (compressed like prepareUpload) or a PDF.
Future<PickedFile?> pickAttachment(BuildContext context, {bool allowPdf = true}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.photo_camera_outlined), title: Text(tr('Camera')), onTap: () => Navigator.pop(c, 'camera')),
        ListTile(leading: const Icon(Icons.photo_library_outlined), title: Text(tr('Gallery')), onTap: () => Navigator.pop(c, 'gallery')),
        if (allowPdf) ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: Text(tr('PDF file')), onTap: () => Navigator.pop(c, 'pdf')),
      ]),
    ),
  );
  return choice == null ? null : pickAttachmentFrom(choice);
}

/// [choice]: camera, gallery or pdf.
Future<PickedFile?> pickAttachmentFrom(String choice) async {
  if (choice == 'pdf') {
    final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf'], withData: true);
    final f = r?.files.single;
    if (f == null) return null;
    final bytes = f.bytes ?? (f.path != null ? await File(f.path!).readAsBytes() : null);
    return bytes == null ? null : PickedFile(f.name, bytes);
  }
  final x = await ImagePicker().pickImage(
    source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
    maxWidth: 1600,
    maxHeight: 1600,
    imageQuality: 75,
  );
  if (x == null) return null;
  return PickedFile(x.name.isEmpty ? 'photo.jpg' : x.name, await x.readAsBytes());
}

/// Uploads to the attachments bucket under `<uid>/<folder>/<ts>.<ext>`, returns the public-style URL
/// the web app stores (readers sign it).
Future<String> uploadAttachment(PickedFile f, String folder, {String bucket = attachmentsBucket}) async {
  final uid = AppSession.instance.user!.id;
  final path = '$uid/$folder/${DateTime.now().millisecondsSinceEpoch}.${f.ext}';
  await db.storage.from(bucket).uploadBinary(path, f.bytes, fileOptions: FileOptions(contentType: f.contentType));
  return db.storage.from(bucket).getPublicUrl(path);
}

class AttachmentView extends StatelessWidget {
  final String? stored;
  final String bucket;
  const AttachmentView(this.stored, {super.key, this.bucket = attachmentsBucket});
  @override
  Widget build(BuildContext context) {
    if (stored == null || stored!.isEmpty) return const SizedBox.shrink();
    return FutureBuilder<String?>(
      future: signedAttachmentUrl(stored, bucket: bucket),
      builder: (c, s) {
        final url = s.data;
        if (url == null) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(tr('Attachment'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
            TextButton.icon(
              onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text(tr('Open')),
            ),
          ]),
          if (isImageUrl(url))
            GestureDetector(
              onTap: () => showDialog(
                context: context,
                builder: (d) => Dialog.fullscreen(
                  backgroundColor: Colors.black,
                  child: Stack(children: [
                    Center(child: InteractiveViewer(child: Image.network(url))),
                    Positioned(top: 8, right: 8, child: IconButton(color: Colors.white, icon: const Icon(Icons.close), onPressed: () => Navigator.pop(d))),
                  ]),
                ),
              ),
              child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network(url, height: 220, fit: BoxFit.contain)),
            ),
        ]);
      },
    );
  }
}
