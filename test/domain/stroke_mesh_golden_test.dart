import 'dart:math';
import 'dart:typed_data';

import 'package:apuntes/core/domain/paint_shapes.dart';
import 'package:apuntes/core/domain/stroke.dart';
import 'package:apuntes/core/domain/stroke_mesh.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

// Red de seguridad de las mallas: la huella (md5) de cada malla no puede cambiar al tocar cómo se arman.

const _puntas = ['pen', 'fountain', 'pencil', 'fine', 'calli', 'hl', kCoverTip, 'dotted', 'dashed', 'chalk', 'chisel', 'neon', 'double'];

/// Recorrido ondulado determinista con decimales arbitrarios y presión entre .2 y 1.
List<double> _pts(int n, int seed) {
  final r = Random(seed);
  final out = <double>[];
  var x = 37.123456789 + r.nextDouble() * 50, y = 91.987654321 + r.nextDouble() * 50;
  for (var i = 0; i < n; i++) {
    x += 2.3 + r.nextDouble() * 3.7 + sin(i / 9) * 1.1;
    y += sin(i / 7) * 4.9 + (r.nextDouble() - .5) * 2.7;
    out.add(x);
    out.add(y);
    out.add(.2 + .8 * r.nextDouble());
  }
  return out;
}

Stroke _stroke(String k, int n, {PaintParams? pp, double w = 5.37}) =>
    Stroke('t', k, '#3a7bd5', w, _pts(n, k.codeUnits.fold<int>(n, (a, c) => (a * 31 + c) & 0xFFFFFF)), .83, pp);

String _huella(StrokeMesh? m) {
  if (m == null) return 'null';
  final b = BytesBuilder();
  void add(TypedData d) => b.add(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes));
  b.add(utf8Int(m.parts.length));
  for (final p in m.parts) {
    add(p.pos);
    add(p.idx);
    if (p.colors != null) {
      add(p.colors!);
    } else {
      b.add('sin-colores'.codeUnits);
    }
    b.addByte(255);
  }
  b.add(Float64List.fromList([m.feather]).buffer.asUint8List());
  return md5.convert(b.toBytes()).toString();
}

List<int> utf8Int(int v) => '$v;'.codeUnits;

Map<String, Stroke> _casos() {
  final c = <String, Stroke>{};
  for (final k in _puntas) {
    for (final n in [1, 2, 5, 300]) {
      c['$k-$n'] = _stroke(k, n);
    }
  }
  for (final f in paintShapeIds) {
    c['paint-$f'] = _stroke('paint-$f', 300, pp: const PaintParams(), w: 22.3);
  }
  for (final st in paintStyleIds) {
    c['paint-stars/$st'] = _stroke('paint-stars', 300, pp: PaintParams(style: st), w: 22.3);
  }
  c['paint-stars/sin-fondo'] = _stroke('paint-stars', 300, pp: const PaintParams(bg: false), w: 22.3);
  c['paint-stars/sin-formas'] = _stroke('paint-stars', 300, pp: const PaintParams(shapes: false), w: 22.3);
  c['paint-stars/sin-brillo'] = _stroke('paint-stars', 300, pp: const PaintParams(glitter: 0), w: 22.3);
  c['pen-13000'] = _stroke('pen', 13000);
  c['paint-dots-700'] = _stroke('paint-dots', 700, pp: const PaintParams(), w: 22.3);
  return c;
}

void main() {
  final plumas = {'f0': 0.0, 'f1': featherForPxPerUnit(1.5)};

  Map<String, String> calcular() {
    final out = <String, String>{};
    _casos().forEach((nombre, s) {
      plumas.forEach((fn, f) {
        out['$nombre@$fn'] = _huella(buildStrokeMesh(s, feather: f));
      });
    });
    return out;
  }

  test('huellas de las mallas', () {
    final got = calcular();
    if (_esperado.isEmpty) {
      // ignore: avoid_print
      print('ESPERADO_INICIO\n${got.entries.map((e) => "  '${e.key}': '${e.value}',").join('\n')}\nESPERADO_FIN');
      fail('sin _esperado');
    }
    expect(got.keys.toSet(), _esperado.keys.toSet());
    for (final e in got.entries) {
      expect(e.value, _esperado[e.key], reason: e.key);
    }
  });

  test('las partes no tienen capacidad sobrante', () {
    _casos().forEach((nombre, s) {
      plumas.forEach((fn, f) {
        final m = buildStrokeMesh(s, feather: f)!;
        for (final p in m.parts) {
          expect(p.pos.length, p.vertexCount * 2, reason: nombre);
          expect(p.idx.length % 3, 0, reason: nombre);
          if (p.colors != null) expect(p.colors!.length, p.vertexCount, reason: nombre);
        }
      });
    });
  });
}

const _esperado = <String, String>{
  'pen-1@f0': '4bf7b75c3493f2369aee2b9de1cf0f65',
  'pen-1@f1': '34f9a130b8b6e16a5e2b3cdacc765d96',
  'pen-2@f0': '500ec6808ca4b18b302a358aa2bd1621',
  'pen-2@f1': 'f8639725ef99ee0546ee8fde4ee9421c',
  'pen-5@f0': '9a22e93d5ce1dc3b4b5e41e64a408f55',
  'pen-5@f1': '286dd9011c6bc21cbb0ba00ffe40d078',
  'pen-300@f0': 'd057f9db5e0e9fe60a56fa336c9a05d8',
  'pen-300@f1': 'fbb2bb9b5c08cb5f6342850cc9ab5bd4',
  'fountain-1@f0': 'a56b2a079eac234cf0312a88f6f4d46f',
  'fountain-1@f1': 'd20a772aa34ae75a6646bc50ee9f9ab4',
  'fountain-2@f0': '4bc0e30e5f8bffabc52620722232a7db',
  'fountain-2@f1': '6194cff35fb02fca874e7f3b1054d579',
  'fountain-5@f0': '787eb18f51e1daeff6ea228e2114d64d',
  'fountain-5@f1': '8fcd2602a54cbfb5bb82b85887566692',
  'fountain-300@f0': 'b2f833f5762d12f0de46d748cb0366c7',
  'fountain-300@f1': 'b4b6e4ffb945b01eafbf51a86b05fb4e',
  'pencil-1@f0': 'f360815c88a62131de147710482bb7ae',
  'pencil-1@f1': '06bd2d7a4e1c903f012ac3401ab4097c',
  'pencil-2@f0': 'aaae6259bd20897fefa8aa41c32ef3f3',
  'pencil-2@f1': '894526821b26c961e83698dbffdf8322',
  'pencil-5@f0': '0e3f1fb926b7ec566b1e7c9b9ef21c6e',
  'pencil-5@f1': '255d12c8c2f53a1c100a9f113c27aca7',
  'pencil-300@f0': 'd4725f9b993b6e1dd59da6114bb59638',
  'pencil-300@f1': '49e88a6448b3c782c886661b72eadd35',
  'fine-1@f0': '4b8ecddae6c0bcea99cb0c5ae63218d6',
  'fine-1@f1': 'ea55953a8cbe7a4d15c5112d98973565',
  'fine-2@f0': 'd23a0e023fc131a19b339312fd95a0a5',
  'fine-2@f1': '9893eaa978e79747cf14bf5a2b485113',
  'fine-5@f0': 'e5d2e8aa02c10597b370fcb68f0cc1b1',
  'fine-5@f1': '439cb1a91bfb221d35551e7bb778fe52',
  'fine-300@f0': '4f339e4c751c0de1a7e3ab836591000b',
  'fine-300@f1': 'b2cdb66b247784a5d21ec9212f5ad1d3',
  'calli-1@f0': '5d1c0a4cac342a72442c568f4ef389dd',
  'calli-1@f1': '1c09bef85b40ec895c4665369c190f3d',
  'calli-2@f0': '166f4dfc212f91a4a8c69fc5e1c0bc5d',
  'calli-2@f1': '5d56a6f9517fde11708c85b10663df75',
  'calli-5@f0': '342f75db001113860545b15132a79221',
  'calli-5@f1': '0552e97e4486fb27842e5de7fd75b776',
  'calli-300@f0': 'bcf60db7c9ae7d25773fafa8973a17c1',
  'calli-300@f1': '6dd7f4ac153e55c78557b5e972fa67c2',
  'hl-1@f0': '6b2a8644321387e28905fc719c48dde2',
  'hl-1@f1': '66b09b708b1016c0a95df96911ad1332',
  'hl-2@f0': '45c533d8e3d2019cfc145878ced8835f',
  'hl-2@f1': '446666ce3c7ca447e13f405e5ca94c4b',
  'hl-5@f0': 'c60e0ad69d3174521390351d776e8cca',
  'hl-5@f1': '4dfc59e400f7cf327e6b3555a198b6be',
  'hl-300@f0': '41361f93c09d90a25661543de1d9995d',
  'hl-300@f1': '2f00a3e1b2f1be2907b6a9f2bf38d194',
  'cover-1@f0': 'da04a326bcf2b405d8678f78dfbb8649',
  'cover-1@f1': '7428488ad6cb6d597a7e6e89eaf94e70',
  'cover-2@f0': '40405757d19d7a0dbf30398f1dfd920b',
  'cover-2@f1': 'f722ad7ed638f2f0ba4b629eb147921d',
  'cover-5@f0': 'ca3a6701e3188e4fb807e5dd02e3daeb',
  'cover-5@f1': '3a9529e6d79a07f83241b71866940803',
  'cover-300@f0': '5733db205f3495ed0d63d4ae31ffa8f6',
  'cover-300@f1': 'cc60c93213e6b05a550ebed3fb439eb6',
  'dotted-1@f0': 'b854e5b1dfbbd4518a61121e446bc90c',
  'dotted-1@f1': 'c8a71a4e218ac034dbdfd48aaa38c07f',
  'dotted-2@f0': '981bfd54be054d57409c4c3fabd56f3e',
  'dotted-2@f1': '531a8d64b7285a76e16953ef189ea42e',
  'dotted-5@f0': 'e2a22cf2093bfdfd8ba24b6e8b1548f8',
  'dotted-5@f1': '27f13e2b6561689000d1e4a4b75f1be0',
  'dotted-300@f0': 'e324692c2bc42be6948a6ddb289df3a6',
  'dotted-300@f1': 'd478ed9da917e78afcb463ae661a2477',
  'dashed-1@f0': 'f104a596d292c67ded86d79d810f064b',
  'dashed-1@f1': '3a6b17c4e79e2b763315663370516865',
  'dashed-2@f0': 'fdbaf3fdad7deb4a3f9363190dfac185',
  'dashed-2@f1': 'b19fe4acb2e930d4145a37f74f677397',
  'dashed-5@f0': '1d3afcec5f749f6dc399bf209a1328e5',
  'dashed-5@f1': 'd5a6d4a7f0bcf0e288b0a780a837d3f8',
  'dashed-300@f0': '9eb98859d9390baeb4fd32f57d1a662d',
  'dashed-300@f1': '7e8f75247ff612f90335e9927ddf03e3',
  'chalk-1@f0': '219ad0ed3efd9d2fd00915b3342cc6ad',
  'chalk-1@f1': 'cd531344698fce5df777f756fb02b32d',
  'chalk-2@f0': '65fb593114445b50b6c2e26b82c4e547',
  'chalk-2@f1': '64e6782c3cf71d1bb38e1f5fa2a44bbe',
  'chalk-5@f0': '92efa049bd421de2de21cb49a816c019',
  'chalk-5@f1': '5a0040b42f846716fc03449167741011',
  'chalk-300@f0': '43920337b970ad89cefb8e219d2b2a30',
  'chalk-300@f1': '83c14441e659cef9d151f87f141e560e',
  'chisel-1@f0': 'fedb587e13935f8e7eaf612df25781a1',
  'chisel-1@f1': '1ea547e785d87e61f20fc53abd54082a',
  'chisel-2@f0': 'ea84ae0f81046519dfd5d1161817ab0a',
  'chisel-2@f1': '3702560027318e70948a6d0b9c3e5958',
  'chisel-5@f0': 'e557b3d8ec330cea3afc9ea8b6513a36',
  'chisel-5@f1': 'cdfbabb4fbdbc53dcbb94dc2e6175fdb',
  'chisel-300@f0': 'd9977d1a21f20cdaa0c723aba473bac3',
  'chisel-300@f1': 'b779a25a3ab042cf4d28d9ca23844d37',
  'neon-1@f0': 'a2367954d8d66e458f81663140740bc5',
  'neon-1@f1': '50c0834fa001aeef64643001e1c4e25a',
  'neon-2@f0': 'beb591e52475db933c178dabd8bde94d',
  'neon-2@f1': '5d53fd68872185cc02367304e94a0373',
  'neon-5@f0': '767123175069fba5cd3797ba6414ecff',
  'neon-5@f1': '029f0da61c6413d4ea7a9a6955e88de3',
  'neon-300@f0': 'e858a24db360ae243fd36b1798ac3d10',
  'neon-300@f1': '9dd6675015b3fc6c2a6e4abd79e63b1d',
  'double-1@f0': '9c590baddf165d0f38fe1f547231f74f',
  'double-1@f1': '16350efb4dc8d87301bc7211d5ce8402',
  'double-2@f0': '6252329401853a612d4a4e6d3b18b1b7',
  'double-2@f1': '5197ab1bc6b6c473c6da8341e709827b',
  'double-5@f0': '7eb145cf41dcb3b905ad2c3cc35d2ed8',
  'double-5@f1': 'f6fcf15055514a209b270db73ccae65c',
  'double-300@f0': '631f78b12c5f31d1bc5911eca86766db',
  'double-300@f1': 'bc44cfef22cd3af198ac98f72f12e94e',
  'paint-stars@f0': '4032f8cd2f0fb1c42c7cf836e88d94ff',
  'paint-stars@f1': '8a4d4e18a4158efb9f63f98dab20dbea',
  'paint-hearts@f0': '21ffeddea1c5fe0e1a8a474799560069',
  'paint-hearts@f1': 'c7b8c3472e0f4b2810383c460f5096e8',
  'paint-sparkles@f0': 'e9142b7982c6492dec8e887243d358aa',
  'paint-sparkles@f1': '1a6eae9c218193e67311e656ec698b80',
  'paint-moons@f0': '0cd2e60a597ac69eb20dcbc5d51f7b97',
  'paint-moons@f1': '931604371e0505a0bbeda3d510c0e8f3',
  'paint-dots@f0': 'ea20644e74cf3ccef86581343ac7becc',
  'paint-dots@f1': '04b371af8accf1e968224a8d8fdc8ccb',
  'paint-circles@f0': '03003f9bb178ed8d85e80b179e264c85',
  'paint-circles@f1': 'ccae97cbf7fd839e52ff6f00c8f1a0c3',
  'paint-bangs@f0': 'b2553235dc8a3d8ad75cf2d7cb39a12b',
  'paint-bangs@f1': '869366aefa01db8b93b10b3db1483b58',
  'paint-bolts@f0': '6d49dc65b439462dabe6ef41d88c4f17',
  'paint-bolts@f1': '645cab87615372571f9d12338b9ff1d9',
  'paint-ticks@f0': '553907ecd2e764843cb5855a39b7ad00',
  'paint-ticks@f1': '5daf7f3f5230f53d261996554c8628be',
  'paint-crosses@f0': 'c38bf73e67f7760e3c3be0ad36e2ef8e',
  'paint-crosses@f1': '476d9f02be39af4dcc1cd16dafda3790',
  'paint-clouds@f0': 'e59214c97135eb93134b3215187b6046',
  'paint-clouds@f1': 'd690518336d46d2695698f02a073bff8',
  'paint-bubbles@f0': 'c2c561a25d8c7f334fa3c82ff90bfc19',
  'paint-bubbles@f1': 'a5cff2e22a91f7b92469ddf81feb04f6',
  'paint-leaves@f0': '11d950059a6626c065abb6864c0dc9f5',
  'paint-leaves@f1': '44a6ac9891aaacdf77324f97c692fcf9',
  'paint-paws@f0': '46f2dac6d203fffd60886ec68811d680',
  'paint-paws@f1': '64afff787b525fd404fbe417201fcd84',
  'paint-triangles@f0': 'ac2bcbae7c266a1e7f1cfdbd34324500',
  'paint-triangles@f1': '5deb74e0faa110b9bfbfdda3d35c3498',
  'paint-squares@f0': 'cc3193444acf871b6b263800fc29bb53',
  'paint-squares@f1': 'a193b6ad4acef4b8da0472640c9750f2',
  'paint-diamonds@f0': 'c68ad7295f54a11563262f187f8c89e3',
  'paint-diamonds@f1': 'd419751ebb4525abd3b82a8d9b080c30',
  'paint-flowers@f0': '79dae7919aa834afe8091c9c735f6f90',
  'paint-flowers@f1': 'b1c7d6a8bec33ce0c998051af1e78003',
  'paint-notes@f0': 'a70fe417de7440fe23e1b20e774ebf53',
  'paint-notes@f1': '4b2cfc3a55ad01bbfb41cf40505db256',
  'paint-none@f0': '16e0e8864e88277b972c716060e95a30',
  'paint-none@f1': 'c9b735fa08930e4c25c7d1ef50620794',
  'paint-stars/brush@f0': '4032f8cd2f0fb1c42c7cf836e88d94ff',
  'paint-stars/brush@f1': '8a4d4e18a4158efb9f63f98dab20dbea',
  'paint-stars/hl@f0': 'a35662d1d5ccfb5ba12f785cad540847',
  'paint-stars/hl@f1': '7607158af7d480a16d0c8ec8bb5cf455',
  'paint-stars/marker@f0': '12bef0918be322f7edefcfe09ed32740',
  'paint-stars/marker@f1': '9643f7d67352dbca6cbabd79a329523f',
  'paint-stars/sin-fondo@f0': '30ffd7d429af19df0409a33ef8c98cc9',
  'paint-stars/sin-fondo@f1': '3e2a95a338fcafaa91d6cc199fed29df',
  'paint-stars/sin-formas@f0': 'bd7f4f489e8f1961c65bab880759c255',
  'paint-stars/sin-formas@f1': '28c966361eb5d3f0d75a74128e73afcc',
  'paint-stars/sin-brillo@f0': '14936593aa73660d4a3ab7d65fedb11d',
  'paint-stars/sin-brillo@f1': '2c947e3c301165ecba508621b0882a52',
  'pen-13000@f0': '1d283aaf40461802bf36e669d1631ea1',
  'pen-13000@f1': 'e007061bf7cc83be5cc25a1c4ad3ceb8',
  'paint-dots-700@f0': '3897b184e8fe4d4f6ef8d35941ea4f69',
  'paint-dots-700@f1': '33e46dc02f6e00b04427d1e86b8136d9',
};
