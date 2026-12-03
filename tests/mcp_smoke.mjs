// End-to-end check of `pxl mcp`: node tests/mcp_smoke.mjs (after odin build src -out:pxl)
// Talks JSON-RPC over stdio like an agent would, in a scratch workspace.
import { spawn, execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, existsSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import assert from "node:assert/strict";

const pxl = resolve(process.argv[2] ?? (process.platform === "win32" ? "pxl.exe" : "pxl"));
const ws = mkdtempSync(join(tmpdir(), "pxl-mcp-"));
const proc = spawn(pxl, ["mcp"], { cwd: ws });
let buf = "";
const waiting = [];
proc.stdout.on("data", (d) => {
  buf += d;
  let nl;
  while ((nl = buf.indexOf("\n")) >= 0) {
    const line = buf.slice(0, nl);
    buf = buf.slice(nl + 1);
    waiting.shift()(JSON.parse(line));
  }
});
let nextId = 1;
const rpc = (method, params) =>
  new Promise((res) => {
    waiting.push(res);
    proc.stdin.write(JSON.stringify({ jsonrpc: "2.0", id: nextId++, method, params }) + "\n");
  });
const tool = async (name, args) => {
  const r = await rpc("tools/call", { name, arguments: args });
  return { error: r.result.isError, text: r.result.content[0].text, content: r.result.content };
};

const init = await rpc("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "smoke", version: "0" } });
assert.equal(init.result.serverInfo.name, "pxl");
proc.stdin.write(JSON.stringify({ jsonrpc: "2.0", method: "notifications/initialized" }) + "\n");

const list = await rpc("tools/list", {});
assert.deepEqual(list.result.tools.map((t) => t.name), ["eval", "look", "tx", "export"]);
const evalDesc = list.result.tools[0].description;
console.log(`tools: 4, eval description ~${Math.round(evalDesc.length / 4)} tokens`);

// create, and read back the grid in the same reply
let r = await tool("eval", { file: "blob.aseprite", code: "sprite 8 8 pico8\nball = circle(4, 4, 3)\nfill ball c\nfill outline(ball) 1" });
assert.equal(r.error, false, r.text);
assert.match(r.text, /OK 4 statements/);
assert.match(r.text, /c=#00e436\[12\]/);

// bare grids: rows only, the same rows as the full grid
r = await tool("look", { file: "blob.aseprite", bare: true });
assert.equal(r.error, false, r.text);
assert.doesNotMatch(r.text, /=#/);
assert.equal(r.text.trim().split("\n").length, 8);
r = await tool("eval", { file: "blob.aseprite", code: "fill rect(0,0,1,1) c\nerase rect(0,0,1,1)", bare: true });
assert.equal(r.error, false, r.text);
assert.match(r.text, /Layer 1 f0: 1 px, 1 px erased/);
assert.doesNotMatch(r.text, /=#/);

// regions persist across calls within a session
r = await tool("eval", { file: "blob.aseprite", code: "fill ball - shift(ball, -2, -2) 3" });
assert.equal(r.error, false, r.text);

// an error changes nothing and points at the spot
const before = readFileSync(join(ws, "blob.aseprite"));
r = await tool("eval", { file: "blob.aseprite", code: "fill ball 2\nfill bal 1" });
assert.equal(r.error, true);
assert.match(r.text, /line 2:6: unknown region 'bal' \(did you mean 'ball'\?\)/);
assert.match(r.text, /\^/);
assert.deepEqual(readFileSync(join(ws, "blob.aseprite")), before);

// undo the shading eval
r = await tool("tx", { file: "blob.aseprite", op: "undo" });
assert.equal(r.error, false, r.text);
r = await tool("look", { file: "blob.aseprite" });
assert.doesNotMatch(r.text, /3=#/);

// snapshots
await tool("tx", { file: "blob.aseprite", op: "snap", tag: "clean" });
await tool("eval", { file: "blob.aseprite", code: "erase all()" });
r = await tool("tx", { file: "blob.aseprite", op: "restore", tag: "clean" });
assert.equal(r.error, false, r.text);
r = await tool("look", { file: "blob.aseprite" });
assert.match(r.text, /c=#00e436/);

// png look returns an image
r = await tool("look", { file: "blob.aseprite", mode: "png" });
assert.equal(r.content[1].type, "image");
assert.equal(Buffer.from(r.content[1].data, "base64").subarray(1, 4).toString(), "PNG");

// a human edits the file outside pxl (here: pxl CLI standing in for Aseprite) -> reloaded
execFileSync(pxl, ["eval", join(ws, "blob.aseprite"), "-"], { input: "layer human\nfill rect(0,0,2,2) 8\n" });
r = await tool("eval", { file: "blob.aseprite", code: "fill rect(6,6,2,2) 9" });
assert.match(r.text, /reloaded the file/);
r = await tool("look", { file: "blob.aseprite" });
assert.match(r.text, /8=#fff1e8/, "the human's pixels survived");
assert.match(r.text, /9=#ff004d/, "and the agent's edit applied on top");

// export
r = await tool("export", { file: "blob.aseprite", out: "blob.gif", scale: 4 });
assert.equal(r.error, false, r.text);
assert.ok(existsSync(join(ws, "blob.gif")));

// a rebuild with new: true leaves no .bak; a scaled sheet's atlas is in the sheet's pixels
execFileSync(pxl, ["eval", join(ws, "walk.aseprite"), "-", "--new"], { input: "sprite 4 4 pico8\nfill rect(0,0,2,2) 8\n" });
r = await tool("eval", { file: "walk.aseprite", code: "sprite 4 4 pico8\nfill rect(0,0,2,2) 9\nframe 1 from 0", new: true });
assert.equal(r.error, false, r.text);
assert.equal(existsSync(join(ws, "walk.aseprite.bak")), false);
r = await tool("export", { file: "walk.aseprite", out: "walk.png", scale: 4 });
assert.equal(r.error, false, r.text);
const atlas = JSON.parse(readFileSync(join(ws, "walk.json"), "utf8"));
assert.deepEqual(atlas.frames[1].frame, { x: 16, y: 0, w: 16, h: 16 });
assert.deepEqual([atlas.meta.size, atlas.meta.scale], [{ w: 32, h: 16 }, "4"]);

// def + for in one eval; an error inside a def points at the body line and names the call
r = await tool("eval", { file: "walk.aseprite", code: "def dot xx\n  fill rect(xx, 0, 1, 1) 8\nend\nfor ii in 0..3\n  dot ii\nend", bare: true });
assert.equal(r.error, false, r.text);
assert.match(r.text, /^8888$/m);
r = await tool("eval", { file: "walk.aseprite", code: "def dot xx\n  fill rect(xx, 0, 1, 1) z\nend\ndot 1" });
assert.equal(r.error, true);
assert.match(r.text, /line 2:26: .* \(in dot, called on line 4\)\n {4}fill rect\(xx, 0, 1, 1\) z\n {27}\^/);

// sandbox
r = await tool("eval", { file: "../escape.aseprite", code: "sprite 4 4" });
assert.equal(r.error, true);
assert.match(r.text, /outside the workspace/);
r = await tool("export", { file: "blob.aseprite", out: resolve(ws, "..", "escape.gif") });
assert.equal(r.error, true);
assert.match(r.text, /outside the workspace/);

// a symlink inside the workspace can't lead out of it (creating links needs extra rights on Windows)
if (process.platform !== "win32") {
  const outside = mkdtempSync(join(tmpdir(), "pxl-outside-"));
  symlinkSync(outside, join(ws, "out"));
  for (const [name, args] of [
    ["eval", { file: "out/x.aseprite", code: "sprite 4 4" }],
    ["export", { file: "blob.aseprite", out: "out/x.gif" }],
    ["look", { file: "out/x.aseprite" }],
    ["tx", { file: "out/x.aseprite", op: "list" }],
  ]) {
    r = await tool(name, args);
    assert.equal(r.error, true, r.text);
    assert.match(r.text, /symlink out/);
  }
  assert.equal(existsSync(join(outside, "x.aseprite")) || existsSync(join(outside, "x.gif")), false);
}

// the pixel-art skill ships inside the server as resources
const res = await rpc("resources/list", {});
assert.ok(res.result.resources.some((x) => x.uri === "pxl://skill/SKILL"));
const doc = await rpc("resources/read", { uri: "pxl://skill/craft" });
assert.match(doc.result.contents[0].text, /^# /);

proc.stdin.end();
console.log("mcp smoke: all checks passed");
