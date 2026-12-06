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
  bool lehntAbrufAb = false;
  int abrufe = 0;
  int gemerkt = 0;
  int entfernt = 0;

  /// Solange gesetzt, bleibt die nächste Abfrage der Liste offen.
  Completer<void>? haeltAbrufAn;

  /// Solange gesetzt, bleibt das nächste Merken offen (auf dem Server ist es dann schon).
  Completer<void>? haeltMerkenAn;

  @override
  Future<List<Produkt>> favoriten() async {
    abrufe++;
    if (lehntAbrufAb) throw const ApiFehler('Keine Verbindung zum Server');
    final antwort = [for (final id in aufDemServer) produkt(id)];
    await haeltAbrufAn?.future;
    return antwort;
  }

  @override
  Future<void> favoritMerken(String produktId) async {
    gemerkt++;
    if (lehntAb) throw const ApiFehler('Produkt nicht gefunden', status: 404);
    aufDemServer = [produktId, ...aufDemServer.where((id) => id != produktId)];
    await haeltMerkenAn?.future;
  }

  @override
  Future<void> favoritEntfernen(String produktId) async {
    entfernt++;
    if (lehntAb) throw const ApiFehler('Keine Verbindung zum Server');
    aufDemServer = [...aufDemServer]..remove(produktId);
  }
}

void main() {
  late FakeApi api;
  late FavoritenProvider provider;

  List<String>? ids() => provider.produkte?.map((p) => p.produktId).toList();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    api = FakeApi(ApiClient(TokenSpeicher(await SharedPreferences.getInstance())));
    provider = FavoritenProvider(api);
  });

  test('vor dem Laden ist die Liste unbekannt, danach in der Reihenfolge des Servers', () async {
    expect(provider.produkte, isNull);
    expect(provider.istFavorit('a'), isFalse);

    await provider.laden();

    expect(ids(), ['a', 'b']);
    expect(provider.istFavorit('a'), isTrue);
  });

  test('die Liste enthält die Produkte des Servers - auch solche, die der Katalog nicht kennt', () async {
    api.aufDemServer = ['neu-im-shop'];
    await provider.laden();

    expect(provider.produkte!.single.bezeichnung, 'Artikel neu-im-shop');
  });

  test('ein neuer Favorit steht sofort vorn und landet auf dem Server', () async {
    await provider.laden();
    await provider.setzen(produkt('c'), gemerkt: true);

    expect(ids(), ['c', 'a', 'b']);
    expect(api.aufDemServer, ['c', 'a', 'b']);
  });

  test('entfernen nimmt den Favoriten wieder heraus', () async {
    await provider.laden();
    await provider.setzen(produkt('a'), gemerkt: false);

    expect(ids(), ['b']);
    expect(api.aufDemServer, ['b']);
  });

  test('der erste Tipp lädt die Liste, falls sie noch fehlt', () async {
    await provider.setzen(produkt('c'), gemerkt: true);

    expect(ids(), ['c', 'a', 'b']);
  });

  test('ein Tipp auf ein leer gezeichnetes Herz entfernt nie einen vorhandenen Favoriten', () async {
    // Die Liste war noch nicht geladen, das Herz von "a" deshalb leer: Der Tipp heißt "merken"
    await provider.setzen(produkt('a'), gemerkt: true);

    expect(api.entfernt, 0);
    expect(api.gemerkt, 0); // steht schon auf der Liste - nichts zu senden
    expect(ids(), ['a', 'b']);
    expect(api.aufDemServer, ['a', 'b']);
  });

  test('lehnt der Server ab, wird die Änderung zurückgenommen', () async {
    await provider.laden();
    api.lehntAb = true;

    await expectLater(provider.setzen(produkt('c'), gemerkt: true), throwsA(isA<ApiFehler>()));
    expect(ids(), ['a', 'b']);

    // Ein abgelehntes Entfernen stellt den Eintrag an seinem alten Platz wieder her
    await expectLater(provider.setzen(produkt('b'), gemerkt: false), throwsA(isA<ApiFehler>()));
    expect(ids(), ['a', 'b']);
  });

  test('eine währenddessen geladene Liste überschreibt einen frischen Favoriten nicht', () async {
    await provider.laden();

    api.haeltAbrufAn = Completer<void>();
    final abruf = provider.laden(); // der Server antwortet mit dem alten Stand a, b
    await provider.setzen(produkt('c'), gemerkt: true);
    api.haeltAbrufAn!.complete();
    await abruf;

    expect(ids(), ['c', 'a', 'b']);
  });

  test('eine Liste, die vor dem Ende einer Änderung angefragt wurde, wird verworfen', () async {
    await provider.laden();

    api.haeltMerkenAn = Completer<void>();
    final aenderung = provider.setzen(produkt('c'), gemerkt: true);
    await pumpEventQueue();

    // Die Liste wird angefragt, während das Merken läuft, und vom Server noch ohne
    // "c" beantwortet - ihre Antwort kommt aber erst nach der des Merkens an
    api.haeltAbrufAn = Completer<void>();
    final alt = api.aufDemServer;
    api.aufDemServer = ['a', 'b'];
    final abruf = provider.laden();
    await pumpEventQueue();
    api.aufDemServer = alt;

    api.haeltMerkenAn!.complete();
    await aenderung;
    api.haeltAbrufAn!.complete();
    await abruf;

    expect(ids(), ['c', 'a', 'b']);
  });

  test('merken() nimmt einen vorhandenen Favoriten nicht wieder heraus', () async {
    await provider.merken('a');

    expect(api.entfernt, 0);
    expect(ids(), ['a', 'b']);
    expect(api.aufDemServer, ['a', 'b']);
  });

  test('merken() entfernt auch dann nichts, wenn die erste Abfrage scheitert', () async {
    api.lehntAbrufAb = true;
    await provider.laden(); // die Abfrage nach dem Anmelden schlägt fehl
    api.lehntAbrufAb = false;

    await provider.merken('a');

    expect(api.entfernt, 0);
    expect(ids(), ['a', 'b']);
  });

  test('merken() fügt ein neues Produkt hinzu und holt danach die Liste', () async {
    await provider.merken('c');

    expect(ids(), ['c', 'a', 'b']);
    expect(api.aufDemServer, ['c', 'a', 'b']);
  });

  test('merken() verlässt sich nicht auf eine Liste, die vor dem Merken angefragt wurde', () async {
    // Nach dem Anmelden läuft schon eine Abfrage - der Server hat sie ohne "c" beantwortet
    api.haeltAbrufAn = Completer<void>();
    final ersteAbfrage = provider.laden();
    await pumpEventQueue();

    final vorgang = provider.merken('c');
    await pumpEventQueue();
    api.haeltAbrufAn!.complete();
    api.haeltAbrufAn = null;
    await ersteAbfrage;
    await vorgang;

    expect(api.abrufe, 2);
    expect(ids(), ['c', 'a', 'b']);
  });

  test('merken() tut nichts mehr, wenn währenddessen abgemeldet wurde', () async {
    api.haeltMerkenAn = Completer<void>();
    final vorgang = provider.merken('c');
    provider.leeren();
    api.haeltMerkenAn!.complete();
    await vorgang;

    expect(provider.produkte, isNull);
    expect(api.abrufe, 0);
  });

  test('ein Tipp kurz vor dem Abmelden wirkt danach nicht mehr', () async {
    api.haeltAbrufAn = Completer<void>();
    final tipp = provider.setzen(produkt('c'), gemerkt: true); // wartet auf die Liste
    await pumpEventQueue();
    provider.leeren();
    api.haeltAbrufAn!.complete();

    await tipp; // kein Fehler, keine Anfrage
    expect(api.gemerkt, 0);
    expect(provider.produkte, isNull);
  });

  test('eine verspätete Antwort hebt die Doppelklick-Sperre des nächsten Kontos nicht auf', () async {
    await provider.laden();
    api.haeltMerkenAn = Completer<void>();
    final altesKonto = provider.setzen(produkt('c'), gemerkt: true);
    await pumpEventQueue();
    final alteSperre = api.haeltMerkenAn!;

    provider.leeren();
    api.aufDemServer = [];
    await provider.laden();
    api.haeltMerkenAn = Completer<void>();
    final neuesKonto = provider.setzen(produkt('c'), gemerkt: true);
    await pumpEventQueue();

    alteSperre.complete(); // die Antwort für das alte Konto trifft ein
    await altesKonto;
    // Der zweite Tipp des neuen Kontos läuft noch - ein dritter darf nichts senden
    await provider.setzen(produkt('c'), gemerkt: false);
    expect(api.entfernt, 0);

    api.haeltMerkenAn!.complete();
    await neuesKonto;
    expect(ids(), ['c']);
  });

  test('ein neuer Versuch räumt die alte Fehlermeldung sofort weg', () async {
    api.lehntAbrufAb = true;
    await provider.laden();
    expect(provider.fehler, isNotNull);

    api.lehntAbrufAb = false;
    api.haeltAbrufAn = Completer<void>();
    final versuch = provider.laden();
    expect(provider.fehler, isNull); // die Seite zeigt wieder die Ladeanzeige
    api.haeltAbrufAn!.complete();
    await versuch;

    expect(ids(), ['a', 'b']);
  });

  test('nach dem Abmelden bleibt nichts zurück - auch keine verspätete Antwort', () async {
    api.haeltAbrufAn = Completer<void>();
    final abruf = provider.laden();
    provider.leeren();
    api.haeltAbrufAn!.complete();
    await abruf;

    expect(provider.produkte, isNull);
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
    expect(ids(), ['x']);
  });

  test('gleichzeitige Aufrufe von laden() teilen sich eine Anfrage', () async {
    await Future.wait([provider.laden(), provider.laden()]);

    expect(api.abrufe, 1);
  });
}
