"""
Datenzugriff für die Tabelle 'favorit' - die Merkliste eines Kontos.
"""

import sqlite3
from uuid import UUID

from app.core.datenbank import jetzt
from app.models import Produkt


class FavoritDAO:
    def __init__(self, db_verbindung: sqlite3.Connection):
        self.db = db_verbindung

    def get_produkte(self, benutzer_id: UUID) -> list[Produkt]:
        """Die Favoriten eines Kontos als Produkte - zuletzt gemerkte zuerst.

        Aus dem Shop genommene Produkte erscheinen nicht; der Eintrag bleibt aber erhalten
        und ist wieder da, sobald das Produkt erneut eingestellt wird.
        """
        zeilen = self.db.execute(
            """
            SELECT p.*, k.kategorie_rabatt, k.steuersatz
            FROM favorit f
            JOIN produkt p ON p.produkt_id = f.produkt_id
            JOIN kategorie k ON k.kategorie_id = p.kategorie_id
            WHERE f.benutzer_id = ? AND p.produkt_aktiv = 1
            ORDER BY f.erstellt_am DESC, f.rowid DESC
            """,
            (benutzer_id,),
        ).fetchall()
        return [Produkt(**zeile) for zeile in zeilen]

    def hinzufuegen(self, benutzer_id: UUID, produkt_id: UUID) -> None:
        """Merkt ein Produkt. Ist es schon gemerkt, ändert sich nichts.

        Das Konto wird in derselben Anweisung geprüft: Wird es zwischen der Anmeldeprüfung
        und diesem Eintrag gelöscht oder anonymisiert (zweiter Tab), bleibt keine Zeile zurück.
        """
        self.db.execute(
            """
            INSERT OR IGNORE INTO favorit (benutzer_id, produkt_id, erstellt_am)
            SELECT benutzer_id, ?, ? FROM benutzer
            WHERE benutzer_id = ? AND passwort_hash != ''
            """,
            (produkt_id, jetzt(), benutzer_id),
        )

    def entfernen(self, benutzer_id: UUID, produkt_id: UUID) -> None:
        self.db.execute(
            "DELETE FROM favorit WHERE benutzer_id = ? AND produkt_id = ?",
            (benutzer_id, produkt_id),
        )

    def alle_entfernen(self, benutzer_id: UUID) -> None:
        """Leert die Merkliste eines Kontos - beim Anonymisieren des Kontos."""
        self.db.execute("DELETE FROM favorit WHERE benutzer_id = ?", (benutzer_id,))
