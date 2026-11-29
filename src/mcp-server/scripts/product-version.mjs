import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";

const version = readFileSync(new URL("../../../VERSION", import.meta.url), "utf8").trim();
if (!/^\d+\.\d+\.\d+(-dev)?$/.test(version)) throw new Error("Invalid product VERSION");
mkdirSync(new URL("../dist/", import.meta.url), { recursive: true });
rmSync(new URL("../dist/scenario.js", import.meta.url), { force: true });
writeFileSync(new URL("../dist/product-version.json", import.meta.url), JSON.stringify(version) + "\n");
