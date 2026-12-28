-- =====================================================================
-- Run this query in three date ranges (each stays under BigQuery's free
-- 1 TB per month). Change the two dates in the WHERE clause each time:
--   Part 1: 2015-03-01 to 2018-01-01   (about 860 GB)
--   Part 2: 2018-01-01 to 2022-01-01   (about 760 GB)
--   Part 3: 2022-01-01 to 2026-12-08
-- Save each result as data/gdelt_topics_partN.csv; src/merge_news.py
-- combines them.
-- =====================================================================

-- =====================================================================
-- PMP EM News Risk: TOPIC SPLIT (politics / economy) per country/day
-- Companion to gdelt_bigquery.sql (5 countries) and gdelt_bigquery_india.sql.
-- Covers all 6 countries including India. Uses exactly the same article
-- filter and local/international split, and adds GDELT's theme tags:
--   POLITICS = core political themes: elections, legislation, parties,
--              government reform, impeachment, protests, corruption, coups
--              (generic 'government' / 'leader' mentions excluded)
--   ECONOMY  = any ECON_ theme (markets, inflation, rates, trade...)
-- An article can be both or neither.
--
-- Output: one row per (day, country) for all 6 countries, with BOTH the
-- main columns (local/intl articles and tone, all_articles) and the
-- topic columns. For India this replaces gdelt_bigquery_india.sql; for
-- the other 5 countries the main columns should match your earlier file
-- (merge_news.py checks this).
--
-- Reading the theme tags makes this query scan roughly 2-3x more data
-- than the main one. Full period: 2015-03-01 to 2026-12-08 (GDELT's
-- country codes are unreliable before March 2015). Run it for ONE month first and check the size
-- estimate; multiply by 120 for the full period. If that is above the
-- free 1 TB, run 2017-2021 one month and 2022-2026 the next.
--
-- Optional check first: TEST 4 in gdelt_bigquery.sql shows topic flags
-- for 30 sample articles, and part (b) lists the most common themes.
-- =====================================================================

-- =====================================================================
-- TOPICS QUERY: politics / economy split (run by a second account)
-- TEST 5: run it first with the dates set to ONE month (as below).
--   Check: one row per country per day, sensible numbers, and note
--   the size estimate. Size for the full period is roughly
--   (one-month size) x 120.
-- Then change the two dates to 2015-03-01 and 2026-12-08 for the
-- full period (or run year by year), and Save Results > CSV.
-- =====================================================================
WITH countries AS (
  -- name  = the country's name exactly as GDELT writes it
  -- local = outlets treated as based in the country (web domain
  --         ending, plus known local outlets on other addresses)
  SELECT * FROM UNNEST([
    STRUCT('Taiwan' AS country, 'TW' AS fips, 'Taiwan' AS name,
           r'(\.tw$|^taipeitimes\.com$|^udn\.com$|^ettoday\.net$|^setn\.com$|^yam\.com$|^nownews\.com$|^cnyes\.com$|^storm\.mg$)' AS local),
    ('South Korea',  'KS', 'South Korea',
           r'(\.kr$|^koreaherald\.com$|^joins\.com$|^heraldcorp\.com$|^ohmynews\.com$|^newspim\.com$|^hankookilbo\.com$|^etnews\.com$)'),
    ('China',        'CH', 'China',
           r'(\.cn$|^xinhuanet\.com$|^cgtn\.com$|^caixinglobal\.com$|^ifeng\.com$|^china\.com$|^donews\.com$|^cnfol\.com$|^sohu\.com$|^qq\.com$|^163\.com$|^eastmoney\.com$|^stcn\.com$)'),
    ('Brazil',       'BR', 'Brazil',
           r'(\.br$|^globo\.com$|^r7\.com$)'),
    ('South Africa', 'SF', 'South Africa',
           r'(\.za$|^news24\.com$|^sabcnews\.com$|^thesouthafrican\.com$)'),
    ('India',        'IN', 'India',
           r'(\.in$|^indiatimes\.com$|^hindustantimes\.com$|^ndtv\.com$|^thehindu\.com$|^thehindubusinessline\.com$|^livemint\.com$|^business-standard\.com$|^moneycontrol\.com$|^news18\.com$|^indianexpress\.com$|^newindianexpress\.com$|^firstpost\.com$|^financialexpress\.com$|^deccanherald\.com$|^tribuneindia\.com$|^india\.com$|^oneindia\.com$|^republicworld\.com$|^dnaindia\.com$|^outlookindia\.com$|^thequint\.com$|^telegraphindia\.com$|^devdiscourse\.com$|^lokmat\.com$|^jagran\.com$|^bhaskar\.com$|^amarujala\.com$|^abplive\.com$|^ptinews\.com$|^webindia123\.com$|^prokerala\.com$|^livehindustan\.com$)')
  ])
),

articles AS (
  SELECT
    GKGRECORDID AS doc_id,
    DATE(PARSE_TIMESTAMP('%Y%m%d%H%M%S', CAST(`DATE` AS STRING))) AS day,
    LOWER(SourceCommonName) AS source,
    SAFE_CAST(SPLIT(V2Tone, ',')[SAFE_OFFSET(0)] AS FLOAT64) AS tone,
    REGEXP_CONTAINS(IFNULL(V2Themes,''),
      r'(^|;)(ELECTION|LEGISLATION|DEMOCRACY|IMPEACHMENT|CONSTITUTIONAL|GOV_|TAX_POLITICAL_PARTY|POLITICAL_TURMOIL|PROTEST|CORRUPTION|REBELLION|COUP)') AS politics,
    REGEXP_CONTAINS(IFNULL(V2Themes,''), r'(^|;)ECON_') AS economy,
    V2Locations
  FROM `gdelt-bq.gdeltv2.gkg_partitioned`
  WHERE _PARTITIONTIME >= TIMESTAMP('2015-03-01')   -- start date
    AND _PARTITIONTIME <  TIMESTAMP('2018-01-01')   -- end date (exclusive)
),

mentions AS (
  SELECT a.doc_id,
         SPLIT(loc, '#')[SAFE_OFFSET(0)] AS loc_type,
         SPLIT(loc, '#')[SAFE_OFFSET(1)] AS loc_name,
         SPLIT(loc, '#')[SAFE_OFFSET(2)] AS fips
  FROM articles a, UNNEST(SPLIT(a.V2Locations, ';')) AS loc
  WHERE loc != ''
),

-- Per article and country: all country mentions (name or adjective),
-- mentions of the name itself, and city mentions
counts AS (
  SELECT m.doc_id, m.fips,
         COUNTIF(m.loc_type = '1')                       AS cm,
         COUNTIF(m.loc_type = '1' AND m.loc_name = c.name) AS nm,
         COUNTIF(m.loc_type IN ('3','4'))                AS ci
  FROM mentions m
  JOIN countries c ON c.fips = m.fips
  GROUP BY m.doc_id, m.fips
),

-- Articles that are ABOUT each country, classed local / international
classified AS (
  SELECT a.day, a.tone, a.politics, a.economy, c.country,
         REGEXP_CONTAINS(a.source, c.local) AS is_local
  FROM counts k
  JOIN articles a ON a.doc_id = k.doc_id
  JOIN countries c ON c.fips = k.fips
  WHERE (k.cm >= 2 AND k.nm >= 1)
     OR (k.ci >= 2 AND (k.nm >= 1 OR REGEXP_CONTAINS(a.source, c.local)))
),

totals AS (
  SELECT day, COUNT(*) AS all_articles FROM articles GROUP BY day
)

SELECT
  k.day,
  k.country,
  -- main columns (identical definitions to gdelt_bigquery.sql)
  COUNTIF(k.is_local)                                  AS local_articles,
  COUNTIF(NOT k.is_local)                              AS intl_articles,
  AVG(IF(k.is_local, k.tone, NULL))                    AS local_tone,
  AVG(IF(NOT k.is_local, k.tone, NULL))                AS intl_tone,
  t.all_articles,
  -- topic split
  COUNTIF(k.is_local AND k.politics)                   AS local_politics_articles,
  COUNTIF(k.is_local AND k.economy)                    AS local_economy_articles,
  COUNTIF(NOT k.is_local AND k.politics)               AS intl_politics_articles,
  COUNTIF(NOT k.is_local AND k.economy)                AS intl_economy_articles,
  AVG(IF(k.is_local AND k.politics, k.tone, NULL))     AS local_politics_tone,
  AVG(IF(k.is_local AND k.economy, k.tone, NULL))      AS local_economy_tone,
  AVG(IF(NOT k.is_local AND k.politics, k.tone, NULL)) AS intl_politics_tone,
  AVG(IF(NOT k.is_local AND k.economy, k.tone, NULL))  AS intl_economy_tone
FROM classified k
JOIN totals t USING (day)
GROUP BY k.day, k.country, t.all_articles
ORDER BY k.country, k.day;
