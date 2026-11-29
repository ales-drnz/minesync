// Predicati di versione delle dipendenze di Fabric e Quilt.
import 'dart:convert';
import 'dart:typed_data';

import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:test/test.dart';

void main() {
  test('confronti, tilde, caret, jolly, condizioni e alternative', () {
    expect(satisfiesVersion('0.19.5', '>=0.20.1'), isFalse);
    expect(satisfiesVersion('0.20.1', '>=0.20.1'), isTrue);
    expect(satisfiesVersion('0.16.14', '>=0.15'), isTrue);
    expect(satisfiesVersion('1.21.1', '~1.21'), isTrue);
    expect(satisfiesVersion('1.22', '~1.21'), isFalse);
    expect(satisfiesVersion('1.21.4', '^1.20'), isTrue);
    expect(satisfiesVersion('2.0', '^1.20'), isFalse);
    expect(satisfiesVersion('1.21.1', '1.21.x'), isTrue);
    expect(satisfiesVersion('1.20.6', '1.21.x'), isFalse);
    expect(satisfiesVersion('1.21.1', '1.21.1'), isTrue);
    expect(satisfiesVersion('1.21.1', '*'), isTrue);
    expect(satisfiesVersion('1.21.1', '>=1.21 <1.21.2'), isTrue);
    expect(satisfiesVersion('1.21.4', '>=1.21 <1.21.2'), isFalse);
    expect(satisfiesVersion('1.21.1', '1.20.1 || 1.21.1'), isTrue);
    // pre-rilascio: più vecchio della versione senza; build ignorata
    expect(satisfiesVersion('1.0.0-beta.1', '>=1.0.0'), isFalse);
    expect(satisfiesVersion('1.0.0+build.7', '>=1.0.0'), isTrue);
    // non si capisce: nessun giudizio
    expect(satisfiesVersion('24w14a', '>=1.21'), isNull);
    expect(satisfiesVersion('1.21.1', '>=strano'), isNull);
  });

  test('fabric.mod.json e quilt.mod.json: versione del loader richiesta', () {
    final f = parseFabricJson(
      Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'id': 'cobblefurnies',
            'depends': {'fabricloader': '>=0.20.1', 'minecraft': '~1.21.1'},
          }),
        ),
      ),
    )!;
    expect(f.loaderVersion, '>=0.20.1');
    expect(f.mcVersion, '~1.21.1');
    final q = parseQuiltJson(
      Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'quilt_loader': {
              'id': 'x',
              'depends': [
                {'id': 'quilt_loader', 'versions': '>=0.26'},
                {'id': 'minecraft', 'versions': '1.21.x'},
              ],
            },
          }),
        ),
      ),
    )!;
    expect(q.loaderVersion, '>=0.26');
    expect(q.mcVersion, '1.21.x');
  });
}
