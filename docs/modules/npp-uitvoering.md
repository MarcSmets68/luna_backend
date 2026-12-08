# NPP 3A: uitvoering en tijd

- A worklist row and every action use the exact bon, group and line. DB-11
  remains: reject ambiguous inputs where a time event cannot identify a line,
  or one group-level status/QC handover would represent multiple eligible lines.
- The web clock is explicit: Start, Pauze, Herstart (start after a pause), Stop,
  Afgewerkt (Klaar for packaging). Closing the browser is not a business action.
  Zagen changes no stock or production-step marker. V12's temporary check-off,
  printer dialogs and `sysactie` navigation bookkeeping are not replayed.
- Assemblage uses the existing preparation and effective reservation balances;
  reserving and article scanning belong to 2C. It writes step 7, assembly info
  `(0,44)` and `ledmontage`; existing QC still sets the physical montage date
  and hands off to packaging. Packaging writes step 9 and `swEffectief`, not
  delivery documents, inventory or external lak status.
- Sikta/FUR finishes the remaining production balance once, with component
  reservation consumption and article logs in the same transaction. It refuses
  to remove a depleted component linked by an active `ordlijn.volgnr` (DB-05).
  No changes to purchase orders, no assumption that `pbesteld-kl` represents
  confirmed component stock (DB-04). Partial quantity and label/print operations
  are not exposed by the web action. Factory locations are optional slash-separated
  tokens on the bon, never supplier locations.
- Each successful action commits its time and task effects together. Lock
  conflicts fail with 409 rather than skipping rows. Nonempty article keys
  avoid V12's shared empty-article series; a real article lock orders web
  writes, and duplicate allocations surface as conflicts. DB-10/13 still
  apply alongside V12: the DB has no sequence, session identifier or normalized
  elapsed time. The existing time export and its filtering are unchanged.
- The task scan selects a bon/group/line, not the legacy montagebon/box/drawing
  proof scans or individual zaag checks. Validate those shop-floor handoffs and
  print requirements before enabling any operator pilot.

## Test 4500 pilot

Use MarcTest only, with `NPP_UITVOERING_WRITES_ENABLED` unset/false for read
checks. Do not turn it on or submit a live action without Marc's approval of
the exact bon, group, line and action. Verify a lock conflict causes no partial
status, location, stock or time writes; verify one QC handover and that an
active linked BOM component is not deleted. No schema migration.
