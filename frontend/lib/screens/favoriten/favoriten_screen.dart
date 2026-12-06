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
        // Die Liste ist da, aber das Aktualisieren beim Öffnen schlug fehl
        if (produkte != null && favoriten.fehler != null)
          _NichtAktuell(erneutVersuchen: favoriten.laden),
        inhalt,
      ],
    );
  }
}


/// Hinweis über der Liste: Sie zeigt den letzten bekannten Stand, nicht den des Servers.
class _NichtAktuell extends StatelessWidget {
  const _NichtAktuell({required this.erneutVersuchen});

  final VoidCallback erneutVersuchen;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: Abstand.md),
      padding: const EdgeInsets.only(left: Abstand.md, right: Abstand.sm),
      decoration: BoxDecoration(
        color: AppFarben.fehlerHell,
        borderRadius: BorderRadius.circular(Rundung.md),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_outlined, size: 20, color: AppFarben.fehler),
          const SizedBox(width: Abstand.sm + 4),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Abstand.sm + 4),
              child: Text(
                'Die Liste konnte nicht aktualisiert werden – du siehst den letzten Stand.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ),
          TextButton(onPressed: erneutVersuchen, child: const Text('Erneut versuchen')),
        ],
      ),
    );
  }
}
