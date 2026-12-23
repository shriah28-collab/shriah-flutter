// Memo / invoice file of a Price Compare price: opens private files with a short-lived signed link.
import 'package:flutter/material.dart';

import 'lucide.dart';
import '../core/pc_memos.dart';
import '../core/theme.dart';
import 'attachments.dart';
import '../core/image_store.dart';

/// Runs [resolveMemo] once per value (a rebuild does not ask for a new link).
class _Resolved extends StatefulWidget {
  final String value;
  final Widget Function(String? url, bool loading) builder;
  const _Resolved(this.value, this.builder);
  @override
  State<_Resolved> createState() => _ResolvedState();
}

class _ResolvedState extends State<_Resolved> {
  late Future<String?> url = resolveMemo(widget.value);

  @override
  void didUpdateWidget(covariant _Resolved old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) url = resolveMemo(widget.value);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
        future: url,
        builder: (_, s) => widget.builder(s.data, s.connectionState != ConnectionState.done),
      );
}

class MemoThumb extends StatelessWidget {
  final String value;
  const MemoThumb(this.value, {super.key});
  @override
  Widget build(BuildContext context) {
    final icon = Icon(Lucide.image, size: 18, color: AppColors.muted);
    return _Resolved(value, (url, _) => url == null ? icon : Image(image: StoredImage(url), fit: BoxFit.cover, errorBuilder: (a, b, c) => icon));
  }
}

class MemoView extends StatelessWidget {
  final String value;
  const MemoView(this.value, {super.key});
  @override
  Widget build(BuildContext context) => _Resolved(
        value,
        (url, loading) => loading
            ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
            : AttachmentView(url),
      );
}
