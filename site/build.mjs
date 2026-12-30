import { cpSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { marked } from "marked";
import { getHeadingList, gfmHeadingId } from "marked-gfm-heading-id";

const REPO = "https://github.com/florianPat/vmm-lab/blob/main/";
const site = new URL(".", import.meta.url);
const out = new URL("_site/", site);

rmSync(out, { recursive: true, force: true });
for (const entry of ["index.html", "docs.html", "windows.html", "style.css", "img", "de"]) {
  cpSync(new URL(entry, site), new URL(entry, out), { recursive: true });
}

marked.use(gfmHeadingId(), {
  walkTokens(token) {
    if (token.type === "link" && !/^(https?:|#|mailto:)/.test(token.href)) token.href = REPO + token.href;
  },
});
const body = marked
  .parse(readFileSync(new URL("../README.md", site), "utf8"))
  .replaceAll("<table>", '<div class="scroll" tabindex="0"><table>')
  .replaceAll("</table>", "</table></div>")
  .replaceAll("<pre>", '<pre tabindex="0">');
const toc = getHeadingList()
  .filter((heading) => heading.level === 2)
  .map((heading) => `<li><a href="#${heading.id}">${heading.text}</a></li>`)
  .join("\n");

// The page frame comes from the guide, so header and footer exist once.
const guide = readFileSync(new URL("docs.html", site), "utf8");
const head = guide
  .slice(0, guide.indexOf('<div class="wrap doc">'))
  .replace(/<title>.*<\/title>/, "<title>Lab notes – Packlama</title>")
  .replace(/(<meta name="description" content=")[^"]*/, "$1Every measurement round of the VM, with method and result.")
  .replace(' aria-current="page"', "")
  .replace('<a href="lab-notes.html"', '<a href="lab-notes.html" aria-current="page"')
  .replace(/href="de\/docs.html"/, 'href="de/index.html"');
const foot = guide.slice(guide.indexOf("</main>"));

writeFileSync(
  new URL("lab-notes.html", out),
  `${head}<div class="wrap doc notes">
<nav class="toc" aria-label="On this page"><details><summary>On this page</summary><ul>
${toc}
</ul></details></nav>
<div>
${body}</div></div>
${foot}`,
);
