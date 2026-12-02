"""Render the portfolio figures from the frozen-format validation tables."""

import csv
import math
from pathlib import Path

from figure_style import COLORS, SANS, finish, new_figure, style_axes
from matplotlib.ticker import PercentFormatter

ROOT = Path(__file__).resolve().parents[2]
VALIDATION = ROOT / "validation"
CREDIT = "ByronLi0207/benchmark-overlap-audit"
DEFAULT_RADIUS = 0.95
SENSITIVITY_RADIUS = 0.70
SAVING_RULE = 0.05


def rows(filename):
    with (VALIDATION / filename).open(encoding="utf-8", newline="") as source:
        return list(csv.DictReader(source))


def percent(value, digits=2):
    return f"{value:.{digits}%}"


def default_rows(table):
    return {
        row["method"]: row
        for row in table
        if row["target"] == "total"
        and row["direction"] == "cancellation"
        and float(row["radius"]) == DEFAULT_RADIUS
    }


def finish_readable(fig, note, source, filename):
    # Give the larger note its own line above the template's source and credit.
    layout = fig._layout
    layout["u"] *= 1.45
    fig.text(layout["left"], 0.154, "Note: " + note, fontsize=8.6 * layout["u"],
             color=COLORS["dek"], family=SANS, va="top")
    finish(fig, note=None, source=source, credit=CREDIT, path=VALIDATION / filename)


def coverage_figure(frontier, simulations, area_count):
    simulated = default_rows(simulations)
    independent = simulated["independent"]
    known = simulated["oracle"]
    p_ind = float(independent["simulated_coverage"])
    p_joint = float(known["simulated_coverage"])
    nominal = float(known["analytic_coverage"])
    radius = float(independent["radius"])
    fig, ax = new_figure(
        f"Assuming independence, {percent(p_ind)} of simulated intervals covered the total.",
        f"Nominal {percent(nominal, 0)} intervals at synthetic overlap r = {radius:.2f} "
        f"along the cancellation direction, using CCHS margins from {area_count} areas",
        height_px=990,
        title_chars=48,
        subtitle_chars=85,
    )
    position = ax.get_position()
    ax.set_position([position.x0, 0.275, position.width, position.y1 - 0.275])
    style_axes(ax, grid_axis="y")
    for method, color, linestyle in (
        ("oracle", COLORS["dek"], (0, (4, 3))),
        ("independent", COLORS["main"], "-"),
    ):
        curve = sorted(
            (
                (float(row["radius"]), float(row["coverage"]))
                for row in frontier
                if row["target"] == "total"
                and row["direction"] == "cancellation"
                and row["method"] == method
            )
        )
        x, y = zip(*curve)
        ax.plot(x, y, color=color, linestyle=linestyle, lw=2.2)

    ax.axvline(radius, color=COLORS["neutral"], lw=0.9)
    for point, label, color, offset, align in (
        (p_ind, "Assumed independence", COLORS["main"], -9, "top"),
        (p_joint, "Known covariance", COLORS["ink"], 10, "bottom"),
    ):
        ax.plot(radius, point, "o", ms=7.5, color=color, markeredgecolor="white",
                markeredgewidth=1.3, zorder=4)
        ax.annotate(
            f"{label}  {percent(point)}",
            (radius, point), xytext=(-11, offset), textcoords="offset points",
            ha="right", va=align, family=SANS, fontsize=11.5, fontweight="bold",
            color=color,
        )
    ax.set_xlim(-0.017, 1.045)
    ax.set_ylim(0.795, 1.005)
    ax.set_xticks([0, 0.25, 0.5, 0.75, radius, 1],
                  ["0", "0.25", "0.50", "0.75", f"{radius:.2f}", ""])
    ax.set_yticks([0.80, 0.85, 0.90, nominal, 1.0])
    ax.yaxis.set_major_formatter(PercentFormatter(xmax=1, decimals=0))
    ax.set_xlabel("Sampling-error overlap r", family=SANS, fontsize=12,
                  color=COLORS["dek"], labelpad=10)
    finish_readable(
        fig,
        note=(f"Lines are analytic. Dots use {int(independent['repetitions']):,} "
              f"draws (seed {independent['seed']})."),
        source="validation/frontier.csv and simulation.csv.",
        filename="hero.png",
    )


def variance_cover(frontier, area_count):
    selected = default_rows(frontier)["oracle"]
    independent = float(selected["independent_gain"])
    floor = float(selected["guaranteed_gain"])
    radius = float(selected["radius"])
    fig, ax = new_figure(
        f"With known covariance, the minimum gain is {percent(floor)}, "
        f"versus {percent(independent)} under assumed independence.",
        f"Reduction from the regional-only posterior variance for the provincial total. "
        f"Synthetic budget r ≤ {radius:.2f}, using CCHS margins from {area_count} areas",
        title_chars=49,
        subtitle_chars=82,
    )
    style_axes(ax, grid_axis=None)
    x_upper = math.ceil(independent * 10) / 10 + 0.10
    positions = [0.76, 0.24]
    bars = ax.barh(
        positions, [independent, floor], height=0.44,
        color=[COLORS["neutral"], COLORS["main"]],
    )
    ax.bar_label(
        bars, labels=[percent(independent), percent(floor)], padding=7,
        fontsize=15, color=COLORS["ink"], family=SANS,
    )
    ax.set_yticks(positions, ["Assumed independence", "Known covariance\nMinimum over budget"])
    ax.tick_params(axis="y", labelsize=12.5, pad=12, labelcolor=COLORS["ink"])
    ax.set_xticks([])
    ax.set_xlim(0, x_upper)
    ax.set_ylim(-0.04, 1.04)
    finish_readable(
        fig,
        note="The minimum covers all directions and overlaps in the budget.",
        source="validation/frontier.csv and published_margins.csv.",
        filename="cover.png",
    )


def sensitivity_figure(table, area_count):
    data = [row for row in table if float(row["radius"]) == SENSITIVITY_RADIUS]
    panels = [[row for row in data if row["target"] == group] for group in ("total", "area")]
    maxima = [max(float(row["robust_width_saving"]) for row in panel) for panel in panels]
    total_max, area_max = (percent(value, 1) for value in maxima)
    area = panels[1][0]["target_label"]
    fig, left = new_figure(
        f"The interval narrowed by up to {total_max} for the total and {area_max} for {area}.",
        f"Percent reduction from the regional-only interval width using CCHS margins "
        f"from {area_count} areas and overlap budget r={SENSITIVITY_RADIUS:.2f}",
        height_px=1050,
        title_chars=48,
        subtitle_chars=82,
    )
    original = left.get_position()
    # A shared scale compares total and area scenarios without magnifying small effects.
    width = (original.width - 0.07) / 2
    bottom = 0.275
    height = original.y1 - bottom - 0.04
    left.set_position([original.x0, bottom, width, height])
    right = fig.add_axes([original.x0 + width + 0.07, bottom, width, height], sharey=left)
    scales = sorted({float(row["prior_sd_multiplier"]) for row in data})
    correl = sorted({float(row["area_error_correlation"]) for row in data})
    upper_bound = math.ceil(max(maxima) * 20) / 20
    xs = (min(correl) - 0.009, max(correl) + 0.135)
    styles = ((COLORS["neutral"], ":"), (COLORS["dek"], "--"), (COLORS["main"], "-"))

    for ax, part, title in zip((left, right), panels, ("Provincial total", area)):
        style_axes(ax, grid_axis="y")
        for scale, (color, linestyle) in zip(scales, styles):
            line = sorted(
                (float(row["area_error_correlation"]), float(row["robust_width_saving"]))
                for row in part
                if float(row["prior_sd_multiplier"]) == scale
            )
            x, y = zip(*line)
            ax.plot(x, y, color=color, linestyle=linestyle, lw=2.1, marker="o", ms=5)
            if ax is left:
                ax.annotate(
                    f"{scale:g}× prior SD  {percent(y[-1], 1)}",
                    (x[-1], y[-1]), xytext=(5, 0), textcoords="offset points",
                    ha="left", va="center", family=SANS, fontsize=9.5,
                    color=color if scale != min(scales) else COLORS["dek"],
                )
        ax.set_title(title, loc="left", family=SANS, fontsize=13, color=COLORS["ink"], pad=10)
        ax.set_xlim(xs)
        ax.set_ylim(-0.012, upper_bound)
        ax.set_xticks(correl, [f"{value:.2f}".replace("-", "−") if value else "0"
                             for value in correl])
        ax.tick_params(axis="x", length=3)
        ax.get_xticklabels()[0].set_horizontalalignment("right")
        ax.set_yticks([j / 10 for j in range(1 + int(10 * upper_bound))])
        ax.yaxis.set_major_formatter(PercentFormatter(xmax=1, decimals=0))
        ax.axhline(SAVING_RULE, color=COLORS["dek"], lw=0.85, linestyle=(0, (2, 4)))
        ax.set_xlabel("Common area-error correlation", color=COLORS["dek"],
                      family=SANS, fontsize=11.5, labelpad=10)
    right.tick_params(labelleft=False)
    right.annotate(
        area_max, (max(correl), maxima[1]),
        xytext=(19, 20), textcoords="offset points",
        arrowprops={"arrowstyle": "-", "color": COLORS["main"], "lw": 0.8},
        color=COLORS["main"], family=SANS, fontsize=11, fontweight="bold",
    )
    right.text(
        xs[0], SAVING_RULE + 0.011, f"{percent(SAVING_RULE, 0)} decision rule",
        color=COLORS["dek"], family=SANS, fontsize=9.5, va="bottom",
    )
    finish_readable(
        fig,
        note="The dashed line marks the illustrative width saving required.",
        source="validation/sensitivity.csv and published_margins.csv.",
        filename="sensitivity.png",
    )


def main():
    area_count = int(rows("published_margins.csv")[0]["areas"])
    frontier = rows("frontier.csv")
    coverage_figure(frontier, rows("simulation.csv"), area_count)
    variance_cover(frontier, area_count)
    sensitivity_figure(rows("sensitivity.csv"), area_count)


if __name__ == "__main__":
    main()
