/// Herz zum Merken eines Produkts - auf der Produktkarte und der Produktseite.
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/constants/design_tokens.dart';
import '../core/network/api_client.dart';
import '../models/produkt.dart';
import '../providers/auth_provider.dart';
import '../providers/favoriten_provider.dart';
import 'meldungen.dart';

class FavoritKnopf extends StatelessWidget {
  const FavoritKnopf(this.produkt, {super.key, this.groesse = 40});

  final Produkt produkt;

  /// Durchmesser des runden Knopfs.
  final double groesse;

  Future<void> _tippen(BuildContext context) async {
    // Favoriten gehören zu einem Konto: Ohne Anmeldung geht es zum Login und danach
    // zurück. Das Produkt reist in der Adresse mit und wird nach dem Anmelden gemerkt.
    if (!context.read<AuthProvider>().angemeldet) {
      final hier = GoRouterState.of(context).uri.toString();
      meldung(context, 'Melde dich an, um Favoriten zu speichern.');
      context.go(
        Uri(
          path: '/login',
          queryParameters: {'weiter': hier, 'merken': produkt.produktId},
        ).toString(),
      );
      return;
    }
    final favoriten = context.read<FavoritenProvider>();
    // Auf der Favoriten-Seite verschwindet die Karte beim Entfernen sofort - lehnt der
    // Server ab, muss die Meldung trotzdem erscheinen
    final melder = Melder.von(context);
    try {
      // Ein leeres Herz heißt "merken", ein gefülltes "entfernen" - auch wenn die
      // Liste beim Antippen noch gar nicht geladen war
      await favoriten.setzen(produkt, gemerkt: !favoriten.istFavorit(produkt.produktId));
    } on ApiFehler catch (fehler) {
      melder.zeigen(fehler.nachricht, fehler: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gemerkt = context.select<FavoritenProvider, bool>(
      (favoriten) => favoriten.istFavorit(produkt.produktId),
    );

    return IconButton(
      tooltip: gemerkt ? 'Aus den Favoriten entfernen' : 'Zu den Favoriten hinzufügen',
      onPressed: () => _tippen(context),
      isSelected: gemerkt,
      icon: const Icon(Icons.favorite_border),
      selectedIcon: const Icon(Icons.favorite),
      iconSize: groesse * 0.55,
      style: IconButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: 0.92),
        foregroundColor: gemerkt ? AppFarben.terrakotta : AppFarben.tinteGedaempft,
        side: const BorderSide(color: AppFarben.linie),
        shape: const CircleBorder(),
        padding: EdgeInsets.zero,
        fixedSize: Size.square(groesse),
        minimumSize: Size.square(groesse),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}
