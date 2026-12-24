import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { test } from "node:test";

async function readHandler(name, verb) {
  const source = await readFile(new URL(`../src/Luna/Web/${name}Handler.cls`, import.meta.url), "utf8");
  const method = source.match(new RegExp(`METHOD OVERRIDE PROTECTED INTEGER Handle${verb}\\([\\s\\S]*?END METHOD\\.`));
  assert.ok(method, `${name} must handle ${verb}`);
  return method[0];
}

test("GET article availability selects read-only auth before dispatch", async () => {
  const handler = await readHandler("Artikel", "Get");
  assert.match(handler,
    /IF iSegCount EQ 2 THEN\s+cMode = ENTRY\(2, cRemainder, "\/":u\)\.\s+ELSE IF iSegCount EQ 0 THEN\s+cMode = QueryParamHelper:GetQueryValue\(poRequest, "mode":u\)\.\s+IF cMode EQ "beschikbaarheid":u THEN\s+DO:\s+IF NOT AuthGuard:CheckReadOnly\(poRequest\) THEN RETURN 0\.\s+END\.\s+ELSE IF NOT AuthGuard:Check\(poRequest\) THEN\s+RETURN 0\./,
    "Both availability URL forms must bypass the pruning guard used by other article routes");
  assert.equal([...handler.matchAll(/AuthGuard:Check\(/g)].length, 1);
  assert.match(handler, /WHEN "beschikbaarheid":u THEN\s+RETURN HandleGetBeschikbaarheid\(cArtnr\)\./);
});

test("POST pricing calculation selects read-only auth before reading the body", async () => {
  const handler = await readHandler("Pricing", "Post");
  assert.match(handler,
    /IF cRemainder NE "bereken":u AND cRemainder NE "formulier":u THEN\s+DO:\s+IF NOT AuthGuard:Check\(poRequest\) THEN RETURN 0\.[\s\S]*?RETURN 0\.\s+END\.\s+IF NOT AuthGuard:CheckReadOnly\(poRequest\) THEN RETURN 0\./,
    "Only unknown pricing routes may reach the pruning guard");
  assert.equal([...handler.matchAll(/AuthGuard:Check\(/g)].length, 1);
  assert.ok(handler.indexOf("AuthGuard:CheckReadOnly(") < handler.indexOf("GetJsonBody(poRequest)"));
});
