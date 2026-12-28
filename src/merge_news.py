"""
Combine the GDELT news files into one dataset: gdelt_news_daily_2015_2026.csv

Run from the repository root:   python3 src/merge_news.py

It looks for these files in the data/ folder:
  gdelt_main_2015_2026.csv      5-country file from 01_country_news_main.sql (required, used as a check)
  gdelt_topics_part1.csv        \
  gdelt_topics_part2.csv         > the three topic pulls (6 countries, main +
  gdelt_topics_part3.csv        /  topic columns), from gdelt_topics_partN.sql
or, instead of the parts:
  gdelt_topics_2015_2026.csv    one full topics pull
or, without topics:
  gdelt_india_2015_2026.csv     India only, main columns (appended to the 5-country file)

If a day appears in two parts (possible right at a boundary), its counts are
added and its tone values combined, weighted by their article counts.
"""
import csv, os, sys
from collections import Counter

HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "data")
P = lambda name: os.path.join(HERE, name)
MAIN, FULL, INDIA = P("gdelt_main_2015_2026.csv"), P("gdelt_topics_2015_2026.csv"), P("gdelt_india_2015_2026.csv")
PARTS = [P(f"gdelt_topics_part{n}.csv") for n in (1, 2, 3)]
OUT = P("gdelt_news_daily_2015_2026.csv")
MAIN_COLS = ["local_articles", "intl_articles", "local_tone", "intl_tone", "all_articles"]
# each tone column and the article count it is averaged over
TONE_WEIGHT = {"local_tone": "local_articles", "intl_tone": "intl_articles",
               "local_politics_tone": "local_politics_articles", "local_economy_tone": "local_economy_articles",
               "intl_politics_tone": "intl_politics_articles", "intl_economy_tone": "intl_economy_articles"}


def load(path):
    with open(path, newline="", encoding="utf-8-sig") as f:
        rows = list(csv.DictReader(f))
    for r in rows:
        r["day"] = r["day"][:10]
    return rows


def num(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


def combine(rows, cols):
    """Merge rows that share (country, day): add counts, weight tone by counts."""
    groups = {}
    for r in rows:
        groups.setdefault((r["country"], r["day"]), []).append(r)
    out, merged = [], 0
    for key, grp in groups.items():
        if len(grp) == 1:
            out.append(grp[0]); continue
        merged += 1
        new = {"country": key[0], "day": key[1]}
        for c in cols:
            if c in ("country", "day") or c in TONE_WEIGHT:
                continue
            new[c] = int(sum(num(g[c]) or 0 for g in grp))
        for t, w in TONE_WEIGHT.items():
            if t not in cols:
                continue
            pairs = [(num(g[t]), num(g[w]) or 0) for g in grp if num(g[t]) is not None]
            tot = sum(wt for _, wt in pairs)
            new[t] = sum(v * wt for v, wt in pairs) / tot if tot else ""
        out.append(new)
    if merged:
        print(f"  {merged} country-days appeared in two parts and were combined")
    return out


def summary(rows, label):
    print(f"\n{label}: {len(rows)} rows")
    for c, n in sorted(Counter(r["country"] for r in rows).items()):
        days = sorted(r["day"] for r in rows if r["country"] == c)
        print(f"  {c:13s} {n:5d} days  {days[0]} to {days[-1]}")


def write(rows, cols):
    rows = sorted(rows, key=lambda r: (r["country"], r["day"]))
    with open(OUT, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=cols, extrasaction="ignore")
        w.writeheader(); w.writerows(rows)
    print(f"\nSaved {OUT}")


def check_against_main(main, topics):
    t_index = {(r["country"], r["day"]): r for r in topics}
    mismatches, missing = 0, 0
    for r in main:
        t = t_index.get((r["country"], r["day"]))
        if t is None:
            missing += 1; continue
        if any(abs((num(r[c]) or 0) - (num(t[c]) or 0)) > 1e-6 for c in MAIN_COLS):
            mismatches += 1
    print(f"\nCheck vs 5-country file: {missing} rows missing in topics data, "
          f"{mismatches} rows with different main columns")
    if mismatches or missing:
        print("  -> Not identical. Check the inputs before using the data.")
    else:
        print("  -> Identical. The topics data is consistent with your earlier download.")
    if "India" not in {r["country"] for r in topics}:
        print("  WARNING: no India rows in the topics data.")


if not os.path.exists(MAIN):
    sys.exit("Cannot find gdelt_main_2015_2026.csv in this folder.")
main = load(MAIN)
summary(main, "5-country file")

found = [p for p in PARTS if os.path.exists(p)]
if found:
    if len(found) < 3:
        sys.exit(f"Found {len(found)} of the 3 topic parts. Missing: "
                 + ", ".join(os.path.basename(p) for p in PARTS if p not in found))
    rows, cols = [], None
    for p in PARTS:
        part = load(p)
        summary(part, os.path.basename(p))
        if cols is None:
            cols = list(part[0].keys())
        elif list(part[0].keys()) != cols:
            sys.exit(f"{os.path.basename(p)} has different columns from part 1. Did it come from the right query?")
        rows += part
    topics = combine(rows, cols)
    summary(topics, "All parts combined")
    check_against_main(main, topics)
    write(topics, cols)

elif os.path.exists(FULL):
    topics = load(FULL)
    summary(topics, "Topics file")
    check_against_main(main, topics)
    write(topics, list(topics[0].keys()))

elif os.path.exists(INDIA):
    india = load(INDIA)
    summary(india, "India file")
    cols = list(main[0].keys())
    if list(india[0].keys()) != cols:
        sys.exit("Column mismatch between the 5-country and India files.")
    combined = main + india
    summary(combined, "Combined")
    write(combined, cols)

else:
    sys.exit("No topics parts, full topics file or India file found in this folder.")


# ---------------------------------------------------------------------------
# Monthly file with news share, abnormal attention and tone
# ---------------------------------------------------------------------------
MONTHLY_OUT = P("gdelt_news_monthly_2015_2026.csv")
WINDOW = 12  # months of history for the abnormal-attention baseline


def monthly(rows):
    cols = rows[0].keys()
    counts = [c for c in cols if c.endswith("_articles") and c != "all_articles"]
    tones = [t for t in TONE_WEIGHT if t in cols]
    by = {}
    for r in rows:
        k = (r["country"], r["day"][:7])
        m = by.setdefault(k, {"days": 0, "all_articles": 0, **{c: 0 for c in counts},
                              **{t + "_w": 0.0 for t in tones}, **{t + "_n": 0.0 for t in tones}})
        m["days"] += 1
        m["all_articles"] += num(r["all_articles"]) or 0
        for c in counts:
            m[c] += num(r[c]) or 0
        for t in tones:
            v, w = num(r[t]), num(r[TONE_WEIGHT[t]]) or 0
            if v is not None and w:
                m[t + "_w"] += v * w
                m[t + "_n"] += w
    out = []
    for country in sorted({k[0] for k in by}):
        months = sorted(k[1] for k in by if k[0] == country)
        history = {c: [] for c in counts}
        for mo in months:
            m = by[(country, mo)]
            row = {"country": country, "month": mo, "days": m["days"], "all_articles": int(m["all_articles"])}
            for c in counts:
                row[c] = int(m[c])
            for t in tones:  # article-weighted monthly tone
                row[t] = m[t + "_w"] / m[t + "_n"] if m[t + "_n"] else ""
            for c in counts:
                name = c.replace("_articles", "")
                share = m[c] / m["all_articles"] if m["all_articles"] else None
                row[name + "_share"] = share if share is not None else ""
                past = history[c][-WINDOW:]
                if share is not None and len(past) == WINDOW:
                    mean = sum(past) / WINDOW
                    sd = (sum((x - mean) ** 2 for x in past) / (WINDOW - 1)) ** 0.5
                    row[name + "_abnormal"] = (share - mean) / sd if sd else ""
                else:
                    row[name + "_abnormal"] = ""
                if share is not None:
                    history[c].append(share)
            out.append(row)
    head = ["country", "month", "days", "all_articles"] + counts + tones
    head += [c.replace("_articles", "") + suf for c in counts for suf in ("_share", "_abnormal")]
    with open(MONTHLY_OUT, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=head)
        w.writeheader(); w.writerows(out)
    first = min((r["month"] for r in out if r.get("local_abnormal") != ""), default="none")
    print(f"Saved {MONTHLY_OUT}")
    print(f"  {len(out)} country-months; abnormal attention starts {first} "
          f"(needs {WINDOW} months of history). Check the 'days' column for partial months.")


final = load(OUT)
monthly(final)
