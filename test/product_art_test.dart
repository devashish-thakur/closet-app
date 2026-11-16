import 'package:fitted/models.dart';
import 'package:fitted/ui/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Product _p(String? image) => Product(
  id: 'x',
  title: 'Navy tee',
  style: 'tee',
  category: Category.top,
  colourName: 'Navy',
  colourHex: '#23304f',
  warmth: 1,
  occasions: const [],
  offers: [Offer('S', 499, 'https://example.com', '')],
  image: image,
);

void main() {
  testWidgets('feed photo when there is one, outline when it fails or is missing', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Row(
          children: [
            ProductArt(product: _p(null), size: 60),
            ProductArt(product: _p('https://example.invalid/x.jpg'), size: 60),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(Silhouette), findsNWidgets(2)); // the second one fell back after the load error
    expect(
      Product.fromJson({
        'id': 'a',
        'title': 't',
        'category': 'top',
        'colour': {'name': 'Navy', 'hex': '#23304f'},
        'offers': [],
        'image': ' https://x/y.jpg ',
      }).image,
      'https://x/y.jpg',
    );
  });
}
