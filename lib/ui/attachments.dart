import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;
import 'package:url_launcher/url_launcher.dart';

import 'lucide.dart';
import '../core/i18n.dart';
import '../core/rules.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/image_store.dart';
import 'widgets.dart';

class PickedFile {
  final String name;
  final Uint8List bytes;
  PickedFile(this.name, this.bytes);
  String get ext => name.contains('.') ? name.split('.').last.toLowerCase() : 'bin';
  String get contentType => ext == 'pdf' ? 'application/pdf' : (ext == 'png' ? 'image/png' : (ext == 'webp' ? 'image/webp' : 'image/jpeg'));
}

/// Image from camera/gallery (compressed like prepareUpload) or a PDF.
Future<PickedFile?> pickAttachment(BuildContext context, {bool allowPdf = true}) async {
  final choice = await pickOne(context, [
    ('camera', Lucide.camera, 'Camera'),
    ('gallery', Lucide.images, 'Gallery'),
    if (allowPdf) ('pdf', Lucide.fileText, 'PDF file'),
  ]);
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
  final url = db.storage.from(bucket).getPublicUrl(path);
  if (f.ext != 'pdf') await ImageStore.remember(url, f.bytes); // shows at once, also offline (before it reaches the server)
  return url;
}

class AttachmentView extends StatefulWidget {
  final String? stored;
  final String bucket;
  const AttachmentView(this.stored, {super.key, this.bucket = attachmentsBucket});
  @override
  State<AttachmentView> createState() => _AttachmentViewState();
}

class _AttachmentViewState extends State<AttachmentView> {
  String? get stored => widget.stored;
  String get bucket => widget.bucket;
  late Future<String?> url = signedAttachmentUrl(stored, bucket: bucket);

  void _again() => setState(() {
        url = signedAttachmentUrl(stored, bucket: bucket);
      });

  @override
  void didUpdateWidget(AttachmentView old) {
    super.didUpdateWidget(old);
    if (old.stored != stored) url = signedAttachmentUrl(stored, bucket: bucket);
  }

  @override
  Widget build(BuildContext context) {
    if (stored == null || stored!.isEmpty) return const SizedBox.shrink();
    return FutureBuilder<String?>(
      future: url,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) return const SizedBox(height: 60, child: Loading());
        final url = s.data;
        if (url == null) return PictureFailed(_again);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(tr('Attachment'), style: TextStyle(fontSize: 12, color: AppColors.muted))),
            TextButton.icon(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 4)),
              onPressed: () => isImageUrl(url) ? _full(context, url) : launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
              icon: Icon(isImageUrl(url) ? Lucide.maximize2 : Lucide.externalLink, size: 13),
              label: Text(tr(isImageUrl(url) ? 'Fullscreen' : 'Open attachment'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
            ),
          ]),
          if (isImageUrl(url))
            GestureDetector(
              onTap: () => _full(context, url),
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image(image: StoredImage(url), height: 240, fit: BoxFit.contain, errorBuilder: (_, __, ___) => PictureFailed(_again))),
            ),
        ]);
      },
    );
  }

  void _full(BuildContext context, String url) => showDialog<void>(
        context: context,
        builder: (d) => Dialog.fullscreen(
          backgroundColor: Colors.black,
          child: Stack(children: [
            Center(child: InteractiveViewer(child: Image(image: StoredImage(url)))),
            Positioned(
              right: 4,
              child: SafeArea(
                child: Row(children: [
                  IconButton(
                      color: Colors.white,
                      tooltip: tr('Open'),
                      icon: const Icon(Lucide.externalLink, size: 20),
                      onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)),
                  IconButton(color: Colors.white, tooltip: tr('Close'), icon: const Icon(Lucide.x), onPressed: () => Navigator.pop(d)),
                ]),
              ),
            ),
          ]),
        ),
      );
}

/// Thin box with a paper clip to add a file; shows the file already saved with an ✕.
class PickFileRow extends StatelessWidget {
  final PickedFile? file;
  final bool hasOld, allowPdf;
  final ValueChanged<PickedFile> onPick;
  final VoidCallback? onRemoveOld;
  const PickFileRow({super.key, required this.file, required this.hasOld, required this.onPick, this.onRemoveOld, this.allowPdf = true});
  @override
  Widget build(BuildContext context) {
    Widget box(Widget child, {VoidCallback? onTap}) => InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            height: 42,
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
            child: child,
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (hasOld && file == null)
        box(Row(children: [
          Expanded(child: Text(tr('Existing attachment'), style: const TextStyle(fontSize: 13))),
          if (onRemoveOld != null)
            InkWell(onTap: onRemoveOld, child: Padding(padding: const EdgeInsets.all(6), child: Icon(Lucide.x, size: 15, color: AppColors.muted))),
        ])),
      box(
        Row(children: [
          Icon(Lucide.paperclip, size: 15, color: AppColors.muted),
          const SizedBox(width: 8),
          Expanded(
              child: Text(file?.name ?? tr('Choose file'),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: file == null ? AppColors.muted : null))),
        ]),
        onTap: () async {
          final f = await pickAttachment(context, allowPdf: allowPdf);
          if (f != null) onPick(f);
        },
      ),
    ]);
  }
}

/// A picture or file that could not be loaded: said, with a way to try again.
class PictureFailed extends StatelessWidget {
  final VoidCallback onRetry;
  const PictureFailed(this.onRetry, {super.key});
  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(Lucide.imageOff, size: 18, color: AppColors.muted),
        const SizedBox(width: 8),
        Expanded(child: Text(tr('The attachment did not load.'), style: TextStyle(fontSize: 13, color: AppColors.muted))),
        TextButton(onPressed: onRetry, child: Text(tr('Retry'))),
      ]);
}
