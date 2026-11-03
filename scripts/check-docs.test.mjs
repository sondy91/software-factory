import assert from "node:assert/strict";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { checkDocs } from "./check-docs.mjs";

async function fixture(t, files) {
  const root = await fs.mkdtemp(path.join(os.tmpdir(), "factory-docs-"));
  t.after(() => fs.rm(root, { recursive: true, force: true }));
  for (const [name, content] of Object.entries(files)) {
    const file = path.join(root, name);
    await fs.mkdir(path.dirname(file), { recursive: true });
    await fs.writeFile(file, content);
  }
  return root;
}

test("checks reference links and encoded image paths, ignoring code and remote links", async (t) => {
  const files = {
    "README.md":
      "[guide][g]\n\n[g]: docs/guide.md#example\n\n![image](image%20one.svg)\n\n[remote](https://example.com)\n\n```md\n[fake](absent.md)\n```\n",
    "docs/guide.md": "# Example\n",
    "image one.svg": "<svg/>\n",
  };
  const root = await fixture(t, files);
  assert.deepEqual(await checkDocs(root, Object.keys(files)), []);
});

test("rejects missing targets and paths outside the repository", async (t) => {
  const root = await fixture(t, {
    "README.md": "[missing](missing.md)\n[outside](../outside.md)\n",
  });
  const errors = await checkDocs(root, ["README.md"]);
  assert.equal(errors.length, 2);
  assert.match(errors[0], /missing local link/);
  assert.match(errors[1], /escapes repository/);
});

test("detects diagram drift even when both diagrams are syntactically valid", async (t) => {
  const files = {
    "README.md": "```mermaid\nflowchart LR\n A --> B\n```\n",
    "docs/diagram.mmd": "flowchart LR\n A --> C\n",
  };
  const root = await fixture(t, files);
  const errors = await checkDocs(root, Object.keys(files));
  assert.equal(errors.length, 2);
  assert.ok(errors.some((error) => error.includes("differs from standalone")));
});

test("rejects invalid Mermaid even when the embedded and standalone copies match", async (t) => {
  const source = "flowchart LR\n A[unclosed\n";
  const files = { "README.md": `\`\`\`mermaid\n${source}\`\`\`\n`, "docs/diagram.mmd": source };
  const root = await fixture(t, files);
  assert.ok(
    (await checkDocs(root, Object.keys(files))).some((error) => error.includes("invalid Mermaid")),
  );
});

test("accepts synchronized diagrams and deletion of unrelated tracked files", async (t) => {
  const source = "flowchart LR\n A --> B\n";
  const files = { "README.md": `\`\`\`mermaid\n${source}\`\`\`\n`, "docs/diagram.mmd": source };
  const root = await fixture(t, files);
  assert.deepEqual(await checkDocs(root, [...Object.keys(files), "deleted.md"]), []);
});
