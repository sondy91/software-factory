import { execFileSync } from "node:child_process";
import fs from "node:fs/promises";
import path from "node:path";
import { pathToFileURL } from "node:url";
import MarkdownIt from "markdown-it";

const markdown = new MarkdownIt();

function* walk(tokens) {
  for (const token of tokens) {
    yield token;
    if (token.children) yield* walk(token.children);
  }
}

export async function checkDocs(root, files) {
  const errors = [];
  const diagrams = [];
  const sources = [];
  for (const file of files) {
    const fullPath = path.resolve(root, file);
    try {
      await fs.access(fullPath);
    } catch {
      // Git can list tracked files that have just been deleted.
      continue;
    }
    if (file.endsWith(".mmd")) {
      sources.push({ file, content: (await fs.readFile(fullPath, "utf8")).trim() });
    }
    if (!file.endsWith(".md")) continue;
    const tokens = markdown.parse(await fs.readFile(fullPath, "utf8"), {});
    for (const token of walk(tokens)) {
      if (token.type === "fence" && token.info.trim() === "mermaid") {
        diagrams.push({ file, content: token.content.trim() });
      }
      const href = token.attrGet("href") ?? token.attrGet("src");
      if (!href || /^(?:[a-z][a-z0-9+.-]*:|\/\/|#)/i.test(href)) continue;
      let target;
      try {
        target = decodeURIComponent(href.split(/[?#]/, 1)[0]);
      } catch {
        errors.push(`${file}: invalid link encoding: ${href}`);
        continue;
      }
      if (!target) continue;
      const resolved = path.resolve(path.dirname(fullPath), target);
      const relative = path.relative(root, resolved);
      if (relative === ".." || relative.startsWith(`..${path.sep}`)) {
        errors.push(`${file}: local link escapes repository: ${href}`);
        continue;
      }
      try {
        await fs.access(resolved);
      } catch {
        errors.push(`${file}: missing local link: ${href}`);
      }
    }
  }
  for (const source of sources) {
    if (!diagrams.some((diagram) => diagram.content === source.content)) {
      errors.push(`${source.file}: no matching embedded Mermaid block`);
    }
  }
  for (const diagram of diagrams) {
    if (!sources.some((source) => source.content === diagram.content)) {
      errors.push(`${diagram.file}: Mermaid block differs from standalone sources`);
    }
  }
  if (diagrams.length) {
    // Mermaid's sanitizer needs a DOM even when only parsing syntax in Node.
    const { JSDOM } = await import("jsdom");
    const dom = new JSDOM("<!doctype html><html><body></body></html>");
    globalThis.window = dom.window;
    globalThis.document = dom.window.document;
    const { default: mermaid } = await import("mermaid");
    mermaid.initialize({ startOnLoad: false });
    for (const diagram of diagrams) {
      try {
        await mermaid.parse(diagram.content);
      } catch (error) {
        errors.push(`${diagram.file}: invalid Mermaid: ${error.message}`);
      }
    }
    dom.window.close();
  }
  return errors;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const root = execFileSync("git", ["rev-parse", "--show-toplevel"], {
    encoding: "utf8",
  }).trim();
  const files = execFileSync(
    "git",
    ["ls-files", "--cached", "--others", "--exclude-standard", "-z"],
    {
      cwd: root,
      encoding: "utf8",
    },
  )
    .split("\0")
    .filter((file) => file && !file.startsWith("ui/vendor/"));
  const errors = await checkDocs(root, [...new Set(files)]);
  if (errors.length) {
    console.error(errors.join("\n"));
    process.exitCode = 1;
  } else {
    console.log("Local Markdown links, Mermaid syntax, and embedded/source consistency passed.");
  }
}
