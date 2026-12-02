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
  assert.ok(["TRUE", "FALSE"].includes(row.analytic_certain), key + "/certainty flag");
  assert.equal(interval.analyticCertain, row.analytic_certain === "TRUE", key + "/analytic certainty");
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
const countyCorrelation = data.acs.checks.find(item => item.label === "Maximum absolute county error correlation");
assert.ok(countyCorrelation, "Identify the ACS correlation as a maximum absolute value");
assert.equal(countyCorrelation.value, (100 * Number(acs.max_absolute_area_correlation)).toFixed(2) + "%");
const widths = readGeneratedTable("validation/review_comparisons.csv")
  .filter(row => row.scenario === "default" && row.target === "total");
compare(data.review.restrictedWidth, widths.find(row => row.method === "restricted").width_people, "Restricted width");
compare(data.review.affineWidth, widths.find(row => row.method === "full_affine").width_people, "Full-affine width");
const stressed = readGeneratedTable("validation/review_covariance_stress.csv").find(row =>
  row.target === "total" && row.method === "restricted" && row.truth === "prior_predictive" &&
  Number(row.working_area_error_correlation) === 0);
compare(data.review.wrongCovarianceCoverage, stressed.analytic_coverage, "Coverage under covariance misspecification");
compare(data.review.areaErrorCorrelation, stressed.true_area_error_correlation, "True area-error correlation");
const fixed = readGeneratedTable("validation/conditional_stress.csv").find(row =>
  row.target === "area" && row.truth === "selected_area_plus_15pp" && row.method === "robust");
compare(data.review.fixedTruthCoverage, fixed.analytic_coverage, "Fixed-truth analytic coverage");
const withheld = readGeneratedTable("validation/review_acs_partial.csv").find(row => row.target === "withheld_county");
assert.equal(data.review.partialPartition.county, withheld.withheld_county);
compare(data.review.partialPartition.overlap, withheld.design_overlap, "ACS partial-partition overlap");
compare(data.review.partialPartition.varianceGain, withheld.known_covariance_gain, "ACS partial-partition gain");
const metro = readGeneratedTable("validation/review_acs_metro.csv").find(row => row.target === "delaware_total");
compare(data.review.metro.designOverlap, metro.design_overlap, "Metro design overlap");
compare(data.review.metro.effectiveOverlap, metro.effective_overlap, "Metro effective overlap");
compare(data.review.metro.gain, metro.known_covariance_gain, "Metro variance gain");
const metroCountyPrior = readGeneratedTable("validation/review_acs_metro_prior.csv")
  .find(row => row.outside_prior === "counties" && row.target === "delaware_total");
compare(data.review.metro.countyPriorGain, metroCountyPrior.known_covariance_gain, "Metro county-prior sensitivity");
const outsideComponents = readGeneratedTable("validation/review_acs_metro_components.csv")
  .find(row => row.target === "delaware_total" && row.inputs === "add_outside_counties");
compare(data.review.metro.componentPriorGain, outsideComponents.known_covariance_gain, "Metro outside county inputs");
const overlapSplits = readGeneratedTable("validation/review_acs_metro_calibration.csv")
  .filter(row => row.evaluation !== "full_release" && row.target === "delaware_total" && row.rule === "measured");
const splitCoverage = (names) => overlapSplits.filter(row => names.includes(row.evaluation))
  .map(row => Number(row.analytic_coverage));
const alternating = splitCoverage(["odd_to_even", "even_to_odd"]);
const blocked = splitCoverage(["first_to_last", "last_to_first"]);
assert.equal(alternating.length, 2, "Two alternating replicate comparisons");
assert.equal(blocked.length, 2, "Two blocked replicate comparisons");
compare(data.review.metro.minimumSplitCoverage,
  Math.min(...alternating), "Metro alternating split-coverage minimum");
compare(data.review.metro.minimumBlockedCoverage, Math.min(...blocked), "Metro blocked split-coverage minimum");
compare(data.review.metro.maximumBlockedCoverage, Math.max(...blocked), "Metro blocked split-coverage maximum");
const message = [
  "Static explorer parity checks passed.",
  frontier.length + " target, direction, radius and interval-method rows matched the R analysis.",
  simulation.length + " simulation rows matched coverage, Monte Carlo errors, seed and replications.",
  "Published CCHS margins and ACS replicate-overlap values matched their validation tables.",
  "Full-affine widths, covariance misspecification and ACS partial-partition summaries matched their validation tables.",
  "Metro overlap, gains under alternative priors and inputs, and both replicate splits matched their validation tables.",
  "The page selects precomputed model output. It does not fit a separate estimator in the browser.",
].join("\n") + "\n";
const reportFile = "validation/demo_checks.txt";
if (process.argv.includes("--write-report")) {
  fs.writeFileSync(reportFile, message);
} else {
  assert.equal(fs.readFileSync(reportFile, "utf8"), message, "The published verification report is stale");
}
process.stdout.write(message);
