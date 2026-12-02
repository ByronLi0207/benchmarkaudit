"use strict";

(() => {
  const data = window.benchmarkAudit;
  const byId = (id) => document.getElementById(id);
  const fill = (id, value) => { byId(id).textContent = value; };
  const finite = (value) => typeof value === "number" && Number.isFinite(value);
  const pct = (value, digits = 2) => finite(value) ? (100 * value).toFixed(digits) + "%" : "—";
  const pp = (value) => (100 * value).toFixed(2) + " pp";
  const decimal = (value, digits = 3) => finite(value) ? value.toFixed(digits) : "—";
  const whole = new Intl.NumberFormat("en-CA", {maximumFractionDigits: 0});
  const number = (value) => finite(value) ? whole.format(value) : "—";
  const methods = [
    ["direct", "Regional direct", "Direct regional estimates, without pooling or a benchmark."],
    ["regional", "Regional model", "Posterior conditioned on the regional estimates."],
    ["independent", "Assume independent", "Joint update with regional-to-benchmark covariance set to zero."],
    ["oracle", "Known covariance", "Joint update using the true covariance from this simulation."],
    ["robust", "Budget-only interval", "Interval based on a worst-case error variance within the overlap budget."]
  ];
  const palette = {
    grid: "#e5e5e5",
    axis: "#777777",
    rule: "#777777",
    main: "#006699",
    reference: "#333333",
    compare: "#949d48"
  };

  if (!data || !Array.isArray(data.scenarios) || data.scenarios.length === 0) {
    fill("loading", "The scenario data could not be loaded. Run the repository's reproduction command to rebuild data.js.");
    return;
  }

  const targets = new Map(data.targets.map((target) => [target.id, target]));
  const directions = new Map(data.directions.map((direction) => [direction.id, direction]));
  const groups = new Map();
  const key = (target, direction) => target + "\u0000" + direction;
  for (const scenario of data.scenarios) {
    const groupKey = key(scenario.target, scenario.direction);
    if (!groups.has(groupKey)) groups.set(groupKey, []);
    groups.get(groupKey).push(scenario);
  }
  for (const group of groups.values()) group.sort((a, b) => a.r - b.r);

  const targetControl = byId("target");
  const directionControl = byId("direction");
  const comparisonControl = byId("comparison");
  const radiusControl = byId("radius");
  const chart = byId("chart");
  const nominal = data.nominal;

  for (const [id, target] of targets) targetControl.add(new Option(target.label, id));
  targetControl.value = targets.has(data.defaultTarget) ? data.defaultTarget : targets.keys().next().value;
  let mode = "coverage";
  let activeGroup;
  let selectedRadius = data.defaultRadius;
  let preferredDirection = data.defaultDirection;
  let preferredComparison = data.defaultCompareDirection || "opposite";

  function configureDirections() {
    const available = [...directions.values()].filter((direction) =>
      groups.has(key(targetControl.value, direction.id)));
    directionControl.replaceChildren(...available.map((direction) => new Option(direction.label, direction.id)));
    directionControl.value = available.some((direction) => direction.id === preferredDirection)
      ? preferredDirection : available[0].id;
    configureComparison();
  }

  function configureComparison() {
    const comparisons = [...directionControl.options].filter((option) => option.value !== directionControl.value);
    comparisonControl.replaceChildren(new Option("No second direction", ""),
      ...comparisons.map((option) => new Option(option.text, option.value)));
    if (comparisons.some((option) => option.value === preferredComparison)) {
      comparisonControl.value = preferredComparison;
    } else if (preferredComparison === directionControl.value) {
      comparisonControl.value = comparisons[0] ? comparisons[0].value : "";
    }
    comparisonControl.disabled = comparisons.length === 0 || mode === "gain";
  }

  function configureRadius() {
    activeGroup = groups.get(key(targetControl.value, directionControl.value));
    const closest = activeGroup.reduce((best, scenario, position) =>
      Math.abs(scenario.r - selectedRadius) < Math.abs(activeGroup[best].r - selectedRadius) ? position : best, 0);
    radiusControl.max = String(activeGroup.length - 1);
    radiusControl.value = String(closest);
    radiusControl.disabled = activeGroup.length < 2;
  }

  function renderTable(intervals) {
    const rows = methods.map(([id, label, description]) => {
      const row = document.createElement("tr");
      row.className = id;
      const method = document.createElement("th");
      method.scope = "row";
      method.textContent = label;
      method.title = description;
      const coverage = document.createElement("td");
      const estimate = document.createElement("strong");
      const item = intervals[id];
      estimate.textContent = pct(item?.analyticCoverage ?? item?.coverage);
      coverage.append(estimate);
      const estimateSim = document.createElement("td");
      estimateSim.textContent = pct(item?.simCoverage);
      const mcse = document.createElement("td");
      mcse.className = "mcse";
      mcse.textContent = finite(item?.mcse) ? pp(item.mcse) : "—";
      mcse.title = "Monte Carlo standard error in percentage points";
      const details = [];
      if (finite(item?.pairedMcse)) details.push("Paired Monte Carlo SE versus budget-only " + pp(item.pairedMcse));
      if (details.length) estimateSim.title = details.join(" · ");
      const width = document.createElement("td");
      width.textContent = number(item?.length);
      if (finite(item?.length)) width.setAttribute("aria-label", number(item.length) + " people");
      row.append(method, coverage, estimateSim, mcse, width);
      return row;
    });
    byId("interval-table").replaceChildren(...rows);
  }

  function makeSvg(tag, attributes, text) {
    const element = document.createElementNS("http://www.w3.org/2000/svg", tag);
    for (const [name, value] of Object.entries(attributes)) element.setAttribute(name, value);
    if (text !== undefined) element.textContent = text;
    return element;
  }

  const coverages = data.scenarios.flatMap((scenario) =>
    [scenario.intervals.independent?.coverage, scenario.intervals.oracle?.coverage]).filter(finite);
  const smallest = coverages.reduce((a, b) => Math.min(a, b), nominal);
  const largest = coverages.reduce((a, b) => Math.max(a, b), nominal);
  const coverageLo = Math.max(0, Math.min(0.90, Math.floor((smallest - 0.001) / 0.05) * 0.05));
  const coverageHi = Math.min(1, Math.max(largest + 0.012, nominal + 0.02));
  const independentCoverage = (row) => row.intervals.independent.coverage;
  const oracleCoverage = (row) => row.intervals.oracle.coverage;
  const independentGain = (row) => row.independentGain;
  const oracleGain = (row) => row.oracleGain;
  const floorGain = (row) => row.guaranteedGain;

  function plot(row, comparator) {
    const width = Math.max(260, Math.round(chart.getBoundingClientRect().width));
    const height = width < 480 ? 250 : 334;
    const bounds = {left: 51, right: width - 15, top: 14, bottom: height - 41};
    const coverageMode = mode === "coverage";
    const series = coverageMode ? [
      {rows: comparator, value: independentCoverage, color: palette.compare, weight: 2, dash: "6 5"},
      {rows: activeGroup, value: oracleCoverage, color: palette.reference, weight: 1.5},
      {rows: activeGroup, value: independentCoverage, color: palette.main, weight: 2.1}
    ] : [
      {rows: activeGroup, value: independentGain, color: palette.reference, weight: 1.5, dash: "5 4"},
      {rows: activeGroup, value: oracleGain, color: palette.compare, weight: 1.8},
      {rows: activeGroup, value: floorGain, color: palette.main, weight: 2.1}
    ];
    const values = series.flatMap((item) => item.rows.map(item.value)).filter(finite);
    const lo = coverageMode ? coverageLo : 0;
    const hi = coverageMode ? coverageHi : Math.min(1, Math.max(0.12, Math.max(...values) * 1.1));
    const step = coverageMode ? 0.05 : hi > 0.40 ? 0.10 : 0.05;
    const yTicks = Array.from({length: Math.floor(1 / step) + 1}, (_, i) => i * step)
      .filter((tick) => tick >= lo - 1e-8 && tick <= hi + 1e-8);
    const px = (radius) => bounds.left + radius * (bounds.right - bounds.left);
    const py = (value) => bounds.bottom - (value - lo) * (bounds.bottom - bounds.top) / (hi - lo);
    chart.setAttribute("viewBox", "0 0 " + width + " " + height);
    chart.style.height = height + "px";
    const description = byId("chart-description");
    description.textContent = coverageMode
      ? "At overlap " + decimal(row.r) + ", the independent interval covers " + pct(independentCoverage(row)) +
        ", and the known covariance interval covers " + pct(oracleCoverage(row)) +
        ". The nominal coverage is " + pct(nominal, 0) + "."
      : "At overlap " + decimal(row.r) + ", the independent claim is " + pct(independentGain(row)) +
        " posterior variance saved, with a whole-budget minimum of " + pct(floorGain(row)) + ".";
    const layers = [];
    for (const tick of yTicks) {
      const isNominal = coverageMode && Math.abs(tick - nominal) < 1e-10;
      layers.push(makeSvg("line", {x1: bounds.left, x2: bounds.right, y1: py(tick), y2: py(tick),
        stroke: isNominal ? palette.rule : palette.grid, "stroke-dasharray": isNominal ? "4 4" : "none"}));
      layers.push(makeSvg("text", {x: bounds.left - 7, y: py(tick) + 4, "text-anchor": "end",
        "font-size": 12, "font-weight": isNominal ? 720 : 450}, pct(tick, 0)));
    }
    layers.push(makeSvg("path", {d: "M" + bounds.left + " " + bounds.top + "V" + bounds.bottom + "H" + bounds.right,
      fill: "none", stroke: palette.axis}));
    const xTicks = width < 430 ? [0, 0.5, 1] : [0, 0.25, 0.5, 0.75, 1];
    for (const tick of xTicks) {
      layers.push(makeSvg("line", {x1: px(tick), x2: px(tick), y1: bounds.bottom, y2: bounds.bottom + 5, stroke: palette.axis}));
      layers.push(makeSvg("text", {x: px(tick), y: bounds.bottom + 19, "text-anchor": "middle", "font-size": 11},
        tick === 0 || tick === 1 ? String(tick) : decimal(tick, 2)));
    }
    const radiusCaption = coverageMode ? "Overlap r along each direction" : "Overlap budget r";
    layers.push(makeSvg("text", {x: (bounds.left + bounds.right) / 2, y: height - 6, "text-anchor": "middle",
      "font-size": 12}, radiusCaption));

    for (const item of series) {
      const points = item.rows.filter((scenario) => finite(item.value(scenario))).map((scenario) =>
        px(scenario.r).toFixed(2) + "," + py(item.value(scenario)).toFixed(2));
      if (points.length) layers.push(makeSvg("path", {d: "M" + points.join("L"), fill: "none", stroke: item.color,
        "stroke-width": item.weight, "stroke-dasharray": item.dash || "none",
        "stroke-linecap": "round", "stroke-linejoin": "round"}));
    }

    const selectedX = px(row.r);
    layers.push(makeSvg("line", {x1: selectedX, x2: selectedX, y1: bounds.top, y2: bounds.bottom,
      "stroke-dasharray": "3 4", stroke: palette.axis}));
    for (const item of series.filter((item) => item.rows === activeGroup && finite(item.value(row)))) {
      layers.push(makeSvg("circle", {cx: selectedX, cy: py(item.value(row)), r: 4.5, fill: item.color,
        stroke: "#ffffff", "stroke-width": 1.25}));
    }
    const alignRight = row.r > 0.78;
    const labelX = selectedX + (alignRight ? -9 : 9);
    const labelValue = coverageMode ? independentCoverage(row) : floorGain(row);
    const pointY = py(labelValue);
    const label = makeSvg("text", {x: labelX, y: pointY - 9, "text-anchor": alignRight ? "end" : "start",
      class: "point-label", stroke: "#ffffff", "stroke-width": 3, "paint-order": "stroke"}, pct(labelValue));
    chart.replaceChildren(description, ...layers, label);

    // Measure the rendered glyphs so the label and its halo stay inside the viewBox.
    const inset = 4;
    if (label.getBBox().y < inset) label.setAttribute("y", pointY + 17);
    const box = label.getBBox();
    const dx = Math.max(inset - box.x, Math.min(0, width - inset - box.x - box.width));
    const dy = Math.max(inset - box.y, Math.min(0, height - inset - box.y - box.height));
    if (dx || dy) label.setAttribute("transform", "translate(" + dx + " " + dy + ")");
  }

  function renderFigureText(row, direction, comparator) {
    const coverageMode = mode === "coverage";
    const alt = comparator.find((scenario) => Math.abs(scenario.r - row.r) < 1e-12);
    const radius = decimal(row.r);
    const title = coverageMode
      ? "The independence interval covers " + pct(independentCoverage(row)) + " at r = " + radius + "."
      : "The minimum gain with known covariance is " + pct(floorGain(row)) + " at r = " + radius + ".";
    fill("coverage-title", title);
    fill("direction-note", coverageMode
      ? "Analytic coverage of nominal " + pct(nominal, 0) + " intervals in a synthetic covariance scenario. " +
        direction.description
      : "Fraction of the regional-only posterior variance saved. " +
        "The minimum varies covariance direction and magnitude within each budget.");
    const otherDirection = alt ? directions.get(alt.direction).label.toLowerCase() : "";
    const result = coverageMode
      ? "With known covariance, coverage is " + pct(oracleCoverage(row)) +
        (alt ? ", and independence in the " + otherDirection + " gives " +
          pct(independentCoverage(alt)) + " coverage." : ".")
      : "At this radius the known-covariance gain in the selected direction is " + pct(oracleGain(row)) + ".";
    fill("current-result", result);
    const lineExplanation = coverageMode
      ? "Blue assumes independence, and the dark line shows the interval using known covariance. " +
        "The gray reference marks the nominal level." +
        (alt ? " The dashed olive line assumes independence in the " + otherDirection + "." : "")
      : "Blue is the minimum over the budget. Olive uses the known covariance in the selected direction. " +
        "The dashed dark line gives the model’s claim under independence.";
    fill("figure-caption", lineExplanation);
  }

  function render() {
    const row = activeGroup[Number(radiusControl.value)];
    const currentTarget = targets.get(row.target);
    const currentDirection = directions.get(row.direction);
    const comparison = groups.get(key(row.target, comparisonControl.value)) || [];
    selectedRadius = row.r;
    const displayRadius = decimal(row.r, 3);
    fill("radius-value", displayRadius);
    radiusControl.setAttribute("aria-valuetext", "Overlap radius " + displayRadius);
    fill("radius-square", pct(row.r * row.r));
    fill("interval-radius", displayRadius);
    fill("target-caption", currentTarget.referenceLabel || currentTarget.label);
    fill("claim", pct(row.independentGain));
    fill("floor", pct(row.guaranteedGain));
    renderFigureText(row, currentDirection, comparison);
    const count = data.replications;
    const simulated = Object.values(row.intervals).some((item) => finite(item?.simCoverage));
    const simulationNote = simulated && finite(count)
      ? " Simulation uses " + number(count) + " matched draws."
      : " Simulation checks are available at selected radii.";
    fill("coverage-note", "Coverage averages over latent targets and sampling errors." + simulationNote);

    const interval = row.intervals.robust;
    const minCoverage = interval?.minCoverage ?? row.robustMinCoverage;
    const robustDetail = finite(minCoverage) ? " Its modeled coverage is at least " + pct(minCoverage, 0) +
      " across the whole budget." : "";
    const weight = interval?.weight ?? row.robustWeight;
    const zeroWeight = finite(weight) && Math.abs(weight) < 1e-10;
    const robustText = zeroWeight
      ? "At this radius the budget-only rule gives the benchmark zero weight." + robustDetail
      : "The budget-only interval chooses a benchmark weight using the radius alone." + robustDetail;
    const observedInterval = finite(interval?.lower) && finite(interval?.upper)
      ? " On the published margins, its interval is " + number(interval.lower) + "–" + number(interval.upper) + " people."
      : "";
    fill("robust-readout", interval ? robustText + observedInterval : "Use the regional model interval when no benchmark covariance is specified.");
    let note = "The variance floor assumes the true covariance is supplied to each joint update.";
    if (finite(currentTarget.cancellationRadius)) {
      const threshold = currentTarget.cancellationRadius;
      note += threshold > 1
        ? " Zero gain is outside the feasible radius for this target."
        : " Gain can first vanish at r = " + decimal(threshold, 4) + ".";
    }
    fill("guarantee-note", note);
    renderTable(row.intervals);
    plot(row, comparison);
  }

  function renderEvidence() {
    if (data.cchs) {
      const cchs = data.cchs;
      const gap = cchs.gap ?? Math.abs(cchs.benchmark - cchs.regionalSum);
      fill("cchs-context", cchs.context || "Adults reporting a very strong or somewhat strong sense of belonging to their local community.");
      fill("cchs-benchmark", number(cchs.benchmark));
      fill("cchs-sum", number(cchs.regionalSum));
      fill("cchs-gap", number(Math.abs(gap)));
      byId("cchs-values").hidden = false;
      const byRounding = finite(cchs.roundingTolerance) && Math.abs(gap) <= cchs.roundingTolerance;
      fill("cchs-note", cchs.note || (byRounding ? "The gap is within rounding tolerance. " : "") +
        "Published intervals anchor the simulation scales. The joint sampling covariance is unspecified.");
    }
    if (!data.acs) return;
    const acs = data.acs;
    byId("acs-card").hidden = false;
    fill("acs-title", acs.label || "U.S. release · Replicate-weight check");
    fill("acs-context", acs.description || "");
    const diagonalNote = finite(acs.diagonalOverlap)
      ? " The diagonal calculation replaces the regional covariance matrix while holding the benchmark variance and cross-covariances fixed."
      : "";
    fill("acs-note", acs.note || (finite(acs.overlap) && acs.overlap > 1 - 1e-9
      ? "The released benchmark is an exact duplicate for this count." : "") + diagonalNote);
    const values = [];
    if (finite(acs.overlap)) values.push({label: "Replicate overlap r", value: decimal(acs.overlap, 5)});
    if (finite(acs.diagonalOverlap)) values.push({label: "Overlap with diagonal D", value: decimal(acs.diagonalOverlap, 5)});
    values.push(...(acs.checks || []));
    const readout = byId("acs-values");
    for (const entry of values) {
      const term = document.createElement("dt");
      const def = document.createElement("dd");
      term.textContent = entry.label;
      def.textContent = entry.value;
      readout.append(term, def);
    }
    if (acs.source) {
      const source = document.createElement("a");
      source.href = typeof acs.source === "string" ? acs.source : acs.source.url;
      source.textContent = acs.source.label || "U.S. Census Bureau source";
      byId("acs-source").append(source);
    }
  }

  function renderArticleSummary(defaultRow) {
    fill("intro-radius", decimal(defaultRow.r, 2));
    const allIntervals = data.scenarios.flatMap((scenario) => Object.values(scenario.intervals));
    const simulated = allIntervals.filter((interval) => finite(interval.simCoverage));
    const maxDiff = Math.max(...simulated.map((interval) =>
      Math.abs(interval.simCoverage - interval.analyticCoverage)));
    fill("validation-results", "The browser data matched " + number(allIntervals.length) +
      " analytic rows and " + number(simulated.length) + " simulated rows. The largest absolute simulated-versus-analytic " +
      "coverage difference was " + (100 * maxDiff).toFixed(3) + " percentage points.");
    const review = data.review;
    const partial = review.partialPartition;
    fill("affine-review", "In the default provincial scenario, the budget-only interval spans " +
      number(review.restrictedWidth) + " people. Allowing all regional coefficients to vary gives a full-affine interval spanning " +
      number(review.affineWidth) + " people at the same worst-case coverage.");
    fill("partial-partition-review", "With " + partial.county + " withheld, the state count has design overlap " +
      decimal(partial.overlap) + " with the remaining counties. Subtracting those counties from the state count recovers the withheld direct count. Adding the state count reduces its posterior variance by " +
      pct(partial.varianceGain) + " relative to using the retained counties alone.");
    fill("covariance-stress-review", "For the provincial total, fitting a diagonal design covariance when the true area-error correlation is " +
      decimal(review.areaErrorCorrelation, 2) + " gives " + pct(review.wrongCovarianceCoverage) +
      " coverage along the specified cancellation direction.");
  }

  targetControl.addEventListener("change", () => {
    configureDirections();
    configureRadius();
    render();
  });
  directionControl.addEventListener("change", () => {
    preferredDirection = directionControl.value;
    configureComparison();
    configureRadius();
    render();
  });
  comparisonControl.addEventListener("change", () => {
    preferredComparison = comparisonControl.value;
    render();
  });
  for (const [id, selectedMode] of [["show-coverage", "coverage"], ["show-gain", "gain"]]) {
    byId(id).addEventListener("change", (event) => {
      if (!event.target.checked) return;
      mode = selectedMode;
      configureComparison();
      render();
    });
  }
  radiusControl.addEventListener("input", render);
  window.addEventListener("resize", render);

  configureDirections();
  configureRadius();
  renderArticleSummary(activeGroup[Number(radiusControl.value)]);
  renderEvidence();
  byId("loading").hidden = true;
  byId("explorer").hidden = false;
  byId("intervals").hidden = false;
  render();
})();
