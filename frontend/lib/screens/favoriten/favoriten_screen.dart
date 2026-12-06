/// Merkliste des angemeldeten Kontos: alle Produkte, bei denen das Herz gesetzt ist.
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/design_tokens.dart';
import '../../providers/favoriten_provider.dart';
import '../../widgets/produkt_karte.dart';
import '../../widgets/seiten_inhalt.dart';
import '../../widgets/zustands_anzeigen.dart';

class FavoritenScreen extends StatefulWidget {
  const FavoritenScreen({super.key});

  @override
  State<FavoritenScreen> createState() => _FavoritenScreenState();
}

class _FavoritenScreenState extends State<FavoritenScreen> {
  @override
  void initState() {
    super.initState();
    // Beim Öffnen frisch vom Server holen - die Liste kann auf einem anderen Gerät geändert
    // worden sein. Erst nach dem ersten Frame: laden() benachrichtigt die Zuhörer.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<FavoritenProvider>().laden();
    });
  }

  @override
  Widget build(BuildContext context) {
    final favoriten = context.watch<FavoritenProvider>();
    // Die Produkte kommen mit der Merkliste vom Server - nicht aus dem Katalog, der
    // beim Start der App geladen wurde und neuere Artikel noch nicht kennt
    final produkte = favoriten.produkte;

    Widget inhalt;
    var anzahl = 0;
    if (produkte == null) {
      final fehler = favoriten.fehler;
      inhalt = fehler != null
          ? Hinweisflaeche.fehler(nachricht: fehler, erneutVersuchen: favoriten.laden)
          : const SizedBox(height: 320, child: Ladeanzeige());
    } else {
      anzahl = produkte.length;
      inhalt = produkte.isEmpty
          ? Hinweisflaeche(
              icon: Icons.favorite_border,
              titel: 'Noch keine Favoriten',
              text: 'Tippe bei einem Artikel auf das Herz – dann findest du ihn hier wieder.',
              aktion: () => context.go('/'),
              aktionText: 'Zum Shop',
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                const luecke = Abstand.md + 4;
                final spalten = (constraints.maxWidth / 250).floor().clamp(2, 5);
                final kachel = (constraints.maxWidth - (spalten - 1) * luecke) / spalten;
                return Wrap(
                  spacing: luecke,
                  runSpacing: luecke,
                  children: [
                    for (final produkt in produkte)
                      SizedBox(
                        key: ValueKey(produkt.produktId),
                        width: kachel,
                        // quadratisches Bild + Textbereich + Rahmen
                        height: kachel + ProduktKarte.textHoehe + 2,
                        child: ProduktKarte(produkt),
                      ),
                  ],
                );
              },
            );
    }

    return SeitenInhalt.einfach(
      children: [
        Seitentitel(
          'Meine Favoriten',
          untertitel: anzahl == 0 ? null : '$anzahl Artikel gemerkt',
        ),
        inhalt,
      ],
    );
  }
}
