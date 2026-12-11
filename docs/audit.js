"use strict";

(() => {
  const data = window.benchmarkAudit;
  const byId = (id) => document.getElementById(id);
  const fill = (id, value) => { byId(id).textContent = value; };
  const finite = (value) => typeof value === "number" && Number.isFinite(value);
  const pct = (value, digits = 2) => finite(value) ? (100 * value).toFixed(digits) + "%" : "—";
  const analyticPct = (value, certain = false) => {
    const formatted = pct(value);
    return formatted === "100.00%" && certain !== true ? ">99.99%" : formatted;
  };
  const coverageText = (interval) => analyticPct(
    interval?.analyticCoverage ?? interval?.coverage, interval?.analyticCertain);
  const decimal = (value) => finite(value) ? value.toFixed(2) : "—";
  const palette = {
    grid: "#e5e5e5",
    axis: "#777777",
    rule: "#777777",
    main: "#006699",
    reference: "#646464",
    budget: "#212121",
    compare: "#949d48",
    compareLabel: "#5c6530"
  };

  function readTotalInput(id, label) {
    const value = byId(id).value.trim();
    const number = Number(value.replaceAll(",", ""));
    if (!/^[+-]?(?:(?:\d+|[1-9]\d{0,2}(?:,\d{3})+)(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?$/i.test(value) ||
        !finite(number)) {
      throw new Error(label + " needs a number. Use a decimal point and group commas in threes, as in 1,250.5.");
    }
    return number;
  }

  function checkTotal(directTotal, directSe, publishedTotal, publishedSe, radius) {
    // The greatest variance of a weighted total occurs at positive overlap.
    // Scale the standard errors before comparing or squaring them.
    const scale = Math.max(directSe, publishedSe);
    const direct = directSe / scale;
    const published = publishedSe / scale;
    let weight = 0;
    if (direct > radius * published) {
      const variance = (direct - published) ** 2 + 2 * direct * published * (1 - radius);
      weight = published <= radius * direct ? 1 : Math.min(1, direct * (direct - radius * published) / variance);
    }
    const directPart = (1 - weight) * directSe;
    const publishedPart = weight * publishedSe;
    const overlapPart = Math.sqrt(2 * radius) * Math.sqrt(directPart) * Math.sqrt(publishedPart);
    const adoptedSe = Math.hypot(directPart, publishedPart, overlapPart);
    const center = (1 - weight) * directTotal + weight * publishedTotal;
    const margin = 1.959963984540054 * adoptedSe;
    const gap = directTotal - publishedTotal;
    const scaledGap = finite(gap) ? gap / scale : directTotal / scale - publishedTotal / scale;
    const differenceSe = Math.hypot(direct, published, Math.sqrt(2 * radius * direct * published));
    const choice = weight === 0 ? "the direct total" : weight === 1 ? "the benchmark alone" : "a weighted total";
    const verdict = Math.abs(scaledGap) > 3 * differenceSe
      ? "The totals are far apart. Check the period and coverage before choosing a total."
      : gap === 0
        ? "The regional total equals the published total. Check for prior benchmarking. The model selects " + choice + "."
        : "Use " + choice + ".";
    return {verdict, center, lower: center - margin, upper: center + margin,
      reduction: Math.max(0, (directSe - adoptedSe) / directSe)};
  }

  const totalForm = byId("total-form");
  const resultInterval = byId("own-interval");
  totalForm.addEventListener("input", () => {
    resultInterval.hidden = true;
    fill("own-verdict", "");
  });
  totalForm.addEventListener("submit", (event) => {
    event.preventDefault();
    resultInterval.hidden = true;
    try {
      const direct = readTotalInput("own-direct", "Regional total");
      const directSe = readTotalInput("own-direct-se", "Regional standard error");
      const published = readTotalInput("own-benchmark", "Published total");
      const publishedSe = readTotalInput("own-benchmark-se", "Published standard error");
      const radius = readTotalInput("own-radius", "Overlap radius");
      if (directSe <= 0 || publishedSe <= 0) throw new Error("Enter a positive standard error for each total.");
      if (radius < 0 || radius > 1) throw new Error("Enter an overlap radius from 0 to 1.");
      const result = checkTotal(direct, directSe, published, publishedSe, radius);
      const values = [result.center, result.lower, result.upper];
      if (!values.every(finite)) {
        throw new Error("Rescale both totals and standard errors, for example by dividing all four numbers by 1,000.");
      }
      const digits = values.every((value) => Math.abs(value) >= 1000) && result.upper - result.lower >= 1 ? 0 : 2;
      const numberFormat = new Intl.NumberFormat("en-US", {minimumFractionDigits: digits, maximumFractionDigits: digits});
      const readable = (value) => {
        const magnitude = Math.abs(value);
        if (magnitude > 0 && magnitude < 0.01) return value.toPrecision(4);
        if (magnitude >= 1e21) return String(value);
        return numberFormat.format(value === 0 ? 0 : value);
      };
      fill("own-verdict", result.verdict);
      fill("own-center", readable(result.center));
      fill("own-lower", readable(result.lower));
      fill("own-upper", readable(result.upper));
      fill("own-width", result.reduction > 0
        ? "This interval is " + pct(result.reduction) + " narrower than the direct interval."
        : "This interval has the same width as the direct interval.");
      resultInterval.hidden = false;
    } catch (error) {
      fill("own-verdict", error.message);
    }
  });
  byId("own-data").hidden = false;

  if (!data || !Array.isArray(data.scenarios) || data.scenarios.length === 0) {
    fill("loading", "The scenario data did not load. Reload the page. If you are using a local copy, keep data.js in the same folder as index.html.");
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

  const targetOptions = byId("target-options");
  const directionControl = byId("direction");
  const comparisonControl = byId("comparison");
  const radiusControl = byId("radius");
  const chart = byId("chart");
  const nominal = data.nominal;

  let selectedTarget = targets.has(data.defaultTarget) ? data.defaultTarget : targets.keys().next().value;
  for (const [id, target] of targets) {
    const label = document.createElement("label");
    const control = document.createElement("input");
    control.type = "radio";
    control.name = "target";
    control.value = id;
    control.checked = id === selectedTarget;
    label.append(control, target.label);
    targetOptions.append(label);
  }
  let mode = "coverage";
  let activeGroup;
  let selectedRadius = data.defaultRadius;
  let preferredDirection = data.defaultDirection;
  let preferredComparison = data.defaultCompareDirection || "opposite";

  // The two directions coincide for the provincial total in these scenarios.
  const directionForTarget = (id) => selectedTarget === "total" && id === "independence-worst"
    ? "cancellation" : id;

  function configureDirections() {
    const available = [...directions.values()].filter((direction) =>
      directionForTarget(direction.id) === direction.id && groups.has(key(selectedTarget, direction.id)));
    const preferred = directionForTarget(preferredDirection);
    directionControl.replaceChildren(...available.map((direction) => new Option(direction.label, direction.id)));
    directionControl.value = available.some((direction) => direction.id === preferred) ? preferred : available[0].id;
    configureComparison();
  }

  function configureComparison() {
    const comparisons = [...directionControl.options].filter((option) => option.value !== directionControl.value);
    const preferred = directionForTarget(preferredComparison);
    comparisonControl.replaceChildren(new Option("No comparison", ""), ...comparisons.map((option) =>
      new Option(option.text, option.value)));
    if (comparisons.some((option) => option.value === preferred)) {
      comparisonControl.value = preferred;
    } else if (preferred === directionControl.value) {
      comparisonControl.value = comparisons[0] ? comparisons[0].value : "";
    }
    comparisonControl.disabled = comparisons.length === 0 || mode === "gain";
    byId("comparison-settings").hidden = comparisonControl.disabled;
  }

  function configureRadius() {
    activeGroup = groups.get(key(selectedTarget, directionControl.value));
    const closest = activeGroup.reduce((best, scenario, position) =>
      Math.abs(scenario.r - selectedRadius) < Math.abs(activeGroup[best].r - selectedRadius) ? position : best, 0);
    radiusControl.max = String(activeGroup.length - 1);
    radiusControl.value = String(closest);
    radiusControl.disabled = activeGroup.length < 2;
  }

  function makeSvg(tag, attributes, text) {
    const element = document.createElementNS("http://www.w3.org/2000/svg", tag);
    for (const [name, value] of Object.entries(attributes)) element.setAttribute(name, value);
    if (text !== undefined) element.textContent = text;
    return element;
  }

  const coverages = data.scenarios.flatMap(({intervals}) =>
    [intervals.independent, intervals.oracle, intervals.robust].map((interval) => interval?.coverage)).filter(finite);
  const smallest = coverages.reduce((a, b) => Math.min(a, b), nominal);
  const largest = coverages.reduce((a, b) => Math.max(a, b), nominal);
  const coverageLo = Math.max(0, Math.min(0.90, Math.floor((smallest - 0.001) / 0.05) * 0.05));
  const coverageHi = Math.min(1, Math.max(largest + 0.012, nominal + 0.02));
  const independentCoverage = (row) => row.intervals.independent.coverage;
  const oracleCoverage = (row) => row.intervals.oracle.coverage;
  const budgetCoverage = (row) => row.intervals.robust?.coverage;
  const independentGain = (row) => row.independentGain;
  const oracleGain = (row) => row.oracleGain;
  const floorGain = (row) => row.guaranteedGain;

  function plot(row, comparator) {
    const width = Math.max(260, Math.round(chart.getBoundingClientRect().width));
    const compact = width < 480;
    const height = compact ? 268 : 352;
    const bounds = {left: 51, right: width - (compact ? 108 : 156), top: 32, bottom: height - 41};
    const coverageMode = mode === "coverage";
    const covarianceLabel = compact ? "Known cov." : "Known covariance";
    const comparisonDirection = {
      cancellation: "cancel.",
      opposite: "opposite",
      "independence-worst": "worst"
    }[comparator[0]?.direction];
    const comparisonName = (compact ? "Indep., " : "Independent, ") + comparisonDirection;
    const series = coverageMode ? [
      {id: "comparison", label: comparisonName, rows: comparator, value: independentCoverage,
        color: palette.compare, labelColor: palette.compareLabel, weight: 2.0, dash: "6 5"},
      {id: "known-covariance", label: covarianceLabel, rows: activeGroup, value: oracleCoverage,
        color: palette.reference, weight: 2.5, marker: 7.5},
      {id: "budget-only", label: compact ? "Budget-only" : "Budget-only interval", rows: activeGroup,
        value: budgetCoverage, color: palette.budget, weight: 1.9, dash: "7 4", marker: 5.8},
      {id: "independent", label: "Independence", rows: activeGroup, value: independentCoverage,
        color: palette.main, weight: 2.1}
    ] : [
      {id: "independent", label: "Independence", rows: activeGroup, value: independentGain,
        color: palette.reference, weight: 1.5, dash: "5 4"},
      {id: "known-covariance", label: covarianceLabel, rows: activeGroup, value: oracleGain,
        color: palette.compare, labelColor: palette.compareLabel, weight: 1.8},
      {id: "minimum-gain", label: "Minimum gain", rows: activeGroup, value: floorGain,
        color: palette.main, weight: 2.1}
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
    const layers = [];
    for (const tick of yTicks) {
      const isNominal = coverageMode && Math.abs(tick - nominal) < 1e-10;
      layers.push(makeSvg("line", {x1: bounds.left, x2: bounds.right, y1: py(tick), y2: py(tick),
        stroke: isNominal ? palette.rule : palette.grid, "stroke-dasharray": isNominal ? "4 4" : "none",
        class: isNominal ? "nominal-rule" : "grid-rule"}));
      layers.push(makeSvg("text", {x: bounds.left - 7, y: py(tick) + 4, "text-anchor": "end",
        "font-size": 12, "font-weight": isNominal ? 720 : 450}, pct(tick, 0)));
    }
    layers.push(makeSvg("path", {d: "M" + bounds.left + " " + bounds.top + "V" + bounds.bottom + "H" + bounds.right,
      fill: "none", stroke: palette.axis}));
    const xTicks = width < 430 ? [0, 0.5, 1] : [0, 0.25, 0.5, 0.75, 1];
    for (const tick of xTicks) {
      layers.push(makeSvg("line", {x1: px(tick), x2: px(tick), y1: bounds.bottom, y2: bounds.bottom + 5, stroke: palette.axis}));
      layers.push(makeSvg("text", {x: px(tick), y: bounds.bottom + 19, "text-anchor": "middle", "font-size": 11},
        tick === 0 || tick === 1 ? String(tick) : decimal(tick)));
    }
    const radiusCaption = coverageMode ? "Sampling-error overlap r" : "Overlap budget r";
    layers.push(makeSvg("text", {x: (bounds.left + bounds.right) / 2, y: height - 6, "text-anchor": "middle",
      "font-size": 12}, radiusCaption));

    for (const item of series) {
      const points = item.rows.filter((scenario) => finite(item.value(scenario))).map((scenario) =>
        px(scenario.r).toFixed(2) + "," + py(item.value(scenario)).toFixed(2));
      if (points.length) layers.push(makeSvg("path", {d: "M" + points.join("L"), fill: "none", stroke: item.color,
        "data-series": item.id, "stroke-width": item.weight, "stroke-dasharray": item.dash || "none",
        "stroke-linecap": "round", "stroke-linejoin": "round"}));
    }

    const endpoints = series.filter((item) => item.rows.length).map((item) => ({
      ...item, end: item.rows[item.rows.length - 1]
    })).filter((item) => finite(item.value(item.end)))
      .map((item) => ({...item, y: py(item.value(item.end))})).sort((a, b) => a.y - b.y);
    const rowGap = 17;
    let previous = bounds.top - rowGap;
    endpoints.forEach((item, index) => {
      const lowest = bounds.bottom - rowGap * (endpoints.length - index - 1);
      const baseline = Math.max(previous + rowGap, Math.min(lowest, item.y + 4));
      layers.push(makeSvg("line", {x1: px(item.end.r), x2: bounds.right + 5,
        y1: item.y, y2: baseline - 4, stroke: item.color, "stroke-width": 1}));
      layers.push(makeSvg("text", {x: bounds.right + 8, y: baseline, class: "series-label",
        "data-series": item.id, style: "fill: " + (item.labelColor || item.color)}, item.label));
      previous = baseline;
    });

    const selectedX = px(row.r);
    layers.push(makeSvg("line", {x1: selectedX, x2: selectedX, y1: bounds.top, y2: bounds.bottom,
      "stroke-dasharray": "3 4", stroke: palette.axis}));
    for (const item of series.filter((item) => item.rows === activeGroup && finite(item.value(row)))) {
      layers.push(makeSvg("circle", {cx: selectedX, cy: py(item.value(row)), r: item.marker || 4.0, fill: item.color,
        "data-series": item.id, stroke: "#ffffff", "stroke-width": 1}));
    }
    const labelValue = coverageMode ? independentCoverage(row) : floorGain(row);
    const label = makeSvg("text", {x: selectedX, y: 14, "text-anchor": "middle", class: "point-label"},
      coverageMode ? coverageText(row.intervals.independent) : pct(labelValue));
    chart.replaceChildren(byId("chart-description"), ...layers, label);
  }

  function render() {
    const row = activeGroup[Number(radiusControl.value)];
    const direction = directions.get(row.direction);
    const comparison = groups.get(key(row.target, comparisonControl.value)) || [];
    const coverageMode = mode === "coverage";
    selectedRadius = row.r;
    const displayRadius = decimal(row.r);
    fill("radius-value", displayRadius);
    radiusControl.setAttribute("aria-valuetext", "Overlap radius " + displayRadius);
    fill("radius-square", pct(row.r * row.r));
    const sharedDirectionNote = row.target === "total" && row.direction === "cancellation"
      ? " For the provincial total, it also gives the least precise estimate if you assume the errors are unrelated." : "";
    fill("direction-note", direction.description + sharedDirectionNote);
    fill("chart-title", coverageMode ? "Interval coverage" : "Posterior variance gain");
    byId("coverage-scope").hidden = !coverageMode;

    const readout = coverageMode
      ? "For nominal " + pct(nominal, 0) + " intervals, coverage is " +
        coverageText(row.intervals.independent) + " under independence, " +
        coverageText(row.intervals.oracle) + " with known covariance, and " +
        coverageText(row.intervals.robust) + " for the budget-only interval."
      : "Assuming independence gives a " + pct(independentGain(row)) + " variance reduction. With known covariance, the reduction is " +
        pct(oracleGain(row)) + " in this direction and at least " + pct(floorGain(row)) +
        " across the overlap bound. Gains are relative to the regional-only posterior variance.";
    fill("figure-readout", readout);
    fill("chart-description", "At overlap " + displayRadius + " (" + direction.label + "). " + readout);
    plot(row, comparison);
  }

  targetOptions.addEventListener("change", (event) => {
    selectedTarget = event.target.value;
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
  byId("loading").hidden = true;
  byId("explorer").hidden = false;
  render();
})();
