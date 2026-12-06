/// Merkliste des angemeldeten Kontos. Die Liste selbst liegt in der Datenbank -
/// hier steht nur, welche Produkte gemerkt sind.
library;

import 'package:flutter/foundation.dart';

import '../core/network/api_client.dart';
import '../services/shop_api.dart';

class FavoritenProvider extends ChangeNotifier {
  FavoritenProvider(this._api);

  final ShopApi _api;

  List<String>? _ids;
  String? _fehler;
  Future<void>? _ladevorgang;

  /// Wird beim Abmelden erhöht: Antworten, die danach noch eintreffen, gehören
  /// zum vorherigen Konto und werden verworfen.
  int _sitzung = 0;

  /// Zählt die Änderungen, damit eine parallel geladene Liste sie nicht überschreibt.
  int _aenderungen = 0;
  final Set<String> _unterwegs = {};

  /// IDs der gemerkten Produkte, zuletzt gemerkte zuerst. `null`, solange nicht geladen.
  List<String>? get ids => _ids;
  String? get fehler => _fehler;

  bool istFavorit(String produktId) => _ids?.contains(produktId) ?? false;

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
    try {
      final produkte = await _api.favoriten();
      if (sitzung != _sitzung) return;
      // Wurde währenddessen ein Herz angetippt, ist die Liste hier schon aktueller
      if (_ids != null && (stand != _aenderungen || _unterwegs.isNotEmpty)) return;
      _ids = [for (final produkt in produkte) produkt.produktId];
      _fehler = null;
    } on ApiFehler catch (fehler) {
      if (sitzung != _sitzung) return;
      _fehler = fehler.nachricht;
    }
    notifyListeners();
  }

  /// Merkt das Produkt oder nimmt es von der Merkliste.
  ///
  /// Das Herz reagiert sofort; lehnt der Server ab, wird die Änderung
  /// zurückgenommen und der [ApiFehler] weitergereicht.
  Future<void> umschalten(String produktId) async {
    if (_ids == null) await laden();
    final ids = _ids;
    if (ids == null) {
      throw ApiFehler(_fehler ?? 'Die Favoriten konnten nicht geladen werden.');
    }
    if (!_unterwegs.add(produktId)) return; // Doppelklick: die erste Anfrage läuft noch

    final sitzung = _sitzung;
    final vorherigerPlatz = ids.indexOf(produktId);
    final merken = vorherigerPlatz < 0;
    _aenderungen++;
    _ids = [
      if (merken) produktId,
      for (final id in ids)
        if (id != produktId) id,
    ];
    notifyListeners();

    try {
      if (merken) {
        await _api.favoritMerken(produktId);
      } else {
        await _api.favoritEntfernen(produktId);
      }
    } on ApiFehler {
      if (sitzung != _sitzung) return;
      final aktuell = [...?_ids]..remove(produktId);
      if (!merken) aktuell.insert(vorherigerPlatz.clamp(0, aktuell.length), produktId);
      _ids = aktuell;
      notifyListeners();
      rethrow;
    } finally {
      _unterwegs.remove(produktId);
    }
  }

  /// Merkt das Produkt, falls es noch nicht auf der Merkliste steht - anders als
  /// [umschalten] nimmt das einen vorhandenen Favoriten nie wieder heraus.
  Future<void> merken(String produktId) async {
    final sitzung = _sitzung;
    if (_ids == null) await laden();
    if (sitzung != _sitzung || istFavorit(produktId)) return;
    await umschalten(produktId);
  }

  /// Beim Abmelden: nichts vom vorherigen Konto behalten.
  void leeren() {
    _sitzung++;
    // Eine noch laufende Anfrage gehört zum alten Konto - das nächste lädt neu
    _ladevorgang = null;
    _ids = null;
    _fehler = null;
    _unterwegs.clear();
    notifyListeners();
  }
}
