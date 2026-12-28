# Gebruikerslijst (Week 4, actie 4-4 lezen)

LunaV12: **Lijsten → Systeem → Gebruikers** (`Lijst/LstGebr.w`, regels
271–274, 374–376 en 404–406 uit het Week 4-contract). De lijst leest alle
gebruikers met `NO-LOCK`, zonder te filteren op actief/passief of de
database te wijzigen. De Web-lijst toont ook niveau, de drie SW-vlaggen en
de status passief. Gebruikers bewerken en badges afdrukken vallen buiten
deze actie.

`GET /web/gebruiker` vereist een geldig `X-Auth-Token`, zonder extra
niveaubeperking. Het resultaat is `{"items":[...]}` en bevat per gebruiker
`kode`, `naam`, `niveau`, `swControle`, `swProductie`, `swPlanning` en
`passief`, gesorteerd op `kode`. Er worden geen wachtwoorden gelezen of
teruggestuurd. De sessiecontrole ruimt geen verlopen sessies op.

Zie het [Bruno-contract](../../bruno/Gebruiker/Get.bru) en de
[401-controle](../../bruno/Gebruiker/MissingAuthToken401.bru).
