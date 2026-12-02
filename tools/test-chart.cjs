"use strict";

const assert = require("node:assert/strict");
const {spawn} = require("node:child_process");
const {once} = require("node:events");
const {mkdir, mkdtemp, readFile, rm} = require("node:fs/promises");
const {join} = require("node:path");
const {setTimeout: pause} = require("node:timers/promises");
const {pathToFileURL} = require("node:url");

const root = join(__dirname, "..");
const pageUrl = pathToFileURL(join(root, "docs", "index.html")).href;
const chrome = process.env.BENCHMARK_AUDIT_CHROME || (process.platform === "darwin"
  ? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" : "google-chrome");

async function poll(read) {
  for (let attempt = 0; attempt < 160; attempt += 1) {
    const value = await read();
    if (value) return value;
    await pause(50);
  }
  throw new Error("The chart did not become ready within eight seconds.");
}

function connect(socket) {
  let id = 0;
  return (method, params = {}) => new Promise((resolve, reject) => {
    const requestId = ++id;
    const timer = setTimeout(() => {
      socket.removeEventListener("message", onMessage);
      reject(new Error(method + " took longer than five seconds."));
    }, 5000);
    function onMessage(event) {
      const response = JSON.parse(event.data);
      if (response.id !== requestId) return;
      clearTimeout(timer);
      socket.removeEventListener("message", onMessage);
      if (response.error) reject(new Error(response.error.message));
      else resolve(response.result);
    }
    socket.addEventListener("message", onMessage);
    socket.send(JSON.stringify({id: requestId, method, params}));
  });
}

async function run() {
  const scratch = join(root, ".build");
  await mkdir(scratch, {recursive: true});
  const profile = await mkdtemp(join(scratch, "chart-browser-"));
  const browser = spawn(chrome, [
    "--headless=new", "--no-first-run", "--disable-breakpad", "--disable-crash-reporter",
    "--remote-debugging-port=0", "--window-size=1280,1100", "--user-data-dir=" + profile, pageUrl
  ], {stdio: "ignore"});
  let spawnError;
  browser.on("error", (error) => { spawnError = error; });
  let socket;
  try {
    const target = await poll(async () => {
      if (spawnError) throw spawnError;
      try {
        const [port] = (await readFile(join(profile, "DevToolsActivePort"), "utf8")).split("\n");
        const tabs = await (await fetch("http://localhost:" + port + "/json/list")).json();
        return tabs.find((page) => page.url === pageUrl);
      } catch {
        return null;
      }
    });
    socket = new WebSocket(target.webSocketDebuggerUrl);
    await once(socket, "open");
    const command = connect(socket);
    const evaluate = async (fn, argument) => {
      const expression = "(" + fn.toString() + ")(" + JSON.stringify(argument) + ")";
      const result = await command("Runtime.evaluate", {expression, awaitPromise: true, returnByValue: true});
      if (result.exceptionDetails) throw new Error(result.exceptionDetails.exception.description);
      return result.result.value;
    };
    await poll(() => evaluate(() => !!document.querySelector("#chart .point-label")));
    const intro = await evaluate(() => document.getElementById("intro-finding").innerText);
    assert.match(intro, /provincial total.*0\.95.*cancellation direction/i);
    const headline = await evaluate(() => document.getElementById("coverage-title").textContent);
    assert.equal(headline, "The independent fit has 84.30% analytic coverage");
    const defaultCaption = await evaluate(() => document.getElementById("figure-caption").textContent);
    assert.match(defaultCaption, /<100%/, "Rounded analytic coverage must not promise certainty");
    assert.match(defaultCaption, /Independent fit, opposite direction/);
    const coverageCurves = await evaluate(() => {
      const chart = document.getElementById("chart");
      const series = [...chart.querySelectorAll("path[data-series]")].map((path) => path.dataset.series);
      const budgetLabel = chart.querySelector('.series-label[data-series="budget-only"]')?.textContent;
      const nominal = chart.querySelector(".nominal-rule")?.getAttribute("stroke-dasharray");
      const description = document.getElementById("chart-description").textContent;
      return {series, budgetLabel, nominal, description};
    });
    assert.deepEqual(coverageCurves.series, ["comparison", "known-covariance", "budget-only", "independent"]);
    assert.equal(coverageCurves.budgetLabel, "Budget-only interval");
    assert.equal(coverageCurves.nominal, "4 4");
    assert.match(coverageCurves.description, /95\.00% for the budget-only interval/);
    const budgetSeries = await evaluate(() => {
      const chart = document.getElementById("chart");
      const direction = document.getElementById("direction");
      const selectedY = (name) => Number(chart.querySelector('circle[data-series="' + name + '"]').getAttribute("cy"));
      const selectedCoverage = () => document.querySelector("#interval-table .robust td").textContent;
      const defaultY = selectedY("budget-only");
      direction.value = "opposite";
      direction.dispatchEvent(new Event("change"));
      const oppositeY = selectedY("budget-only");
      const oppositeKnownY = selectedY("known-covariance");
      const oppositeCoverage = selectedCoverage();
      const oppositeCaption = document.getElementById("figure-caption").textContent;
      direction.value = "cancellation";
      direction.dispatchEvent(new Event("change"));
      return {defaultY, oppositeY, oppositeKnownY, oppositeCoverage, oppositeCaption};
    });
    assert.ok(Math.abs(budgetSeries.defaultY - budgetSeries.oppositeKnownY) < 0.01);
    assert.ok(budgetSeries.oppositeY < budgetSeries.oppositeKnownY,
      "The budget-only curve uses coverage in the chosen direction, which can exceed nominal coverage");
    assert.equal(budgetSeries.oppositeCoverage, "<100%");
    assert.match(budgetSeries.oppositeCaption, /budget-only interval covers <100%/);
    const selectedTarget = await evaluate(() => {
      document.querySelector('input[name="target"][value="area"]').click();
      const label = document.getElementById("target-caption").textContent;
      document.querySelector('input[name="target"][value="total"]').click();
      return label;
    });
    assert.equal(selectedTarget, "Fraser South");
    const methodsNote = await evaluate(() => document.getElementById("sampling-projection")?.textContent);
    assert.match(methodsNote, /projection of the benchmark sampling error.*onto the regional sampling errors e/);
    const stressNotes = await evaluate(() => ({
      fixed: document.getElementById("fixed-truth-stress").textContent,
      hasFixed: Number.isFinite(window.benchmarkAudit.review.fixedTruthCoverage),
      covariance: document.getElementById("covariance-stress-review").textContent
    }));
    if (stressNotes.hasFixed) assert.match(stressNotes.fixed, /analytic coverage.*81\.56%/);
    assert.match(stressNotes.covariance, /81\.32% analytic coverage/);
    const installLink = await evaluate(() => {
      const selected = document.querySelector('.topbar a[href="#install"]');
      const command = document.querySelector("#install-command");
      const reference = document.querySelector('.topbar a[href="#references"]');
      const citeLink = document.querySelector('.byline a[href="#cite-this-work"]');
      const citation = document.querySelector(citeLink.hash);
      return {link: selected?.textContent, command: command?.textContent, reference: reference?.textContent,
        cite: citation.textContent};
    });
    assert.equal(installLink.link, "Install in R");
    assert.equal(installLink.command, "make install");
    assert.equal(installLink.reference, "References");
    assert.match(installLink.cite, /ByronLi0207 \(2026\)\. Benchmark Overlap Audit \(version 0\.1\.0\)/);
    const comparator = await evaluate(() => {
      const chart = document.getElementById("chart");
      const settings = document.getElementById("comparison-settings");
      const control = document.getElementById("comparison");
      const initialLabel = control.selectedOptions[0].textContent;
      const closed = !settings.open;
      const below = settings.getBoundingClientRect().top >= chart.getBoundingClientRect().bottom;
      settings.querySelector("summary").click();
      const opened = settings.open && control.getBoundingClientRect().width > 0;
      control.value = "independence-worst";
      control.dispatchEvent(new Event("change"));
      const switched = chart.querySelector('.series-label[data-series="comparison"]').textContent === "Independent, worst";
      control.value = "opposite";
      control.dispatchEvent(new Event("change"));
      settings.open = false;
      return {initialLabel, closed, below, opened, switched};
    });
    assert.deepEqual(comparator, {initialLabel: "Independent fit, opposite direction",
      closed: true, below: true, opened: true, switched: true});
    const intervalScope = await evaluate(() => document.getElementById("robust-readout").textContent);
    assert.doesNotMatch(intervalScope, /radius alone/i);
    assert.match(intervalScope, /prior, working design covariance, and benchmark standard error fixed/);
    assert.match(intervalScope, /95%.*permitted cross-covariances/);
    assert.match(intervalScope, /plug-in/);
    const metroSummary = await evaluate(() => document.getElementById("metro-overlap-review").innerText);
    assert.match(metroSummary, /New Castle County.*0\.359.*0\.0146.*0\.038%.*94\.90%/);
    assert.match(metroSummary, /measured-radius interval for Delaware’s total.*prior-predictive coverage/);
    const metro = await evaluate(() => window.benchmarkAudit.review.metro);
    if (Number.isFinite(metro.countyPriorGain)) {
      assert.ok(metroSummary.includes("the gain is " + (100 * metro.countyPriorGain).toFixed(3) + "%"));
    }
    if (Number.isFinite(metro.componentPriorGain)) {
      assert.match(metroSummary, /0\.434% when using the published outside county counts as separate observations/);
    }
    if (Number.isFinite(metro.minimumBlockedCoverage)) {
      assert.match(metroSummary, /consecutive blocks from the same release, analytic coverage ranges from 84\.35% to 99\.31%/);
    }
    for (const width of [1280, 390, 320]) {
      await command("Emulation.setDeviceMetricsOverride", {width, height: 1000, mobile: false, deviceScaleFactor: 1});
      const layout = await evaluate(async () => {
        const direction = document.getElementById("direction");
        direction.value = "cancellation";
        direction.dispatchEvent(new Event("change"));
        document.getElementById("show-coverage").click();
        await new Promise((resolve) => requestAnimationFrame(resolve));
        const chart = document.getElementById("chart");
        const slider = document.getElementById("radius").getBoundingClientRect();
        const position = direction.getBoundingClientRect();
        const labels = [...chart.querySelectorAll(".series-label")].map((label) => {
          const {x, y, width, height} = label.getBBox();
          return {x, y, right: x + width, bottom: y + height};
        }).sort((a, b) => a.y - b.y);
        const view = chart.viewBox.baseVal;
        return {
          gap: chart.getBoundingClientRect().top - slider.bottom,
          directionVisible: position.width > 0 && position.height > 0,
          directionAboveSlider: position.bottom <= slider.top,
          pageFits: document.documentElement.scrollWidth <= innerWidth,
          labels,
          view: {width: view.width, height: view.height}
        };
      });
      assert.ok(layout.directionVisible && layout.directionAboveSlider && layout.gap <= 30,
        width + "px: the covariance direction should be visible above the slider and the slider should sit directly above the chart");
      assert.ok(layout.pageFits, width + "px: controls must fit without horizontal scrolling");
      assert.equal(layout.labels.length, 4, width + "px: the curves should be identified in the chart");
      for (const [index, label] of layout.labels.entries()) {
        assert.ok(label.x > 0 && label.right < layout.view.width &&
          label.y > 0 && label.bottom < layout.view.height,
          width + "px: series label clipped " + JSON.stringify({label, view: layout.view}));
        if (index > 0) assert.ok(label.y > layout.labels[index - 1].bottom, width + "px: series labels overlap");
      }
      console.log(width + "px viewport: slider is " + Math.round(layout.gap) + "px above chart, with direct labels visible.");
      for (const [mode, expectedLabel] of [["coverage", "<100%"], ["gain", "0.00%"]]) {
        const label = await evaluate(async (mode) => {
          const select = document.getElementById("direction");
          document.querySelector('input[name="target"][value="total"]').click();
          select.value = "opposite";
          select.dispatchEvent(new Event("change"));
          const slider = document.getElementById("radius");
          slider.value = slider.max;
          slider.dispatchEvent(new Event("input"));
          document.getElementById("show-" + mode).click();
          await new Promise((resolve) => requestAnimationFrame(resolve));

          const chart = document.getElementById("chart");
          const pointLabel = chart.querySelector(".point-label");
          const {x, y, width, height} = pointLabel.getBBox();
          const toView = chart.getCTM().inverse().multiply(pointLabel.getCTM());
          const start = new DOMPoint(x, y).matrixTransform(toView);
          const finish = new DOMPoint(x + width, y + height).matrixTransform(toView);
          const view = chart.viewBox.baseVal;
          return {
            radius: document.getElementById("radius-value").textContent,
            text: pointLabel.textContent,
            hasBudget: chart.querySelector('path[data-series="budget-only"]') !== null,
            hasNominal: chart.querySelector(".nominal-rule") !== null,
            bounds: {left: start.x, top: start.y, right: finish.x, bottom: finish.y},
            view: {width: view.width, height: view.height}
          };
        }, mode);
        assert.equal(label.radius, "1.000");
        assert.equal(label.text, expectedLabel);
        assert.equal(label.hasBudget, mode === "coverage");
        assert.equal(label.hasNominal, mode === "coverage");
        // The SVG halo is a 3-unit stroke centered on the glyphs.
        const halo = 1.5;
        assert.ok(label.bounds.left >= halo && label.bounds.top >= halo &&
          label.bounds.right <= label.view.width - halo && label.bounds.bottom <= label.view.height - halo,
        width + "px viewport, point label extends past the figure: " + JSON.stringify(label));
        console.log(width + "px viewport, r = " + label.radius + ": " + label.text + " stays inside the SVG.");
      }
    }
    const possibleCertainty = await evaluate(() => {
      document.getElementById("show-coverage").click();
      const row = window.benchmarkAudit.scenarios.find(item =>
        item.target === "total" && item.direction === "opposite" && item.r === 1);
      const interval = row.intervals.independent;
      const chart = document.getElementById("chart");
      const redraw = () => document.getElementById("radius").dispatchEvent(new Event("input"));
      const uncertified = chart.querySelector(".point-label").textContent;
      const analytic = document.querySelector("#interval-table .independent td:nth-of-type(1)").textContent;
      const simulated = document.querySelector("#interval-table .independent td:nth-of-type(2)").textContent;
      const actual = {...interval};
      Object.assign(interval, {coverage: 1, analyticCoverage: 1, analyticCertain: true});
      redraw();
      const certified = chart.querySelector(".point-label").textContent;
      Object.assign(interval, actual);
      if (!("analyticCertain" in actual)) delete interval.analyticCertain;
      redraw();
      return {uncertified, certified, analytic, simulated};
    });
    assert.deepEqual(possibleCertainty, {
      uncertified: "<100%", certified: "100.00%", analytic: "<100%", simulated: "100.00%"
    });
  } finally {
    socket?.close();
    if (!spawnError && browser.exitCode === null) {
      const exited = once(browser, "exit");
      browser.kill();
      await Promise.race([exited, pause(2000)]);
    }
    await rm(profile, {force: true, recursive: true});
  }
}

run().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
