# SIKTA-configurator

V12-bron: `Update/GetSiktaSpot.w` (opties, artikelcode),
`Update/GetSiktaSamenstelling.p` (heropenen), `Offerte.w`/`Bon.w` (lijnen),
`SiktaControle.p`, `SiktaKleurOnderdelen.p`, `GetSiktaSpotOmschrijving.p`.
Web: `SiktaBE`, `SiktaKleurBE`.

## Regels

- Artikelcode: `TYPE.` + IP + lichtkleur + bundel + `.` + body, hinge, skirt, coat.
  De spot moet als verkoopartikel (led-type `Spot`, led-kenmerk `SIKTA`) bestaan.
- Enkel op een open offerte of bon (`stempel` = `O`, zoals V12 "Verbeter"); anders `409`.
- Lijnen: spot, montage, extra montage, filter, driver; zelfde subgroep en aantal.
- Korting accessoires: offerte K1/K2 = korting van de spot, K3 = 0, K4/K5 =
  documentkorting; bon = korting van de spot. Actieprijs: korting 0.
- Voorgestelde korting bij een nieuwe spot: die van het eerste SIKTA-spotartikel.
- Speciale kleur (`80`): bij bevestigen ontstaat `artikelcode_999999` met eigen
  stuklijst. Met "nog te bepalen" wordt geen variant gemaakt. V12 maakt de
  variant pas bij het bewaren van het document; het web bij het bevestigen.

## Bewuste afwijkingen van V12

- Alleen de opbouwtypes `S40M`, `S40R`, `S40J`, `S50M`, `S50R` en `S50J` (`SCOPE_TYPES`).
  Die hebben dezelfde onderdelen (body, hinge, skirt, coat). De inbouwtypes
  (S35F t.e.m. S95T) hebben cilinders in plaats daarvan en blijven in LunaV12.
- Een filter met meerdere artikels per type geeft een fout; V12 neemt het eerste
  en negeert de IP-waarde.
- Heropenen herkent accessoires ongeacht hun volgorde.
- Een nieuwe configuratie komt achteraan in het document, zonder groep. Er
  worden geen lijnen hernummerd (`bonlijn_productie` verwijst naar `lijnnr`).
- Een bonconfiguratie in een groep met subtotaal kan niet gewijzigd worden.
- Een bonconfiguratie met een leveranciersbestelling (`bonlijn.besteld` of
  `ordlijn`) kan niet gewijzigd worden.
- Een bonconfiguratie met een gedeeltelijk geleverd accessoire kan niet
  gewijzigd worden (de lijn zou verwijderd worden).
- Een nieuwe kleurvariant start zonder voorraad en reservaties; V12 kopieert de
  tellers van de basisspot.
- Een bestaand kleuronderdeel houdt zijn lakcoating; V12 plakt de kleur er bij
  hergebruik opnieuw achter.
- Bevestigen controleert een `token` over documentlijnen en voorstel, tegen
  dubbel opslaan en tussentijdse wijzigingen (geen schemawijziging).

## Niet geverifieerd

Niet gecompileerd en niet tegen `LunaNew` getest. Na te kijken op MarcTest:
opties en labels van de opbouwtypes (S40 en S50 hebben elk eigen montages, filters en extra montages), accessoirekoppelingen, prijzen, kleurvariant,
bon-reservering en `bonlijn_productie`, rollback bij locks.
