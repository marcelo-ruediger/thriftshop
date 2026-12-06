"""
API-Routen für die Merkliste unter /favoriten.

Favoriten gehören zu einem Konto und liegen in der Datenbank - alle Routen
erfordern eine Anmeldung. Jeder sieht und ändert nur die eigene Liste.
"""

from uuid import UUID

from fastapi import APIRouter, Depends, Response

from app.api.fehler import nicht_gefunden
from app.core.datenbank import get_db
from app.core.sicherheit import aktueller_benutzer
from app.dao.favorit_dao import FavoritDAO
from app.dao.produkt_dao import ProduktDAO
from app.models import Benutzer
from app.schemas import ProduktAusgabe

router = APIRouter(prefix="/favoriten", tags=["Favoriten"])


@router.get("", response_model=list[ProduktAusgabe])
def favoriten_abrufen(benutzer: Benutzer = Depends(aktueller_benutzer), db=Depends(get_db)):
    """Gibt die eigenen Favoriten zurück - zuletzt gemerkte zuerst."""
    return FavoritDAO(db).get_produkte(benutzer.benutzer_id)


@router.put("/{produkt_id}", status_code=204)
def favorit_merken(
    produkt_id: UUID, benutzer: Benutzer = Depends(aktueller_benutzer), db=Depends(get_db)
):
    """Merkt ein Produkt. Wiederholtes Merken ist erlaubt und ändert nichts."""
    produkt = ProduktDAO(db).get_nach_id(produkt_id)
    if not produkt or not produkt.produkt_aktiv:
        raise nicht_gefunden("Produkt")
    FavoritDAO(db).hinzufuegen(benutzer.benutzer_id, produkt_id)
    db.commit()
    return Response(status_code=204)


@router.delete("/{produkt_id}", status_code=204)
def favorit_entfernen(
    produkt_id: UUID, benutzer: Benutzer = Depends(aktueller_benutzer), db=Depends(get_db)
):
    """Nimmt ein Produkt von der Merkliste. War es nicht gemerkt, ändert sich nichts."""
    FavoritDAO(db).entfernen(benutzer.benutzer_id, produkt_id)
    db.commit()
    return Response(status_code=204)
