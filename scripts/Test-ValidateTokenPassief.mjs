import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { test } from "node:test";

test("ValidateToken rejects passive accounts before publishing session context", async () => {
  const source = await readFile(
    process.env.LUNA_AUTH_TEST_SOURCE ?? new URL("../src/Luna/BusinessLogic/AuthBE.cls", import.meta.url),
    "utf8",
  );
  const validateToken = [...source.matchAll(/METHOD PUBLIC LOGICAL ValidateToken\(([\s\S]*?)END METHOD\./g)]
    .map(([, body]) => body)
    .find((body) => /\bINPUT\s+plPruneExpired\b/.test(body));

  assert.ok(validateToken, "ValidateToken overload with expired-token policy");
  assert.match(
    validateToken,
    /IF NOT AVAILABLE gebruiker THEN\s+RETURN FALSE\.\s+IF NOT CanValidateSessionForUser\(gebruiker\.passief\) THEN\s+RETURN FALSE\.\s+ASSIGN\s+pcKode\s*=\s*gebruiker\.kode/,
    "ValidateToken must reject passive accounts before returning the user context",
  );
});
