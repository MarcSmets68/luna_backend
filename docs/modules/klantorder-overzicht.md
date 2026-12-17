# Klantorderoverzicht (week 52-1)

Read-only authenticated GET under `/web/rapportage/klantorders/{lijst}`.
The existing `Luna.Web.RapportageHandler: /rapportage` mapping covers these
subpaths. All database reads are `NO-LOCK`. This is not the mutating V12
afhaallijst workflow or an invoice eligibility check.

| Lijst | Optional filters | Source and totals |
| --- | --- | --- |
| `open` | `klnr`, `plaatsingWijze`, `voorzetsel` | `LstBon3.w`: V/B orders with deliverable article lines. Prefix selects the order, not individual output lines. Subtotals by order. |
| `levertijden` | `klnr`, `plaatsingWijze`, `datumTot` | `LstBon4.w`: nonzero `bonlijn.besteld`; `bonlijn.lev-dat` is the delivery date, not an inferred promise. Supplier/purchase-order ordering with legacy first purchase-line match (not necessarily unique). No amount total. |
| `nog-af-te-halen` | `klnr`, `datumVan`, `datumTot` | `LstAfhalen.w`: slips not picked up and not D. Sums stored `pakbon.b-bedrag` by customer number. The pakbon link opens line detail. |
| `te-factureren` | `klnr`, `datumVan`, `datumTot`, `gevalideerd=true` | `LstTeFact.w`: V/B slips, excluding D and subtotal lines; sum by slip customer name. V12's optional dynamic predicate says `pakbon.validate`; use the actual schema field `pakbon.validatie`. |

Dates are ISO YYYY-MM-DD, inclusive; unknown dates are not replaced by
estimates. Line amounts for open and to invoice are `te-leveren * (vprijs *
(1 - korting / 100))`; the ABL sum is not built from rounded display rows.
Pickup's stored gross amount is not interchangeable with the line totals.

The response contains `items`, `groepen` (group key and amount),
`aantal` (row count), `totaal` (null for `levertijden`), and `hasMore`.
The default page is 1 with 25 rows; `pageSize` can be 1–100. Group and
overall totals always cover the full filtered selection. `alles=true`
returns all filtered rows in one response for CSV export; use filters for
large extracts. Detail route references are only included where sourced.

## Read-only check on MarcTest / LunaNew 4500

At the approved slot, verify the active MarcTest agent's `agentStartupParam`
targets only `LunaNew -H lhdc01 -S 4500`. Compile the candidate with
`scripts/compile.ps1` and use the approved test deployment procedure.
Use an existing test session token in `LUNA_READ_TOKEN`; do not create a
session as part of the comparison. The comparator performs only GETs and
stops if the document write flags are not all off.

From the candidate repo on LH-BART, run these commands with a test customer
and dates chosen from the test data (use `0|?|?|||false` for the unfiltered run):

```powershell
$source = (Resolve-Path .\docs\modules\klantorder-overzicht-4500.p).Path
$out = Join-Path $env:TEMP 'klantorder-overzicht-4500.tsv'
$sampleKlnr = 1       # Replace with the chosen test customer number.
$from = '2026-12-01'
$through = '2026-12-31'
& "$env:DLC\bin\_progres.exe" -b -p $source -param "$out|$sampleKlnr|$from|$through|||true" -db LunaNew -H lhdc01 -S 4500 -N TCP -d ymd -cpinternal UTF-8 -cpstream UTF-8
if ($LASTEXITCODE) { throw "Reference ABL failed ($LASTEXITCODE)" }
.\docs\modules\klantorder-overzicht-4500.ps1 -Reference $out -Klnr $sampleKlnr -DatumVan $from -DatumTot $through -Gevalideerd
```

Repeat with validation off and with a placement method/article prefix if
present in the sample. For the V12 toggle spelling, compare the validated
rows to the documented schema predicate and record whether V12's original
`QUERY-PREPARE` accepts `pakbon.validate` at the slot. Capture the authenticated
browser views and CSV from the same filters. Do not invoke any write action.
