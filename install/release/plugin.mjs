/** Builds and publishes the VM package for semantic-release, see install/release.sh. */
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const tarball = (cwd, tag) => join(cwd, "install/dist", `${tag}.tar.gz`);

export function prepare(_config, { nextRelease: { gitTag }, cwd, env }) {
  execFileSync("install/build-bundle.sh", { cwd, env: { ...env, NAME: gitTag }, stdio: "inherit" });
}

export function publish(_config, { nextRelease: { gitTag, notes }, cwd, env }) {
  const file = tarball(cwd, gitTag);
  const sha256 = createHash("sha256").update(readFileSync(file)).digest("hex");
  const notesFile = join(mkdtempSync(join(tmpdir(), "krun-lab-")), "notes.md");
  writeFileSync(notesFile, `${notes.replace(/^#+ .*\n+/, "").trim()}\n\nsha256 of \`${gitTag}.tar.gz\`: \`${sha256}\`\n`);
  const release = ["release", "create", gitTag, file, "--verify-tag", "--latest", "--title", gitTag, "--notes-file", notesFile];
  try {
    execFileSync("gh", release, { cwd, env, stdio: "inherit" });
  } catch (error) {
    console.error(`The tag exists, the release does not. Finish it with:\n  gh ${release.join(" ")}`);
    throw error;
  }
  console.log(`For scripts/vm-bundle.env in the app:\nname=${gitTag}\nsha256=${sha256}`);
}
