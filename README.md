# Reading the Headlines: News Attention and Risk in Emerging Markets

Can news about a country tell us anything about its stock market risk before the market moves? And is it useful for an emerging-markets portfolio?

This project was done for the Emerging Markets team of the Portfolio Management Program (PMP) in Vienna, December 2026, by Charles Morton and Melaniia Skupova. This repository contains the news data pipeline I built: GDELT queries in BigQuery, cleaning and merging in Python, and the abnormal-attention measure.

![Abnormal international attention to politics](results/abnormal_attention_intl_politics.png)

## The question

Calomiris & Mamaysky (2019) show that news measures built from Reuters articles help explain emerging-market returns, volatility and drawdowns, especially over 12 months. We asked two things:

1. **Replication:** does their result hold on the six markets we invest in (Taiwan, South Korea, China, India, Brazil, South Africa), using free global news data from 2015 to 2026?
2. **Extension:** does news add anything for next-month volatility once you know **implied volatility**, the options market's own 30-day forecast?

## Data

| Data | Source | In this repo? |
|---|---|---|
| News article counts, themes and tone | GDELT Global Knowledge Graph 2.0, via Google BigQuery | Yes (`data/`) |
| Equity index prices (MSCI country indices, USD) | Bloomberg | No, licensed |
| 30-day at-the-money implied volatility (country ETFs) | OptionMetrics (WRDS), Bloomberg | No, licensed |
| Country geopolitical risk index | Caldara & Iacoviello | No, freely downloadable from the authors |

## How the news data is built

**1. Which articles count (`sql/01_country_news_main.sql`).** An article is about a country if the country is mentioned at least twice, including its name at least once, or if cities in the country are mentioned twice and the outlet is local or the country is named. A single passing mention ("made in China") doesn't count.

**2. Local vs international.** Each article is classed as local if the outlet is based in that country, and international otherwise. This matters: China's local coverage is clearly positive in tone while its international coverage is negative.

**3. Topics (`sql/02_country_news_topics.sql`).** Using GDELT's theme tags, articles are tagged as politics (elections, legislation, protests, corruption, coups) and/or economy (any economic theme). The full 2015–2026 pull is split into three date ranges so each stays within BigQuery's free tier of 1 TB a month.

**4. Merging and monthly measures (`src/merge_news.py`).** It combines the daily files, checks them against the earlier download, and builds a monthly file with:
- each country's **share** of all GDELT articles. Shares are used rather than counts because GDELT's total volume roughly halved over the sample;
- article-weighted monthly **tone**, local and international, by topic;
- **abnormal attention:** this month's share compared with the previous 12 months, as a z-score, so a manager could compute it in real time with no look-ahead.

**5. Check against real events (`src/plot_attention.py`).** The biggest spikes line up with real events: Taiwan in August 2022 (Pelosi visit and Chinese military drills), South Korea in December 2024 (martial law), Brazil in October 2022 (election).

## Method

The models were estimated in R by my co-author, and that code isn't included here.

- **Replication:** the paper's design on our six markets. A monthly country panel with country fixed effects; four outcomes (1-month and 12-month returns, next-month volatility, 12-month drawdown); a baseline model compared with baseline + news. Driscoll–Kraay standard errors, because markets move together and 12-month windows overlap. Out of sample: elastic net in 60-month rolling windows and the paper's portfolio rule.
- **Extension:** Model A (past realised vol + implied vol) vs Model B (A + abnormal attention, tone and geopolitical risk). Out-of-sample forecasts from January 2020 on an expanding window, compared with the Clark–West test.

## Results

**The paper's pattern holds in sample, but not out of sample.**

| | Our R² (baseline → + news) | Paper, EM |
|---|---|---|
| 12-month returns | 0.09 → 0.14 (news jointly p < 0.001) | 0.07 → 0.13 |
| 12-month drawdowns | 0.07 → 0.11 (p ≈ 0.04) | 0.06 → 0.12 |
| Next-month volatility | 0.323 → 0.329 (not significant) | 0.374 → 0.376 |

- Out of sample, adding news made 12-month return and drawdown forecasts worse, and the news-based portfolio was no better than the baseline (+0.11% a year, t = 0.05). The paper found +5.5% a year of extra alpha in EM.
- **Against implied vol, news adds very little.** In sample, R² rises from 0.419 to 0.432, and only international attention to a country's politics stands out (−3.2% next-month volatility per standard deviation, p = 0.07). Out of sample, the forecast error is essentially unchanged.
- **Takeaway for a portfolio:** the options market already prices most of what these news measures capture for next month. A monthly news dashboard is useful as an early-warning flag, not as a trading signal.

## Limitations

- **Little data:** six markets and about five years of out-of-sample tests (the paper had 28 emerging markets and 13 years), so small gains are hard to detect.
- **Tone uses GDELT's general dictionary,** not the Loughran–McDonald finance dictionary used in the paper. GDELT does record Loughran–McDonald word counts in its GCAM field, which would be the next step.
- **No entropy measure,** because GDELT doesn't provide article text.
- Two topics (politics and economy) instead of the paper's five.

## How to run

1. In the [Google BigQuery console](https://console.cloud.google.com/bigquery), run the test queries in `sql/01_country_news_main.sql` one at a time, then the main query. Check the size estimate before each run.
2. Run `sql/02_country_news_topics.sql` for the three date ranges and save the results as `data/gdelt_topics_part1.csv`, `data/gdelt_topics_part2.csv` and `data/gdelt_topics_part3.csv`.
3. `python3 src/merge_news.py` builds the daily and monthly files.
4. `python3 src/plot_attention.py` makes the chart (needs pandas, numpy and matplotlib).

The finished daily and monthly files are already in `data/`, so steps 3 and 4 can be run straight away (step 3 also needs the raw query outputs).

## Reference

Calomiris, C. & Mamaysky, H. (2019). How news and its context drive risk and returns around the world. *Journal of Financial Economics*, 133(2), 299–336.
