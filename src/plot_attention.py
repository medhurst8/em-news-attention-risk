"""
Plot abnormal international attention to each market's politics.

Abnormal attention = log share of all GDELT articles that are about the
country's politics (international outlets), as a z-score against the
previous 12 months. The current month is never part of its own baseline.

Run from the repository root:   python3 src/plot_attention.py
Output: results/abnormal_attention_intl_politics.png
"""
import os
import numpy as np
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
WINDOW = 12
MARKETS = ["Taiwan", "South Korea", "China", "India", "Brazil", "South Africa"]

d = pd.read_csv(os.path.join(ROOT, "data", "gdelt_news_monthly_2015_2026.csv"))
d = d[d["days"] >= 28].sort_values(["country", "month"])  # drop incomplete months
d["ls"] = np.log(d["intl_politics_share"])
g = d.groupby("country")["ls"]
past = g.shift(1)
d["mean"] = past.groupby(d["country"]).transform(lambda x: x.rolling(WINDOW).mean())
d["sd"] = past.groupby(d["country"]).transform(lambda x: x.rolling(WINDOW).std())
d["z"] = (d["ls"] - d["mean"]) / d["sd"]
d["date"] = pd.to_datetime(d["month"] + "-01")

fig, axs = plt.subplots(3, 2, figsize=(12, 9), sharex=True, sharey=True)
for ax, c in zip(axs.flat, MARKETS):
    s = d[(d.country == c) & d.z.notna()]
    ax.plot(s.date, s.z, color="#176D87", lw=1.2)
    ax.axhline(0, color="#999999", lw=0.6)
    ax.axhline(2, color="#C0392B", lw=0.6, ls="--")
    top = s.loc[s.z.idxmax()]
    ax.annotate(f"{top.month}: {top.z:.1f}", (top.date, top.z), fontsize=8,
                xytext=(5, -2), textcoords="offset points")
    ax.set_title(c, loc="left", fontweight="bold")
    ax.spines[["top", "right"]].set_visible(False)
fig.suptitle("Abnormal international attention to politics (z-score vs previous 12 months)",
             fontweight="bold")
fig.text(0.5, 0.01, "Source: GDELT GKG 2.0. Dashed line: z = 2 (elevated).", ha="center", fontsize=8)
fig.tight_layout(rect=[0, 0.02, 1, 0.96])
out = os.path.join(ROOT, "results", "abnormal_attention_intl_politics.png")
fig.savefig(out, dpi=150)
print("Saved", out)
