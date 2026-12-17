import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { test } from "node:test";

const bookings = {
  AfkeurBE: 1,
  BestelOntvangstBE: 1,
  HerstelBE: 2,
  NPPReservatieBE: 1,
  NPPUitvoeringBE: 1,
  PakbonFactuurBE: 2,
  PakbonPickBE: 1,
};

for (const [name, docNumbers] of Object.entries(bookings)) {
  test(`${name} uses the V12 artlog document-number formatter`, async () => {
    const source = await readFile(new URL(`../src/Luna/BusinessLogic/${name}.cls`, import.meta.url), "utf8");
    assert.doesNotMatch(source, /"999,9999"/, "Locale-specific artlog number picture");
    assert.equal([...source.matchAll(/\bArtlogDocnr:Format\(/g)].length, docNumbers);
  });
}
