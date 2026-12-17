# Open inkoop (week 52-2)

`GET /web/rapportage/open-inkoop` is an authenticated, read-only report under
the existing `Luna.Web.RapportageHandler: /rapportage` mapping. The
[Bruno contract](../../bruno/Rapportage/OpenInkoop.bru) describes the response.
No order writes or settings are exposed. No lak- or productietijdlijsten.

| `mode` | V12 menu source | Selection beyond the common rules |
| --- | --- | --- |
| `open` (default) | `Lijst/LstBestel.w:627–631,657–702` | No balance filter: zero, negative and unknown balances are not removed. |
| `overtijd` | `Lijst/LstBestel2.w:535–543,573–615` | Positive `ordlijn.te-leveren`; optional inclusive bounds on **order.datum**, not a comparison of the line delivery date with today. The optional appendix in `LstBestel.w:560–610,709–710` similarly selects positive balances without a delivery-date predicate. |
| `leverancier` | `Lijst/LstBestel3.w:615–623,649–691` | Same positive balance and inclusive order-date filters, plus optional exact `ordlijn.artnr`. |

All three select order stamps V/B, optional exact `order.levnr` (0 = all),
and child lines by `ordnr` with `ordlijn.stemp <> "D"` and nonempty article
number. They group by supplier and sort by purchase order. The current
supplier name is optional; a missing master record does not exclude rows.
`open` preserves suppliers whose orders contribute no lines, as V12 prints a
zero subtotal; the other two modes omit empty groups.

Only `open` has a V12 money total: sum the unrounded line values
`te-leveren × (vprijs × (1 − korting / 100))` per supplier, not the order
header amount. V12 prints each line's order currency but adds the values
without exchange conversion. The API preserves that subtotal and flags
mixed currencies; it does not produce a cross-supplier total.

`ordlijn.lev-dat` and `te-leveren` are the recorded line date and remaining
balance, not evidence of a supplier promise or a receipt (DB-06).
The report does not infer receipts from cancellations (also DB-15), deduplicate
orders by free-text references (DB-03), or use the ambiguous customer/production
link to join rows (DB-05).
