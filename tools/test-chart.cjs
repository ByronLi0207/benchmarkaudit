"use strict";

const assert = require("node:assert/strict");
const {execFileSync, spawn} = require("node:child_process");
const {once} = require("node:events");
const {mkdtemp, readFile, rm} = require("node:fs/promises");
const {tmpdir} = require("node:os");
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
  const profile = await mkdtemp(join(tmpdir(), "benchmarkaudit-chart-"));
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
    const faviconLoads = await evaluate(async () => {
      const icon = document.querySelector('link[rel~="icon"]');
      if (!icon) return false;
      const image = new Image();
      image.src = icon.href;
      await image.decode();
      return image.naturalWidth > 0;
    });
    assert.ok(faviconLoads, "Page favicon: Chrome must be able to load the declared icon");
    const exampleLinks = await evaluate(() => {
      const chart = document.getElementById("explorer");
      const sources = document.getElementById("references");
      return [...document.querySelectorAll("main a")].filter((link) =>
        link.getClientRects().length > 0 &&
        (chart.compareDocumentPosition(link) & Node.DOCUMENT_POSITION_FOLLOWING) &&
        (link.compareDocumentPosition(sources) & Node.DOCUMENT_POSITION_FOLLOWING)
      ).map((link) => link.href);
    });
    const github = "https://github.com/ByronLi0207/benchmarkaudit/blob/main/";
    for (const example of ["README.md#check-a-regional-total-from-a-csv", "docs/case-sahie-texas.md"]) {
      assert.ok(exampleLinks.includes(github + example), "The chart must link to " + example + " before Sources.");
    }
    const oppositeCoverage = await evaluate(() => {
      const direction = document.getElementById("direction");
      const initial = direction.value;
      direction.value = "opposite";
      direction.dispatchEvent(new Event("change"));
      const readout = document.getElementById("figure-readout").textContent;
      direction.value = initial;
      direction.dispatchEvent(new Event("change"));
      return readout;
    });
    assert.match(oppositeCoverage, /coverage is >99\.99% under independence, 95\.00% with known covariance, and >99\.99% for the budget-only interval\./,
      "Opposite direction coverage: show a two-decimal bound for coverage near 100%");
    for (const width of [1280, 390, 320]) {
      await command("Emulation.setDeviceMetricsOverride", {width, height: 1000, mobile: false, deviceScaleFactor: 1});
      const form = await evaluate(() => {
        const controls = [...document.querySelectorAll("#total-form input, #total-form button")];
        const select = document.getElementById("direction");
        const selectStyle = getComputedStyle(select);
        const boxes = controls.map((control) => control.getBoundingClientRect());
        return {
          styled: controls.every((control, index) => {
            const style = getComputedStyle(control);
            return style.fontFamily === selectStyle.fontFamily && style.fontSize === selectStyle.fontSize &&
              style.borderTopStyle === "solid" && boxes[index].height >= select.getBoundingClientRect().height;
          }),
          aligned: boxes.every(({left}) => Math.abs(left - boxes[0].left) < 1)
        };
      });
      assert.ok(form.styled, width + "px: Own total controls must match the chart control typography and size");
      if (width <= 390) assert.ok(form.aligned, width + "px: Own total fields and button must align on a narrow screen");
      for (const mode of ["coverage", "gain"]) {
        const context = width + "px, " + mode;
        const expectedSeries = mode === "coverage" ? "budget-only" : "minimum-gain";
        await evaluate(async (mode) => {
          document.getElementById("show-" + mode).click();
          document.getElementById("radius").focus();
          await new Promise((resolve) => requestAnimationFrame(resolve));
        }, mode);
        const positions = [];
        for (const [value, key, keyCode] of [[0, "Home", 36], [1, "End", 35]]) {
          for (const type of ["rawKeyDown", "keyUp"]) {
            await command("Input.dispatchKeyEvent", {type, key, code: key, windowsVirtualKeyCode: keyCode});
          }
          const state = await evaluate(() => {
            const chart = document.getElementById("chart");
            const slider = document.getElementById("radius");
            const labels = [...chart.querySelectorAll(".series-label, .point-label")];
            return {
              bounds: chart.getBoundingClientRect().toJSON(),
              curves: [...chart.querySelectorAll("path[data-series]")].map((path) =>
                ({series: path.dataset.series, length: path.getTotalLength()})),
              labels: labels.map((label) => ({text: label.textContent, ...label.getBoundingClientRect().toJSON()})),
              output: Number(document.getElementById("radius-value").textContent),
              pointX: Number(chart.querySelector("circle[data-series]").getAttribute("cx")),
              noOverflow: document.documentElement.scrollWidth <= innerWidth,
              sliderReady: !slider.disabled && slider === document.activeElement
            };
          });
          assert.ok(state.curves.length >= 3 && state.curves.every(({length}) => length > 0) &&
            state.curves.some(({series}) => series === expectedSeries),
            context + ": the selected measure's chart curves must render");
          assert.ok(state.sliderReady && state.output === value && Number.isFinite(state.pointX),
            context + ": " + key + " must select the slider endpoint");
          positions.push(state.pointX);
          assert.ok(state.noOverflow, context + ": content must fit without horizontal scrolling");
          const {left, right, top, bottom} = state.bounds;
          assert.equal(state.labels.length, state.curves.length + 1, context + ": each curve and the active point need labels");
          for (const [index, label] of state.labels.entries()) {
            assert.ok(label.width > 0 && label.height >= 10 &&
              label.left >= left && label.right <= right && label.top >= top && label.bottom <= bottom,
              context + ": chart label outside readable bounds: " + JSON.stringify({label, bounds: state.bounds}));
            assert.ok(state.labels.slice(0, index).every((other) => label.right <= other.left ||
              label.left >= other.right || label.bottom <= other.top || label.top >= other.bottom),
              context + ": chart labels must not overlap: " + label.text);
          }
        }
        assert.ok(positions[0] < positions[1], context + ": slider must move the selected point across the chart");
      }
      console.log(width + "px: chart, slider endpoints, and labels are usable in both views.");
    }

    const cliResult = `
      for (file in list.files("R", pattern = "[.]R$", full.names = TRUE)) source(file)
      x <- as.numeric(gsub(",", "", commandArgs(TRUE), fixed = TRUE))
      row <- audit_row(audit_table(data.frame(estimate = x[1], se = x[2]), x[3], x[4], x[5]))
      numbers <- unlist(row[c("adopted_center", "adopted_lower", "adopted_upper", "width_reduction")])
      cat(row$choice, format(numbers, digits = 17, trim = TRUE), sep = "\\t")
    `;
    const countFormat = {pattern: /^\d{1,3}(,\d{3})+$/, tolerance: 0.500001};
    const decimalFormat = {pattern: /^\d{1,3}(,\d{3})*\.\d{2}$/, tolerance: 0.005001};
    const scientificFormat = {pattern: /^\d(?:\.\d+)?e\+\d+$/};
    const cases = [
      [["12,500", "607.956832", "12,660", "607.956832", "0"], countFormat],
      [["12,500", "607.956832", "12,660", "800", "1"], countFormat],
      [["12,500", "900", "12,660", "250", "0.6"], countFormat],
      [["12,500", "100", "18,800", "150", "0.5"], countFormat],
      [["12,500", "608", "12,500", "608", "1"], countFormat],
      [["2,719,600", "29,500", "2,719,800", "29,566.87", "0.6"], countFormat],
      [["0.2", "0.02", "0.25", "0.02", "0.6"], decimalFormat],
      [["1,000,000", "0.1", "1,000,000", "0.1", "1"], decimalFormat],
      [["1e50", "1e48", "1.01e50", "1e48", "1"], scientificFormat]
    ];
    const verdicts = {
      direct: "the direct total",
      benchmark: "the benchmark alone",
      weighted: "a weighted total",
      review: "Check the period and coverage"
    };
    for (const [inputs, format] of cases) {
      const [choice, center, lower, upper, reduction] = execFileSync(
        process.env.R_SCRIPT || "Rscript", ["--vanilla", "-e", cliResult, ...inputs],
        {cwd: root, encoding: "utf8"}).trim().split("\t");
      const result = await evaluate((inputs) => {
        const inputIds = ["direct", "direct-se", "benchmark", "benchmark-se", "radius"];
        inputs.forEach((value, index) => {
          document.getElementById("own-" + inputIds[index]).value = value;
        });
        document.getElementById("total-form").requestSubmit();
        const text = (id) => document.getElementById("own-" + id).textContent;
        return {
          verdict: text("verdict"),
          numbers: ["center", "lower", "upper"].map(text),
          width: text("width"),
          visible: !document.getElementById("own-interval").hidden
        };
      }, inputs);
      assert.ok(result.visible && result.verdict.includes(verdicts[choice]), JSON.stringify(result));
      for (const [index, expected] of [center, lower, upper].entries()) {
        const actual = result.numbers[index];
        assert.match(actual, format.pattern, "Own total number format: group thousands and use consistent precision");
        const reference = Number(expected);
        const tolerance = format.tolerance ?? Math.abs(reference) * 5e-15;
        assert.ok(Math.abs(Number(actual.replaceAll(",", "")) - reference) <= tolerance, JSON.stringify(result));
      }
      if (Number(reduction) < 1e-12) {
        assert.match(result.width, /same width/);
      } else {
        assert.ok(Math.abs(parseFloat(result.width.match(/[\d.]+%/)[0]) - 100 * Number(reduction)) < 0.0051, result.width);
      }
    }
    const invalid = await evaluate(() => {
      document.getElementById("own-direct").value = "1,2";
      document.getElementById("total-form").requestSubmit();
      return {
        verdict: document.getElementById("own-verdict").textContent,
        hidden: document.getElementById("own-interval").hidden
      };
    });
    assert.ok(invalid.hidden && invalid.verdict.includes("Regional total needs a number"), JSON.stringify(invalid));
    console.log("Own totals: formatted browser results match the R command and invalid grouping is rejected.");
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
