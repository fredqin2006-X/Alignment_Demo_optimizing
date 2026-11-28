import { readFileSync } from "node:fs";

export const productVersion: string = JSON.parse(
  readFileSync(new URL("../dist/product-version.json", import.meta.url), "utf8"),
);
