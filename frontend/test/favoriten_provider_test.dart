import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thriftshop_koeln/core/network/api_client.dart';
import 'package:thriftshop_koeln/models/produkt.dart';
import 'package:thriftshop_koeln/providers/favoriten_provider.dart';
import 'package:thriftshop_koeln/services/shop_api.dart';

Produkt produkt(String id) => Produkt(
  produktId: id,
  produktnr: id,
  bezeichnung: 'Artikel $id',
  slug: id,
  produktInfo: '',
  preis: 10,
  produktRabatt: 0,
  rabattProzent: 0,
  endpreis: 10,
  steuersatz: 19,
  lagerbestand: 1,
  zustandId: 'z',
  kategorieId: 'k',
  produktAktiv: true,
  erstellungsdatum: DateTime.utc(2026),
);

/// Spielt den Server: merkt sich die Favoriten und kann Anfragen ablehnen oder anhalten.
class FakeApi extends ShopApi {
  FakeApi(super.client);

  List<String> aufDemServer = ['a', 'b'];
  bool lehntAb = false;
  int abrufe = 0;

  /// Solange gesetzt, bleibt die nächste Abfrage der Liste offen.
  Completer<void>? haeltAbrufAn;

  @override
  Future<List<Produkt>> favoriten() async {
    abrufe++;
    final antwort = [for (final id in aufDemServer) produkt(id)];
    await haeltAbrufAn?.future;
    return antwort;
  }

  @override
  Future<void> favoritMerken(String produktId) async {
    if (lehntAb) throw const ApiFehler('Produkt nicht gefunden', status: 404);
    aufDemServer = [produktId, ...aufDemServer];
  }

  @override
  Future<void> favoritEntfernen(String produktId) async {
    if (lehntAb) throw const ApiFehler('Keine Verbindung zum Server');
    aufDemServer = [...aufDemServer]..remove(produktId);
  }
}

void main() {
  late FakeApi api;
  late FavoritenProvider provider;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    api = FakeApi(ApiClient(TokenSpeicher(await SharedPreferences.getInstance())));
    provider = FavoritenProvider(api);
  });

  test('vor dem Laden ist die Liste unbekannt, danach in der Reihenfolge des Servers', () async {
    expect(provider.ids, isNull);
    expect(provider.istFavorit('a'), isFalse);

    await provider.laden();

    expect(provider.ids, ['a', 'b']);
    expect(provider.istFavorit('a'), isTrue);
  });

  test('ein neuer Favorit steht sofort vorn und landet auf dem Server', () async {
    await provider.laden();
    await provider.umschalten('c');

    expect(provider.ids, ['c', 'a', 'b']);
    expect(api.aufDemServer, ['c', 'a', 'b']);
  });

  test('ein zweiter Tipp nimmt den Favoriten wieder heraus', () async {
    await provider.laden();
    await provider.umschalten('a');

    expect(provider.ids, ['b']);
    expect(api.aufDemServer, ['b']);
  });

  test('merken() nimmt einen vorhandenen Favoriten nicht wieder heraus', () async {
    await provider.merken('a');

    expect(provider.ids, ['a', 'b']);
    expect(api.aufDemServer, ['a', 'b']);
  });

  test('merken() lädt die Liste und fügt ein neues Produkt hinzu', () async {
    await provider.merken('c');

    expect(provider.ids, ['c', 'a', 'b']);
    expect(api.aufDemServer, ['c', 'a', 'b']);
  });

  test('merken() tut nichts mehr, wenn währenddessen abgemeldet wurde', () async {
    api.haeltAbrufAn = Completer<void>();
    final vorgang = provider.merken('c');
    provider.leeren();
    api.haeltAbrufAn!.complete();
    await vorgang;

    expect(provider.ids, isNull);
    expect(api.aufDemServer, ['a', 'b']);
  });

  test('der erste Tipp lädt die Liste, falls sie noch fehlt', () async {
    await provider.umschalten('c');

    expect(provider.ids, ['c', 'a', 'b']);
  });

  test('lehnt der Server ab, wird die Änderung zurückgenommen', () async {
    await provider.laden();
    api.lehntAb = true;

    await expectLater(provider.umschalten('c'), throwsA(isA<ApiFehler>()));
    expect(provider.ids, ['a', 'b']);

    // Ein abgelehntes Entfernen stellt den Eintrag an seinem alten Platz wieder her
    await expectLater(provider.umschalten('b'), throwsA(isA<ApiFehler>()));
    expect(provider.ids, ['a', 'b']);
  });

  test('eine währenddessen geladene Liste überschreibt einen frischen Favoriten nicht', () async {
    await provider.laden();

    api.haeltAbrufAn = Completer<void>();
    final abruf = provider.laden(); // der Server antwortet mit dem alten Stand a, b
    await provider.umschalten('c');
    api.haeltAbrufAn!.complete();
    await abruf;

    expect(provider.ids, ['c', 'a', 'b']);
  });

  test('nach dem Abmelden bleibt nichts zurück - auch keine verspätete Antwort', () async {
    api.haeltAbrufAn = Completer<void>();
    final abruf = provider.laden();
    provider.leeren();
    api.haeltAbrufAn!.complete();
    await abruf;

    expect(provider.ids, isNull);
    expect(provider.istFavorit('a'), isFalse);
  });

  test('meldet sich das nächste Konto an, bevor die alte Antwort da ist, lädt es selbst', () async {
    final sperre = api.haeltAbrufAn = Completer<void>();
    final alterAbruf = provider.laden();
    provider.leeren();

    // Das nächste Konto hat eine andere Merkliste
    api.haeltAbrufAn = null;
    api.aufDemServer = ['x'];
    await provider.laden();
    sperre.complete();
    await alterAbruf;

    expect(api.abrufe, 2);
    expect(provider.ids, ['x']);
  });

  test('gleichzeitige Aufrufe von laden() teilen sich eine Anfrage', () async {
    await Future.wait([provider.laden(), provider.laden()]);

    expect(api.abrufe, 1);
  });
}
