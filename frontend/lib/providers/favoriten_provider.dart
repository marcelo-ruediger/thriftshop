/// Merkliste des angemeldeten Kontos. Die Liste selbst liegt in der Datenbank -
/// hier steht der zuletzt vom Server geholte Stand.
library;

import 'package:flutter/foundation.dart';

import '../core/network/api_client.dart';
import '../models/produkt.dart';
import '../services/shop_api.dart';

class FavoritenProvider extends ChangeNotifier {
  FavoritenProvider(this._api);

  final ShopApi _api;

  List<Produkt>? _produkte;
  String? _fehler;
  Future<void>? _ladevorgang;

  /// Wird beim Abmelden erhöht: Antworten, die danach noch eintreffen, gehören
  /// zum vorherigen Konto und werden verworfen.
  int _sitzung = 0;

  /// Zählt Beginn und Ende jeder Änderung. Eine Liste, die vor dem Ende einer
  /// Änderung angefragt wurde, kann älter sein als diese und wird verworfen.
  int _aenderungen = 0;
  final Set<String> _unterwegs = {};

  /// Die gemerkten Produkte, zuletzt gemerkte zuerst. `null`, solange nicht geladen.
  List<Produkt>? get produkte => _produkte;
  String? get fehler => _fehler;

  bool istFavorit(String produktId) =>
      _produkte?.any((produkt) => produkt.produktId == produktId) ?? false;

  /// Lädt die Merkliste vom Server. Mehrere Aufrufe gleichzeitig teilen sich eine Anfrage.
  Future<void> laden() {
    final laufend = _ladevorgang;
    if (laufend != null) return laufend;
    late final Future<void> vorgang;
    vorgang = _laden().whenComplete(() {
      // Nach einem Abmelden kann hier schon die Anfrage des nächsten Kontos stehen
      if (identical(_ladevorgang, vorgang)) _ladevorgang = null;
    });
    return _ladevorgang = vorgang;
  }

  Future<void> _laden() async {
    final sitzung = _sitzung;
    final stand = _aenderungen;
    // Ein neuer Versuch beginnt ohne die Meldung des letzten - sonst bleibt sie
    // stehen, bis die Antwort da ist, und "Erneut versuchen" wirkt wie tot
    if (_fehler != null) {
      _fehler = null;
      notifyListeners();
    }
    try {
      final produkte = await _api.favoriten();
      if (sitzung != _sitzung) return;
      // Wurde währenddessen etwas geändert, ist der Stand hier schon aktueller
      if (stand != _aenderungen || _unterwegs.isNotEmpty) return;
      _produkte = produkte;
    } on ApiFehler catch (fehler) {
      if (sitzung != _sitzung) return;
      _fehler = fehler.nachricht;
    }
    notifyListeners();
  }

  /// Merkt das Produkt ([gemerkt] = `true`) oder nimmt es von der Merkliste.
  ///
  /// Der Aufrufer nennt den gewünschten Zustand, statt umzuschalten: Ein Herz,
  /// das leer gezeichnet war, weil die Liste noch fehlte, darf einen vorhandenen
  /// Favoriten nicht entfernen. Steht das Produkt schon im gewünschten Zustand,
  /// passiert nichts.
  ///
  /// Das Herz reagiert sofort; lehnt der Server ab, wird die Änderung
  /// zurückgenommen und der [ApiFehler] weitergereicht.
  Future<void> setzen(Produkt produkt, {required bool gemerkt}) async {
    final sitzung = _sitzung;
    if (_produkte == null) await laden();
    if (sitzung != _sitzung) return; // inzwischen abgemeldet
    // Ohne Liste und ohne Fehler wurde die Antwort verworfen (siehe [merken]): neu holen
    if (_produkte == null && _fehler == null) {
      await laden();
      if (sitzung != _sitzung) return;
    }
    final liste = _produkte;
    if (liste == null) {
      throw ApiFehler(_fehler ?? 'Die Favoriten konnten nicht geladen werden.');
    }
    final id = produkt.produktId;
    final platz = liste.indexWhere((eintrag) => eintrag.produktId == id);
    if ((platz >= 0) == gemerkt) return;
    if (!_unterwegs.add(id)) return; // Doppelklick: die erste Anfrage läuft noch

    _aenderungen++;
    _produkte = [
      if (gemerkt) produkt,
      for (final eintrag in liste)
        if (eintrag.produktId != id) eintrag,
    ];
    notifyListeners();

    try {
      if (gemerkt) {
        await _api.favoritMerken(id);
      } else {
        await _api.favoritEntfernen(id);
      }
    } on ApiFehler {
      if (sitzung != _sitzung) return;
      final aktuell = [...?_produkte]..removeWhere((eintrag) => eintrag.produktId == id);
      if (!gemerkt) aktuell.insert(platz.clamp(0, aktuell.length), liste[platz]);
      _produkte = aktuell;
      notifyListeners();
      rethrow;
    } finally {
      // Nach einem Abmelden gehören Sperre und Zähler schon dem nächsten Konto
      if (sitzung == _sitzung) {
        _unterwegs.remove(id);
        _aenderungen++;
      }
    }
  }

  /// Merkt ein Produkt, von dem nur die ID bekannt ist - nach dem Anmelden, wenn
  /// ein Gast vorher ein Herz angetippt hat.
  ///
  /// Entscheidet nichts anhand der geladenen Liste: Merken ist auf dem Server
  /// wiederholbar, ein vorhandener Favorit bleibt also in jedem Fall erhalten.
  Future<void> merken(String produktId) async {
    final sitzung = _sitzung;
    await _api.favoritMerken(produktId);
    if (sitzung != _sitzung) return;
    // Eine Liste, die vor dem Merken angefragt wurde, kennt das Produkt evtl. noch
    // nicht: verwerfen lassen, ihr Ende abwarten und danach frisch laden
    _aenderungen++;
    await _ladevorgang;
    if (sitzung != _sitzung) return;
    await laden();
  }

  /// Beim Abmelden: nichts vom vorherigen Konto behalten.
  void leeren() {
    _sitzung++;
    // Eine noch laufende Anfrage gehört zum alten Konto - das nächste lädt neu
    _ladevorgang = null;
    _produkte = null;
    _fehler = null;
    _unterwegs.clear();
    notifyListeners();
  }
}
