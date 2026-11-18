import 'package:fitted/models.dart';
import 'package:fitted/store/app_store.dart';
import 'package:fitted/tryon/recheck.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

import 'helpers.dart';
import 'logic_test.dart' show MemStorage;

void main() {
  testWidgets('kept verdicts are worked out again once when the check changes', (t) async {
    final s = AppStore(storage: MemStorage());
    await t.runAsync(() async {
      await s.load();
      // a shirt folded as shops stack it, kept before folded tops were refused; and a tee laid out
      final folded = await s.putBlob(im.encodePng(im.Image(width: 80, height: 90, numChannels: 4)..clear(im.ColorRgba8(30, 40, 80, 255))), 'png');
      final tee = await s.putBlob(teePng(80, 90, 250, 250, 250), 'png');
      s.putItems([
        Item(id: 'shirt', createdAt: 1, name: 'Folded shirt', category: Category.top, colours: [], image: folded, imageW: 80, imageH: 90),
        Item(id: 'tee', createdAt: 2, name: 'White tee', category: Category.top, colours: [], image: tee, imageW: 80, imageH: 90),
      ]);
      s.putLook(SavedLook(id: 'a', createdAt: 1, name: 'First', pieces: [LookPiece(image: folded, w: 80, h: 90, category: Category.top, name: 'Shirt', colours: [])]));
      s.putLook(SavedLook(id: 'b', createdAt: 2, name: 'Second', pieces: [LookPiece(image: tee, w: 80, h: 90, category: Category.top, name: 'Tee', colours: [])]));
      expect(s.item('shirt')!.notStraight, isNull);

      await recheckStraight(s);
      expect(s.item('shirt')!.notStraight, contains('folded'));
      expect(s.item('tee')!.notStraight, isNull);
      final first = s.looks.firstWhere((l) => l.id == 'a');
      expect(first.pieces.single.notStraight, contains('folded'));
      expect(s.looks.map((l) => l.id), ['b', 'a']); // (the looks keep their order)
      expect(s.setting<int>('straightCheck', 0), straightCheckVersion);

      // once: a verdict changed by hand afterwards is not worked out again on the next start
      s.item('tee')!.straightIssues = {'top': 'kept'};
      await recheckStraight(s);
      expect(s.item('tee')!.notStraight, 'kept');
    });
    await t.runAsync(s.flush);
  });

  test('a closet item marked strapless says so on the look it came from too; a restored backup is checked again', () async {
    final s = AppStore(storage: MemStorage());
    await s.load();
    final png = await s.putBlob(teePng(40, 48, 240, 200, 40), 'png');
    const folded = {'folded': 'it looks folded'};
    s.putLook(SavedLook(id: 'l', createdAt: 1, name: 'Beach', pieces: [LookPiece(image: png, w: 40, h: 48, category: Category.top, name: 'Yellow top', colours: [], straightIssues: folded)..itemId = 'i']));
    s.putItems([Item(id: 'i', createdAt: 1, name: 'Yellow top', category: Category.top, colours: [], image: png, straightIssues: folded)]);
    expect(s.looks.single.pieces.single.notStraight, isNotNull);
    final x = s.item('i')!.copy()..style = 'tube top';
    s.putItems([x]);
    s.syncLookPieces(x);
    expect(s.looks.single.pieces.single.style, 'tube top');
    expect(s.looks.single.pieces.single.notStraight, isNull);
    // an item made something else (a jacket) leaves the look's piece as it was
    s.putItems([s.item('i')!.copy()..category = Category.outer..style = 'jacket']);
    s.syncLookPieces(s.item('i')!);
    expect(s.looks.single.pieces.single.style, 'tube top');
    // a restore: what was checked before is checked again
    s.setSetting('straightCheck', straightCheckVersion);
    await s.importAll(await s.exportAll());
    expect(s.setting<int>('straightCheck', 0), 0);
    await s.flush();
  });
}
