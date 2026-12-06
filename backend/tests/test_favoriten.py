"""
Merkliste: Favoriten gehören zu einem Konto, liegen in der Datenbank und
verschwinden mit dem Konto.
"""

import uuid

from app.core.datenbank import verbinden
from app.dao.favorit_dao import FavoritDAO


def _merken(client, header, produkt):
    return client.put(f"/api/favoriten/{produkt['produkt_id']}", headers=header)


def _ids(client, header) -> list[str]:
    antwort = client.get("/api/favoriten", headers=header)
    assert antwort.status_code == 200, antwort.text
    return [p["produkt_id"] for p in antwort.json()]


def _zeilen_in_der_datenbank(benutzer_id: str) -> int:
    db = verbinden()
    try:
        return db.execute(
            "SELECT COUNT(*) FROM favorit WHERE benutzer_id = ?", (benutzer_id,)
        ).fetchone()[0]
    finally:
        db.close()


def test_favoriten_erfordern_eine_anmeldung(client, produkt_anlegen):
    pfad = f"/api/favoriten/{produkt_anlegen()['produkt_id']}"
    assert client.get("/api/favoriten").status_code == 401
    assert client.put(pfad).status_code == 401
    assert client.delete(pfad).status_code == 401


def test_merken_und_abrufen_zuletzt_gemerkte_zuerst(client, kunde, produkt_anlegen):
    erstes, zweites = produkt_anlegen(), produkt_anlegen(preis="50.00", produkt_rabatt="20")
    assert _ids(client, kunde) == []

    assert _merken(client, kunde, erstes).status_code == 204
    assert _merken(client, kunde, zweites).status_code == 204

    favoriten = client.get("/api/favoriten", headers=kunde).json()
    assert [p["produkt_id"] for p in favoriten] == [zweites["produkt_id"], erstes["produkt_id"]]
    # Es sind vollständige Produkte - mit dem vom Server berechneten Preis
    assert favoriten[0]["endpreis"] == 40
    assert favoriten[0]["bezeichnung"] == zweites["bezeichnung"]


def test_merken_und_entfernen_sind_wiederholbar(client, kunde, produkt_anlegen):
    produkt = produkt_anlegen()
    pfad = f"/api/favoriten/{produkt['produkt_id']}"

    assert client.put(pfad, headers=kunde).status_code == 204
    assert client.put(pfad, headers=kunde).status_code == 204
    assert _ids(client, kunde) == [produkt["produkt_id"]]

    assert client.delete(pfad, headers=kunde).status_code == 204
    assert client.delete(pfad, headers=kunde).status_code == 204
    assert _ids(client, kunde) == []


def test_jedes_konto_hat_seine_eigene_liste(client, kunde, mitarbeiter, produkt_anlegen):
    produkt = produkt_anlegen()
    _merken(client, kunde, produkt)

    assert produkt["produkt_id"] not in _ids(client, mitarbeiter)
    # Entfernen wirkt nur auf die eigene Liste
    client.delete(f"/api/favoriten/{produkt['produkt_id']}", headers=mitarbeiter)
    assert _ids(client, kunde) == [produkt["produkt_id"]]


def test_unbekannte_produkte_lassen_sich_nicht_merken(client, kunde):
    assert client.put(f"/api/favoriten/{uuid.uuid4()}", headers=kunde).status_code == 404
    assert client.put("/api/favoriten/keine-uuid", headers=kunde).status_code == 422


def test_aus_dem_shop_genommene_produkte_fehlen_in_der_liste(
    client, kunde, admin, produkt_anlegen
):
    produkt = produkt_anlegen()
    pid = produkt["produkt_id"]
    _merken(client, kunde, produkt)

    def sichtbarkeit(aktiv: bool):
        antwort = client.patch(
            f"/api/produkte/{pid}/sichtbarkeit", headers=admin, json={"produkt_aktiv": aktiv}
        )
        assert antwort.status_code == 200, antwort.text

    sichtbarkeit(False)
    assert _ids(client, kunde) == []
    # Ein deaktiviertes Produkt lässt sich auch nicht neu merken
    assert client.put(f"/api/favoriten/{pid}", headers=kunde).status_code == 404

    # Wieder eingestellt, ist der alte Eintrag wieder da
    sichtbarkeit(True)
    assert _ids(client, kunde) == [pid]


def test_mit_dem_konto_verschwinden_die_favoriten(client, neuer_kunde, produkt_anlegen):
    header, benutzer, _ = neuer_kunde
    _merken(client, header, produkt_anlegen())
    assert _zeilen_in_der_datenbank(benutzer["benutzer_id"]) == 1

    # Ohne Bestellungen wird das Konto wirklich gelöscht - der Favorit darf das nicht blockieren
    assert client.delete("/api/auth/profil", headers=header).status_code == 204
    assert _zeilen_in_der_datenbank(benutzer["benutzer_id"]) == 0


def test_beim_anonymisieren_werden_die_favoriten_entfernt(
    client, neuer_kunde, produkt_anlegen, ohne_demo_modus
):
    header, benutzer, _ = neuer_kunde
    produkt = produkt_anlegen()
    _merken(client, header, produkt)
    bestellung = client.post(
        "/api/bestellungen",
        headers=header,
        json={"positionen": [{"produkt_id": produkt["produkt_id"], "menge": 1}]},
    )
    assert bestellung.status_code == 201, bestellung.text

    # Mit Bestellungen bleibt der Datensatz anonymisiert erhalten - die Merkliste nicht
    assert client.delete("/api/auth/profil", headers=header).status_code == 204
    assert _zeilen_in_der_datenbank(benutzer["benutzer_id"]) == 0



def test_fuer_ein_anonymisiertes_konto_wird_nichts_mehr_gemerkt(
    client, neuer_kunde, produkt_anlegen, ohne_demo_modus
):
    """Ein Merken, das die Anmeldeprüfung noch bestanden hat, kommt nach dem Löschen zu spät."""
    header, benutzer, _ = neuer_kunde
    produkt = produkt_anlegen()
    bestellung = client.post(
        "/api/bestellungen",
        headers=header,
        json={"positionen": [{"produkt_id": produkt["produkt_id"], "menge": 1}]},
    )
    assert bestellung.status_code == 201, bestellung.text
    assert client.delete("/api/auth/profil", headers=header).status_code == 204

    db = verbinden()
    try:
        FavoritDAO(db).hinzufuegen(
            uuid.UUID(benutzer["benutzer_id"]), uuid.UUID(produkt["produkt_id"])
        )
        db.commit()
    finally:
        db.close()

    assert _zeilen_in_der_datenbank(benutzer["benutzer_id"]) == 0
