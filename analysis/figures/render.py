"""Render the sensitivity figure from the validation tables."""

import csv
import math
from pathlib import Path

from figure_style import COLORS, SANS, new_figure, style_axes
from matplotlib import pyplot as plt
from matplotlib.ticker import PercentFormatter

ROOT = Path(__file__).resolve().parents[2]
VALIDATION = ROOT / "validation"
CREDIT = "ByronLi0207/benchmark-overlap-audit"
SENSITIVITY_RADIUS = 0.70
SAVING_RULE = 0.05


def rows(filename):
    with (VALIDATION / filename).open(encoding="utf-8", newline="") as source:
        return list(csv.DictReader(source))


def percent(value, digits=2):
    return f"{value:.{digits}%}"


def finish_readable(fig, note, source, filename):
    """Use the template margins with extra space around the enlarged footer."""
    layout = fig._layout
    left = layout["left"]
    footer_scale = layout["u"] * 1.2
    ax = layout["ax"]
    fig.canvas.draw()
    labels = ax.get_tightbbox(fig.canvas.get_renderer())
    overflow = left - fig.transFigure.inverted().transform_bbox(labels).x0
    if overflow > 0:
        pos = ax.get_position()
        ax.set_position([pos.x0 + overflow, pos.y0, pos.width - overflow, pos.height])

    fig.text(left, 0.150, "Note: " + note, fontsize=8.6 * footer_scale,
             color=COLORS["dek"], family=SANS, va="top")
    fig.text(left, 0.112, "Source: " + source, fontsize=8.6 * footer_scale,
             color=COLORS["dek"], family=SANS, va="top")
    fig.text(left, 0.070, CREDIT, fontsize=8.6 * footer_scale, fontweight="bold",
             color=COLORS["ink"], family=SANS, va="top")
    fig.savefig(VALIDATION / filename, dpi=fig.dpi, facecolor="white")
    plt.close(fig)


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
    sensitivity_figure(rows("sensitivity.csv"), area_count)


if __name__ == "__main__":
    main()
