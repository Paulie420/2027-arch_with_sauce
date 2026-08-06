// Convert arch-usb-key.md -> arch-usb-key.html for techheart.life.
//
// The site stores Article.content as RAW HTML and renders it with
// dangerouslySetInnerHTML — there is no Markdown parsing at read time. So the
// Markdown has to be converted before it goes into the database.
//
// This uses the EXACT markdown-it configuration from the website's
// prisma/seed.ts, including the custom heading_open rule, so the output is
// byte-for-byte the same shape as every other article on the site and the
// table of contents anchors work.
//
//   node article/build-html.mjs
//
// markdown-it is resolved from the techheart.life checkout, since this project
// has no node_modules of its own. Override the location if yours differs:
//
//   TH_SITE=/path/to/techheart.life node article/build-html.mjs

import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { createRequire } from "node:module";
import { homedir } from "node:os";

// ESM resolves bare imports relative to THIS file, not the working directory,
// so markdown-it has to be required from the site's node_modules explicitly.
const SITE = process.env.TH_SITE ?? join(homedir(), "claude", "techheart.life");
let MarkdownIt;
try {
  MarkdownIt = createRequire(join(SITE, "package.json"))("markdown-it");
} catch {
  console.error(`Could not load markdown-it from ${SITE}.`);
  console.error("Set TH_SITE to your techheart.life checkout, e.g.:");
  console.error("  TH_SITE=~/claude/techheart.life node article/build-html.mjs");
  process.exit(1);
}

const here = dirname(fileURLToPath(import.meta.url));
const SRC = join(here, "arch-usb-key.md");
const OUT = join(here, "arch-usb-key.html");

// ── the website's renderer, copied from prisma/seed.ts ──────────────────────
const mdit = new MarkdownIt({ html: true, linkify: false, typographer: false });

mdit.renderer.rules.heading_open = (tokens, idx) => {
  const titleToken = tokens[idx + 1];
  const title = (titleToken.children ?? []).map((t) => t.content).join("");
  const id = title
    .toLowerCase()
    .replace(/[^\w\s-]/g, "")
    .replace(/\s+/g, "-")
    .replace(/^-+|-+$/g, "");
  return `<${tokens[idx].tag} id="${id}" class="scroll-mt-24">`;
};

const decodeHtmlEntities = (text) =>
  text.replace(/&#(\d+);/g, (_, dec) => String.fromCharCode(Number(dec)));

// ── frontmatter -> form fields, body -> HTML ────────────────────────────────
const raw = readFileSync(SRC, "utf8");
const fm = raw.match(/^---\n([\s\S]*?)\n---\n/);
const meta = {};
if (fm) {
  for (const line of fm[1].split("\n")) {
    const m = line.match(/^(\w+):\s*(.*)$/);
    if (m) meta[m[1]] = m[2].replace(/^["']|["']$/g, "");
  }
}
const body = fm ? raw.slice(fm[0].length) : raw;

// The <h1> is dropped: the site renders Article.title as the page heading, so
// leaving it in the body would show the title twice.
// \s* first: after the frontmatter the body starts with a newline, so an
// anchored /^#/ would not match and the title would render twice.
const withoutH1 = body.replace(/^\s*#\s+.*\n+/, "");

const html = mdit.render(decodeHtmlEntities(withoutH1));
writeFileSync(OUT, html);

const tags = (meta.tags ?? "")
  .replace(/^\[|\]$/g, "")
  .split(",")
  .map((t) => t.trim())
  .filter(Boolean);

console.log(`wrote ${OUT}  (${html.length} bytes)\n`);
console.log("Paste these into /admin/articles/new:\n");
console.log(`  Title    ${meta.title ?? ""}`);
console.log(`  Slug     arch-linux-usb-stick-is-the-key`);
console.log(`  Tags     ${tags.join(", ")}`);
console.log(`  Category linux`);
console.log(`  Content  the contents of arch-usb-key.html`);
