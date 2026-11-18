import 'dart:typed_data';

import 'package:fitted/logic/linkimport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  test('the kind of accessory a shop page sells, from its title', () {
    expect(accessoryKindFromTitle('Women Gold-Toned Jhumkas | Nykaa Fashion'), 'earrings');
    expect(accessoryKindFromTitle('Stylish Earrings Tops for Women'), 'earrings');
    expect(accessoryKindFromTitle('Gold Plated Ear Rings'), 'earrings');
    expect(accessoryKindFromTitle('Necklace Set for Saree'), 'necklace');
    expect(accessoryKindFromTitle('Oxidised Silver Mangalsutra'), 'necklace');
    // a necklace with its earrings: a set
    expect(accessoryKindFromTitle('Zaveri Pearls Gold Tone Necklace & Earring Set For Women-ZPFK9369'), 'jewellery');
    expect(accessoryKindFromTitle('Necklace Set with Earrings and Ring'), 'jewellery');
    expect(accessoryKindFromTitle("Lavie Women's Tote Bag with Chain strap (Black)"), 'bag');
    expect(accessoryKindFromTitle('Buy Caprese Brown Sling Bag Online at Best Price | Myntra'), 'bag');
    expect(accessoryKindFromTitle('ROADSTER Belt - Buy ROADSTER Belt Online at Best Prices in India | Flipkart.com'), 'belt');
    expect(accessoryKindFromTitle('Roadster Men Black Solid Belt'), 'belt');
    expect(accessoryKindFromTitle('Leather Belt for Jeans'), 'belt');
    expect(accessoryKindFromTitle('Printed Cotton Dupatta'), 'scarf');
    expect(accessoryKindFromTitle('Unisex Baseball Cap'), 'hat');
    // not placed by the try-on, shoes, or not an accessory at all
    expect(accessoryKindFromTitle('Silver-plated ring'), 'ring');
    expect(accessoryKindFromTitle('Necklace Set with Earrings and Ring'), 'jewellery'); // the set, not the ring
    expect(accessoryKindFromTitle('Fossil Analog Watch'), 'watch');
    expect(accessoryKindFromTitle('Sonata Analog Watch with Leather Belt'), 'watch');
    expect(accessoryKindFromTitle('Set of 12 Gold-Plated Bangles'), 'bracelet');
    expect(accessoryKindFromTitle('Men Silver Kada'), 'bracelet');
    expect(accessoryKindFromTitle('Silver Anklet Pair'), 'anklet');
    expect(accessoryKindFromTitle('Oxidised Silver Payal for Women'), 'anklet');
    expect(accessoryKindFromTitle('Wildcraft 35L Backpack : Amazon.in: Bags, Wallets and Luggage'), isNull);
    expect(accessoryKindFromTitle('Nivia Carbonite Football Studs for Men'), isNull);
    expect(accessoryKindFromTitle('Men Black Leather Cap-Toe Oxfords'), isNull);
    expect(accessoryKindFromTitle('Women Sling Back Pumps'), isNull);
    expect(accessoryKindFromTitle('Cap Sleeve Top'), isNull);
    expect(accessoryKindFromTitle('Belted Midi Dress'), isNull);
    expect(accessoryKindFromTitle('Anarkali Kurta with Dupatta'), isNull);
    expect(accessoryKindFromTitle('Summer look'), isNull);
    // things near a kind that are not it
    for (final t in ['Gold-Plated Ear Cuff for Women', 'Men Silver-Toned Cuff Links', 'Men Joggers with Elastic Cuff', 'Pack of 3 Anklet Socks', 'Watch Box Organiser', 'Watch Winder', 'Bangle Box']) {
      expect(accessoryKindFromTitle(t), isNull, reason: t);
    }
  });

  test('finds the link in shared text', () {
    expect(linkIn('Check out this Roadster shirt on Myntra! https://www.myntra.com/shirts/roadster/123/buy.')!.toString(), 'https://www.myntra.com/shirts/roadster/123/buy');
    expect(linkIn('https://amzn.in/d/abc123')!.host, 'amzn.in');
    expect(linkIn('flipkart.com/shirt/p/itm123?pid=X')!.toString(), 'https://flipkart.com/shirt/p/itm123?pid=X');
    expect(linkIn('nice outfit'), isNull);
    expect(linkIn(''), isNull);
    expect(linkIn('(see https://example.com/look/7)')!.path, '/look/7');
  });

  test('reads the pictures a page declares for sharing', () {
    final p = picturesIn('''
      <html><head><title> Plain  title </title>
      <meta property="og:title" content="Men Navy Polo &amp; Chinos">
      <meta content="https://img.shop.com/a/polo.jpg?w=800&amp;q=90" property="og:image">
      <meta name='twitter:image' content='//img.shop.com/a/polo-2.jpg'>
      <meta property="og:image" content="/static/logo.png">
      </head></html>''', Uri.parse('https://shop.com/p/1'));
    expect(p.title, 'Men Navy Polo & Chinos');
    expect(p.images, ['https://img.shop.com/a/polo.jpg?w=800&q=90', 'https://img.shop.com/a/polo-2.jpg']);
  });

  test('reads product data (schema.org) and falls back to the page title', () {
    final p = picturesIn('''
      <title>Linen Shirt | Store</title>
      <script type="application/ld+json">
      {"@context":"https://schema.org","@type":"Product","name":"Linen Shirt",
       "image":["https://cdn.store.in/1.jpg",{"@type":"ImageObject","url":"https://cdn.store.in/2.jpg"}],
       "offers":{"@type":"Offer","price":"1299"}}
      </script>
      <script type="application/ld+json">not json at all</script>''', Uri.parse('https://store.in/linen'));
    expect(p.title, 'Linen Shirt');
    expect(p.images, ['https://cdn.store.in/1.jpg', 'https://cdn.store.in/2.jpg']);
  });

  test('reads the galleries the big stores embed', () {
    // Amazon: the largest of the main picture's sizes, then the gallery
    final amazon = picturesIn('''
      <img id="landingImage" data-a-dynamic-image='{"https://m.media-amazon.com/images/I/71small._SX300_.jpg":[300,400],"https://m.media-amazon.com/images/I/71big._SX900_.jpg":[900,1200]}'>
      <script>var data = {"colorImages":{"initial":[{"hiRes":"https://m.media-amazon.com/images/I/81hires.jpg","large":"x"}]}}</script>''', Uri.parse('https://www.amazon.in/dp/B0'));
    expect(amazon.images, contains('https://m.media-amazon.com/images/I/81hires.jpg'));
    expect(amazon.images, contains('https://m.media-amazon.com/images/I/71big._SX900_.jpg'));
    expect(amazon.images, isNot(contains('https://m.media-amazon.com/images/I/71small._SX300_.jpg')));
    // Myntra: escaped slashes inside the page's data
    final myntra = picturesIn(
      r'<script>window.__myx = {"pdpData":{"media":{"albums":[{"images":[{"imageURL":"http:\u002F\u002Fassets.myntassets.com\u002Fv1\u002Fa.jpg?x=1\u0026y=2"},{"imageURL":"http:\/\/assets.myntassets.com\/v1\/b.jpg"}]}]}}}</script>',
      Uri.parse('https://www.myntra.com/1'),
    );
    expect(myntra.images, ['http://assets.myntassets.com/v1/a.jpg?x=1&y=2', 'http://assets.myntassets.com/v1/b.jpg']);
    // Flipkart: picture addresses with size placeholders
    final flipkart = picturesIn(
      r'<script>window.__INITIAL_STATE__={"pageDataV4":{"images":[{"url":"https://rukminim2.flixcart.com/image/{@width}/{@height}/xif0q/shirt/a/b/c.jpeg?q={@quality}"}]}}</script>',
      Uri.parse('https://www.flipkart.com/x/p/itm1'),
    );
    expect(flipkart.images, ['https://rukminim2.flixcart.com/image/832/832/xif0q/shirt/a/b/c.jpeg?q=90']);
  });

  test('a page that builds itself with scripts: picture addresses in its data, from the main picture server', () {
    final p = picturesIn(r'''<html><head><title>Kurta | Store</title></head><body><div id="root"></div>
      <script>window.__STATE__={"product":{"media":[
        {"src":"https:\/\/img.store.in\/p\/kurta-1.jpg"},{"src":"https://img.store.in/p/kurta-2.jpg?w=1080"},
        {"thumb":"https://img.store.in/p/kurta-1_100x100.jpg"},{"src":"https://img.store.in/p/kurta-3.webp"}],
        "ad":"https://ads.example.net/banner.jpg","icon":"https://img.store.in/icons/cart.png"}}</script></body></html>''', Uri.parse('https://www.store.in/kurta/1'));
    expect(p.images, ['https://img.store.in/p/kurta-1.jpg', 'https://img.store.in/p/kurta-2.jpg?w=1080', 'https://img.store.in/p/kurta-3.webp']);
    expect(p.title, 'Kurta | Store');
  });

  test('with nothing declared, takes the page\'s own pictures (not icons or tiny ones)', () {
    final p = picturesIn('''
      <img src="/img/logo.svg"><img src="/i/icon-cart.png"><img width="40" src="/i/thumb.jpg">
      <img data-src="/i/look-full.jpg" src="/i/placeholder.gif"><img src="photos/second.webp">''', Uri.parse('https://blog.example.com/posts/7/'));
    expect(p.images, ['https://blog.example.com/i/look-full.jpg', 'https://blog.example.com/posts/7/photos/second.webp']);
  });

  group('fetching', () {
    final real = pageGet;
    tearDown(() => pageGet = real);

    test('a link that is itself a picture comes back as that picture', () async {
      pageGet = (url, headers) async => http.Response.bytes(Uint8List(5000), 200, headers: {'content-type': 'image/jpeg'});
      final (pics, bytes) = await fetchLink(Uri.parse('https://x.com/a.jpg'));
      expect(bytes, hasLength(5000));
      expect(pics.images, ['https://x.com/a.jpg']);
    });

    test('a store that refuses the app says so, with what to do instead', () async {
      pageGet = (url, headers) async => http.Response('denied', 403);
      expect(() => fetchLink(Uri.parse('https://www.myntra.com/x')), throwsA(isA<LinkImportError>().having((e) => e.message, 'message', allOf(contains('Myntra'), contains('screenshot')))));
    });

    test('an Instagram post that answers with a sign-in page: its picture is asked for directly', () async {
      final asked = <String>[];
      pageGet = (url, headers) async {
        asked.add(url.toString());
        if (url.path.endsWith('/media/')) return http.Response.bytes(Uint8List(9000), 200, headers: {'content-type': 'image/jpeg'});
        return http.Response('<html><title>Login • Instagram</title></html>', 200, headers: {'content-type': 'text/html'});
      };
      final (_, bytes) = await fetchLink(Uri.parse('https://www.instagram.com/reel/AbC123/?igsh=xyz'));
      expect(bytes, hasLength(9000));
      expect(asked.last, 'https://www.instagram.com/p/AbC123/media/?size=l');
      // not a post (a profile): the plain-words error stays
      await expectLater(fetchLink(Uri.parse('https://www.instagram.com/someone/')), throwsA(isA<LinkImportError>()));
    });

    test('asks like a phone browser, and a page without pictures is an error in plain words', () async {
      Map<String, String>? sent;
      pageGet = (url, headers) async {
        sent = headers;
        return http.Response('<html><body>hello</body></html>', 200, headers: {'content-type': 'text/html'});
      };
      await expectLater(fetchLink(Uri.parse('https://a.com/')), throwsA(isA<LinkImportError>().having((e) => e.message, 'message', contains('No pictures'))));
      expect(sent!['User-Agent'], contains('Mobile'));
    });
  });

  test('a title that names a strapless top: kept as a tube top', () {
    expect(titleNamesStrapless('Women Yellow Ribbed Bandeau Crop Top'), isTrue);
    expect(titleNamesStrapless('Tube top for women | Myntra'), isTrue);
    expect(titleNamesStrapless('Strapless Ruched Top - Buy online'), isTrue);
    // a strapless dress or bra is not a top; the shop's own words after the product do not count
    expect(titleNamesStrapless('Strapless bodycon dress'), isFalse);
    expect(titleNamesStrapless('Padded strapless bra'), isFalse);
    expect(titleNamesStrapless('Cotton round neck T-shirt | Tops, tubes & more'), isFalse);
    expect(titleNamesStrapless('YouTube merch tee'), isFalse);
    // tube or strapless something that is not a top
    expect(titleNamesStrapless('Women Black Ribbed Tube Skirt'), isFalse);
    expect(titleNamesStrapless('Tube socks pack of 3'), isFalse);
    expect(titleNamesStrapless('Strapless bodysuit'), isFalse);
    expect(titleNamesStrapless('Strapless corset top'), isTrue);
    expect(titleNamesStrapless('Ribbed bandeau'), isTrue);
  });
}
