import 'package:fitted/engine/colors.dart';
import 'package:fitted/logic/recreate.dart';
import 'package:fitted/models.dart';
import 'package:flutter_test/flutter_test.dart';

ColourInfo c(String name, String hex) => ColourInfo(hex: hex, name: name, share: 1, lab: hexToLab(hex), neutral: false);

Item item(String id, Category cat, String hex, {String? style, bool patterned = false, String? image = 'img'}) =>
    Item(id: id, createdAt: 1, name: id, category: cat, style: style, colours: [c('x', hex)], image: image, patterned: patterned);

LookPiece piece(Category cat, String hex, {String? style, bool patterned = false, String? itemId}) =>
    LookPiece(image: 'p$hex', w: 10, h: 10, category: cat, name: 'piece', style: style, colours: [c('x', hex)], patterned: patterned, itemId: itemId);

void main() {
  shopTests();
  test('each piece of a look gets your closest piece of the same kind', () {
    final look = SavedLook(id: 'l', createdAt: 1, name: 'Look', pieces: [piece(Category.top, '#23304f', style: 'polo'), piece(Category.bottom, '#e8e0d0', style: 'chinos')]);
    final items = [
      item('navy-polo', Category.top, '#25324f', style: 'polo'),
      item('red-tee', Category.top, '#b22222', style: 'tee'),
      item('beige-chinos', Category.bottom, '#e0d6c4', style: 'chinos'),
      item('black-skirt', Category.bottom, '#111111', style: 'skirt'),
    ];
    final m = recreateLook(look, items);
    expect(m[0].item!.id, 'navy-polo');
    expect(m[0].how, 'You have this');
    expect(m[1].item!.id, 'beige-chinos');
  });

  test('nothing close: no match (a red tee is not a navy polo; a skirt is not trousers)', () {
    final look = SavedLook(id: 'l', createdAt: 1, name: 'Look', pieces: [piece(Category.top, '#23304f'), piece(Category.bottom, '#23304f', style: 'jeans')]);
    final m = recreateLook(look, [item('red', Category.top, '#d01010'), item('navy-skirt', Category.bottom, '#23304f', style: 'skirt')]);
    expect(m[0].item, isNull);
    expect(m[0].how, 'Nothing like it yet');
    expect(m[1].item, isNull);
  });

  test('a print is not matched to a plain piece of the same colour when a printed one is there', () {
    final look = SavedLook(id: 'l', createdAt: 1, name: 'Look', pieces: [piece(Category.top, '#f0f0f0', patterned: true)]);
    final m = recreateLook(look, [item('plain', Category.top, '#f2f2f2'), item('print', Category.top, '#e6e6e6', patterned: true)]);
    expect(m.single.item!.id, 'print');
  });

  test('one of your pieces is used once; pieces made from the look itself do not count', () {
    final look = SavedLook(
      id: 'l',
      createdAt: 1,
      name: 'Look',
      pieces: [piece(Category.top, '#ffffff', itemId: 'from-look'), piece(Category.top, '#fafafa')],
    );
    final m = recreateLook(look, [item('from-look', Category.top, '#ffffff'), item('white-tee', Category.top, '#fbfbfb')]);
    final matched = m.map((x) => x.item?.id).whereType<String>().toList();
    expect(matched, ['white-tee']);
  });
}

Product product(String id, Category cat, String hex, {String style = ''}) =>
    Product(id: id, title: id, style: style, category: cat, colourName: 'x', colourHex: hex, warmth: 1, occasions: [], offers: [Offer('Shop', 999, 'https://example.com/$id', '')]);

void shopTests() {
  test('a piece you do not have: the shop\'s closest product of the same kind', () {
    final p = piece(Category.bottom, '#e8e0d0', style: 'chinos');
    final products = [
      product('navy-chinos', Category.bottom, '#1c2541', style: 'chinos'),
      product('beige-chinos', Category.bottom, '#ddd3c0', style: 'chinos'),
      product('beige-skirt', Category.bottom, '#e8e0d0', style: 'skirt'),
      product('beige-tee', Category.top, '#e8e0d0', style: 'tee'),
    ];
    expect(closestProduct(p, products)!.id, 'beige-chinos');
    expect(closestProduct(piece(Category.dress, '#ff0000'), products), isNull);
  });
}
