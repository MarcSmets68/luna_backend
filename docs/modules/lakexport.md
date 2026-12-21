# Export lak productie

`GET /web/lakproduktie/export` gebruikt de bestaande `/lakproduktie`-mapping
van `Luna.Web.LakproductieHandler`. Het vereist een geldig `X-Auth-Token`
en antwoordt met `LakProductie.csv` (`text/csv; charset=iso-8859-15`, puntkomma,
43 kolommen, `private, no-store`). De uitvoer komt rechtstreeks uit LunaNew,
niet uit de gefilterde en gecachete lakproductielijst. Openstaande bonregels,
productieregels en min-max voorraad komen in die volgorde. Alle DB-lezingen,
ook de sessiecontrole, zijn `NO-LOCK`. Er worden geen orders aangemaakt,
verzendingen geboekt of statussen aangepast.

## Afwijkingen tegenover V12

- Kolom 37 heet `Gereserveerd voorraad` zodat kolom 18 `Gereserveerd` niet
  wordt overschreven. De kolomposities en betekenissen zijn onveranderd.
- Geen brut-keten doorlopen: de V12-toerekening was onbereikbaar en de lus
  kon blijven hangen. De historische directe verkoop en componenttotalen
  veranderen niet.
- Productieregels bepalen `Kleur nog te bepalen` zelf volgens dezelfde
  regels als bonregels, in plaats van de vlag van de laatste bonregel te erven.
  De bestaande niet-LED-conventie (`X`) op bonregels blijft behouden.
- Ontbrekende inkoopkoppelingen krijgen `0`/leeg in plaats van de vorige
  inkooporder. De eerste-koppelingselectie uit V12 blijft behouden.
- Min-max rijen vullen de vijf vergeten artikelvelden uit Week 3 §3.1, punt 2, in: type afwerking,
  LED type, LED kenmerk, voorraadreservering, externe voorraadreservering.
  De rijselectie en het besteladvies (ook nul/negatief) blijven V12.

De CSV behoudt de V12-sessiecodepage ISO-8859-15. CSV-escaping gebeurt met
ABL `EXPORT DELIMITER ";"`.

## Pariteitscontrole op TEST

Gebruik op LH-BART alleen LunaNew TEST op poort **4500**, bij voorkeur vlak
na elkaar om wijzigingen door andere gebruikers uit te sluiten. Draai de
echte V12-export op TEST waar mogelijk. Als de V12-export blijft hangen,
genereer een batch uit de bijbehorende legacy-bronzip:

```powershell
py -3 scripts/lakexport-parity.py generate C:\pad\lunav12-src.zip C:\Temp\V12Lakexport.p
& "$env:DLC\bin\_progres.exe" -b -p C:\Temp\V12Lakexport.p -param C:\Temp\V12LakProductie.csv -db LunaNew -H lhdc01 -S 4500 -N TCP -U ABNA -cpinternal UTF-8 -cpstream UTF-8
py -3 scripts/lakexport-parity.py compare C:\Temp\V12LakProductie.csv C:\Temp\LakProductie.csv
```

Zowel een CSV uit de V12 Windows-app als een CSV uit deze batch is standaard ISO-8859-15.
De vergelijking controleert de 43 kopposities, rijvolgorde, aantallen en
alle waarden buiten de gedocumenteerde afwijkingen. Ze toont aantallen en
numerieke totalen per bron. De batch en beide CSV-bestanden horen niet in git.
