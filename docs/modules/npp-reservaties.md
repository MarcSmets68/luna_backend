# NPP werkvloerreservaties — 2C

- `NPPReservatieDetail.w:2679–2736` → `NPPReservatieBE:ProcessScan`: only a full
  scan is committed. A positive pick updates effective balance and flag, not
  the separate order reservation buckets. A return books article stock and
  a V/RETOUR log atomically. Numbering is last artlog per article + 1, with
  both the article and last log record locked.
- `NPPReservatieSikta.w:2197–2220` and
  `NPPReservatieSiktaEffectief.w:1304–1374` → explicit Sikta/FUR stock
  variant, and simple Sikta article lines from the detail variant. Partial
  legacy returns are rejected: never credit the whole negative line again.
- The browser holds scans until explicit confirmation; cancelling a scan
  does not persist anything, and navigating away never books stock. The
  standard `nummer-aantal` label can identify the article; its encoded
  quantity does not replace the operator's count of the full open balance.
  A label prefix is matched by article number, not by barcode or subcode.
  The writer locks the existing bon and exact bon/lijn without waiting and
  refuses legacy claims; no persistent application claim is installed.
  The signed final balance on `gereserv-bevestigd` is written in the same
  transaction as the pick. Retries with the same target cannot book it twice.
- The worklist only displays correction records flagged `sw-delete`. The
  correction/delete booking, component/production work (DB-04/05/06),
  linked-component selection, printing, location, time tracking (DB-13),
  montage undo and screen-state persistence remain in LunaV12. No new audit,
  inkoop, lak, status-stamp or QC effects are introduced.

Before enabling: verify flag-off and authorization; normal and Sikta stock
pick/return, simple Sikta parts, retry, stale or incomplete counts, group
isolation, 409 during a V12 claim and an ABL lock, and rollback of stock,
line, and log on a test-only conflict. Compare the records to legacy on
isolated test data. Do not use production or shared live selections.
