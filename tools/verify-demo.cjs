"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");

const lock = fs.readFileSync("runtime.lock", "utf8").split(/\r?\n/);
const nodeVersion = lock.find(line => line.startsWith("NODE=")).slice(5);
assert.equal(process.versions.node, nodeVersion, "Use the Node version in runtime.lock");

const context = { window: {} };
vm.runInNewContext(fs.readFileSync("docs/data.js", "utf8"), context);
const data = context.window.benchmarkAudit;
const path = (target, direction, radius, method) =>
  [target, direction, Number(radius).toFixed(2), method].join("/");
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

for (const item of data.scenarios) {
  for (const [method, interval] of Object.entries(item.intervals)) {
    const key = path(item.target, item.direction, item.r, method);
    assert.ok(!intervals.has(key), "Duplicate explorer row: " + key);
    intervals.set(key, {item, interval});
  }
}

const frontier = readGeneratedTable("validation/frontier.csv");
assert.equal(intervals.size, frontier.length);
const mappings = [
  ["independentGain", "independent_gain"],
  ["guaranteedGain", "guaranteed_gain"],
  ["oracleGain", "oracle_gain"],
  ["localVariance", "local_variance"],
  ["robustWeight", "robust_weight"],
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
  compare(interval.analyticCoverage, row.coverage, key + "/analytic coverage");
  compare(interval.coverage, row.coverage, key + "/plot coverage");
  compare(interval.length, row.width_people, key + "/width");
  if (row.method === "robust") {
    compare(interval.minCoverage, row.minimum_robust_coverage, key + "/uniform bound");
    compare(interval.lower, row.lower_people, key + "/operational lower bound");
    compare(interval.upper, row.upper_people, key + "/operational upper bound");
  }
}

const simulation = readGeneratedTable("validation/simulation.csv");
assert.equal([...intervals.values()].filter(({interval}) => "simCoverage" in interval).length,
  simulation.length);
for (const row of simulation) {
  const key = path(row.target, row.direction, row.radius, row.method);
  const {interval} = intervals.get(key);
  compare(interval.simCoverage, row.simulated_coverage, key + "/simulated coverage");
  compare(interval.mcse, row.coverage_mcse, key + "/Monte Carlo SE");
  compare(interval.pairedMcse, row.paired_mcse_vs_robust, key + "/paired SE");
  compare(data.replications, row.repetitions, key + "/repetitions");
  compare(data.seed, row.seed, key + "/seed");
}

const margin = readGeneratedTable("validation/published_margins.csv")[0];
compare(data.cchs.benchmark, margin.aggregate, "CCHS aggregate");
compare(data.cchs.regionalSum, margin.regional_sum, "CCHS component sum");
compare(data.cchs.roundingTolerance, margin.rounding_tolerance, "CCHS rounding tolerance");
const acs = readGeneratedTable("validation/acs_design.csv").find(row => row.case === "acs_count");
compare(data.acs.overlap, acs.overlap, "ACS design overlap");
compare(data.acs.diagonalOverlap, acs.overlap_if_only_D_diagonalized, "ACS recomputed overlap");
const message = [
  "Static explorer parity checks passed.",
  frontier.length + " target, direction, radius and interval-method rows matched the R analysis.",
  simulation.length + " simulation rows matched coverage, Monte Carlo errors, seed and replications.",
  "Published CCHS margins and ACS replicate-overlap values matched their validation tables.",
  "The page selects precomputed model output. It does not fit a separate estimator in the browser.",
].join("\n") + "\n";
fs.writeFileSync("validation/demo_checks.txt", message);
process.stdout.write(message);
