"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");

assert.ok(Number(process.versions.node.split(".")[0]) >= 22, "Use Node.js 22 or later");

const context = { window: {} };
vm.runInNewContext(fs.readFileSync("docs/data.js", "utf8"), context);
const data = context.window.benchmarkAudit;
assert.deepEqual(Object.keys(data).sort(), [
  "defaultCompareDirection", "defaultDirection", "defaultRadius", "defaultTarget",
  "directions", "nominal", "scenarios", "targets",
], "The explorer payload should contain only chart data");
const path = (target, direction, radius, method) =>
  [target, direction, Number(radius).toFixed(2), method].join("/");
const chartMethods = ["independent", "oracle", "robust"];
const intervals = new Map();

function readGeneratedTable(file) {
  // These generated tables have numeric fields and identifiers without commas.
  const lines = fs.readFileSync(file, "utf8").trimEnd().split(/\r?\n/);
  const cells = (line) => line.split(",").map(field => field.replace(/^"|"$/g, ""));
  const columns = cells(lines.shift());
  return lines.map(line => {
    const values = cells(line);
    assert.equal(values.length, columns.length, file);
    return Object.fromEntries(columns.map((name, index) => [name, values[index]]));
  });
}

function compare(actual, expected, description) {
  assert.notEqual(expected, "");
  const reference = Number(expected);
  assert.ok(Number.isFinite(actual) && Number.isFinite(reference), description);
  assert.ok(Math.abs(actual - reference) <= 5e-13 * Math.max(1, Math.abs(reference)),
    description + ": " + actual + " vs " + reference);
}

for (const target of data.targets) {
  assert.deepEqual(Object.keys(target).sort(), ["id", "label"], "Unused target fields");
}
for (const item of data.scenarios) {
  assert.deepEqual(Object.keys(item).sort(),
    ["direction", "guaranteedGain", "independentGain", "intervals", "oracleGain", "r", "target"],
    "Unused scenario fields");
  assert.deepEqual(Object.keys(item.intervals).sort(), chartMethods, "Only plotted intervals belong in the payload");
  for (const [method, interval] of Object.entries(item.intervals)) {
    assert.deepEqual(Object.keys(interval).sort(), ["analyticCertain", "coverage"], "Unused interval fields");
    const key = path(item.target, item.direction, item.r, method);
    assert.ok(!intervals.has(key), "Duplicate explorer row: " + key);
    intervals.set(key, {item, interval});
  }
}

const frontier = readGeneratedTable("validation/frontier.csv")
  .filter(row => chartMethods.includes(row.method));
assert.equal(intervals.size, frontier.length);
const mappings = [
  ["independentGain", "independent_gain"],
  ["guaranteedGain", "guaranteed_gain"],
  ["oracleGain", "oracle_gain"],
];
const touched = new Set();
for (const row of frontier) {
  const key = path(row.target, row.direction, row.radius, row.method);
  assert.ok(intervals.has(key) && !touched.has(key), key);
  touched.add(key);
  const {item, interval} = intervals.get(key);
  for (const [display, reference] of mappings) {
    compare(item[display], row[reference], key + "/" + display);
  }
  compare(interval.coverage, row.coverage, key + "/plot coverage");
  assert.ok(["TRUE", "FALSE"].includes(row.analytic_certain), key + "/certainty flag");
  assert.equal(interval.analyticCertain, row.analytic_certain === "TRUE", key + "/analytic certainty");
}

console.log("Chart data matches the validation tables. See validation/README.md for sources.");
