// Icon of a mod or modpack.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../state/app_state.dart';

/// Icon of a Modrinth project; without an icon (or if it cannot be
/// read) a drawing chosen from the slug.
class PackIcon extends StatefulWidget {
  const PackIcon({super.key, required this.url, required this.seed, this.size = 48});

  final String? url;
  final String seed;

  /// Side in dp: 8 cells.
  final double size;

  @override
  State<PackIcon> createState() => _PackIconState();
}

class _PackIconState extends State<PackIcon> {
  Uint8List? _bytes;
  String? _for;

  void _load(IconCache icons, String url) {
    if (_for == url) return;
    _for = url;
    _bytes = icons.peek(url);
    if (_bytes != null || icons.failed(url)) return;
    unawaited(
      icons.load(url).then((b) {
        if (mounted && _for == url && b != null) setState(() => _bytes = b);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = PixelScope.of(context);
    final icons = AppStateScope.of(context).modpackEnv.icons;
    final url = widget.url;
    if (url == null) {
      _for = null;
      _bytes = null;
    } else {
      _load(icons, url);
    }
    final drawn = MsTile(id: widget.seed, cell: widget.size / 8);
    final b = _bytes;
    if (b == null) return drawn;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: g.d(widget.size),
        child: MsSurface(
          corners: const MsCorners.all(1),
          clip: true,
          child: Image.memory(
            b,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) {
              if (url != null) icons.markFailed(url);
              return drawn;
            },
          ),
        ),
      ),
    );
  }
}
