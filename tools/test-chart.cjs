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
    for (const width of [1280, 390, 320]) {
      await command("Emulation.setDeviceMetricsOverride", {width, height: 1000, mobile: false, deviceScaleFactor: 1});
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
