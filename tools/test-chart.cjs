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
    assert.match(intro, /cancellation direction.*84\.30%/i);
    const installLink = await evaluate(() => {
      const selected = document.querySelector('.topbar a[href="#install"]');
      const command = document.querySelector("#install-command");
      return {link: selected?.textContent, command: command?.textContent};
    });
    assert.equal(installLink.link, "Install in R");
    assert.equal(installLink.command, "make install");
    const intervalScope = await evaluate(() => document.getElementById("robust-readout").textContent);
    assert.doesNotMatch(intervalScope, /radius alone/i);
    assert.match(intervalScope, /prior, working design covariance, and benchmark standard error fixed/);
    assert.match(intervalScope, /95%.*permitted cross-covariances/);
    assert.match(intervalScope, /plug-in/);
    const metroSummary = await evaluate(() => document.getElementById("metro-overlap-review").innerText);
    assert.match(metroSummary, /New Castle County.*0\.359.*0\.0146.*0\.038%.*94\.90%/);
    assert.match(metroSummary, /measured-radius interval for Delaware’s total.*prior-predictive coverage/);
    const countyPriorGain = await evaluate(() => window.benchmarkAudit.review.metro.countyPriorGain ?? null);
    if (countyPriorGain !== null) {
      assert.ok(metroSummary.includes("the gain is " + (100 * countyPriorGain).toFixed(3) + "%"));
    }
    for (const width of [1280, 390]) {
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
      assert.equal(layout.labels.length, 3, width + "px: the curves should be identified in the chart");
      for (const [index, label] of layout.labels.entries()) {
        assert.ok(label.x > 0 && label.right < layout.view.width &&
          label.y > 0 && label.bottom < layout.view.height,
          width + "px: series label clipped " + JSON.stringify({label, view: layout.view}));
        if (index > 0) assert.ok(label.y > layout.labels[index - 1].bottom, width + "px: series labels overlap");
      }
      console.log(width + "px viewport: slider is " + Math.round(layout.gap) + "px above chart, with direct labels visible.");
      for (const expectedLabel of ["100.00%", "0.00%"]) {
        const label = await evaluate(async (labelText) => {
          const select = document.getElementById("direction");
          document.getElementById("target").value = "total";
          document.getElementById("target").dispatchEvent(new Event("change"));
          select.value = "opposite";
          select.dispatchEvent(new Event("change"));
          const slider = document.getElementById("radius");
          slider.value = slider.max;
          slider.dispatchEvent(new Event("input"));
          document.getElementById(labelText === "100.00%" ? "show-coverage" : "show-gain").click();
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
            bounds: {left: start.x, top: start.y, right: finish.x, bottom: finish.y},
            view: {width: view.width, height: view.height}
          };
        }, expectedLabel);
        assert.equal(label.radius, "1.000");
        assert.equal(label.text, expectedLabel);
        // The SVG halo is a 3-unit stroke centered on the glyphs.
        const halo = 1.5;
        assert.ok(label.bounds.left >= halo && label.bounds.top >= halo &&
          label.bounds.right <= label.view.width - halo && label.bounds.bottom <= label.view.height - halo,
        width + "px viewport, point label extends past the figure: " + JSON.stringify(label));
        console.log(width + "px viewport, r = " + label.radius + ": " + label.text + " stays inside the SVG.");
      }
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
