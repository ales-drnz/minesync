// Pixel icon data.
//
// Bitmaps are stored as horizontal "runs" of filled cells, already
// computed by the generator (tool/gen_icons.dart) from icons/icons.json.
library;

/// A single-colour pixel icon: a bitmap of [width] × [height] cells drawn in
/// the current colour.
final class MsIconData {
  const MsIconData(this.name, this.width, this.height, this.runs);

  /// Its name, as in [MsIcons] (`play`).
  final String name;
  final int width;
  final int height;

  /// Filled horizontal runs, flattened as `x, y, length` triples.
  final List<int> runs;

  /// True if cell ([x], [y]) is filled.
  bool filled(int x, int y) {
    for (var i = 0; i < runs.length; i += 3) {
      if (runs[i + 1] == y && x >= runs[i] && x < runs[i] + runs[i + 2]) return true;
    }
    return false;
  }

  @override
  String toString() => 'MsIconData($name)';
}
