-- =====================================================================
-- PMP EM News Risk: daily LOCAL and INTERNATIONAL news attention and
-- tone per country, from GDELT Global Knowledge Graph 2.0 (BigQuery)
--
-- WHICH ARTICLES COUNT
-- An article is ABOUT a country if, in that article:
--   - the country (name or adjective, e.g. "Chinese") is mentioned
--     2+ times, including the name itself at least once, OR
--   - cities in the country are mentioned 2+ times AND either the
--     country name appears at least once or the outlet is local
--     (stops misread names like "Pechino Express" counting, while
--     keeping local articles that never name their own country)
-- It is then classed as:
--   LOCAL         if the outlet is based in that country
--   INTERNATIONAL if the outlet is based anywhere else
-- A single passing mention ("made in China") does not count.
--
-- The country NAME itself (e.g. "China") must appear at least once:
-- the adjective alone ("Chinese" x3) is not enough, which removes
-- translated nicknames such as "el Chino".
--
-- TOPIC SPLIT (politics / economy) is in a separate file,
-- gdelt_bigquery_topics.sql, because reading the theme tags roughly
-- triples the data scanned. Both files give one row per day and
-- country, so the outputs can be merged on (day, country).
--
-- HOW TO USE THIS FILE: run the queries in order, one at a time.
--   TEST 1  Check the data format            (one day, small)
--   TEST 2  Check the relevance filter        (one day, small)
--   TEST 3  Check which outlets count local   (one day, small)
--   TEST 4  Check the topic tagging           (for the topics file;
--                                              skip if not needed)
--   TEST 5  Run the main query for ONE month  (check results + size)
--   TEST 6  Diagnose false positives          (one day, run before 5)
--   MAIN    Run the full period               (only after tests pass)
-- Before each run, look at the top right of the editor:
-- "This query will process X GB". Free tier = 1 TB per month.
--
-- To run one query: select (highlight) it and click Run, or paste it
-- into a new editor tab on its own.
-- =====================================================================


-- =====================================================================
-- TEST 1: DATA FORMAT (one day)
-- Look at the V2Locations column. Each entry should end in a number
-- after the last '#' (the character offset). That confirms locations
-- are listed once per MENTION, which the "2+ mentions" rule needs.
-- =====================================================================
SELECT GKGRECORDID, `DATE`, SourceCommonName, DocumentIdentifier,
       V2Tone, V2Locations
FROM `gdelt-bq.gdeltv2.gkg_partitioned`
WHERE _PARTITIONTIME = TIMESTAMP('2024-03-15')
  AND V2Locations LIKE '%#CH#%'
LIMIT 10;


-- =====================================================================
-- TEST 2: RELEVANCE FILTER (one day)
-- 30 random articles that mention China at least once, with the counts
-- and the filter's decision. Open some URLs and judge whether
-- 'counted' is right. To check another country, change 'CH' and the
-- local-outlet pattern (copy it from the countries list below)
-- (TW = Taiwan, KS = South Korea, BR = Brazil, SF = South Africa).
-- =====================================================================
WITH a AS (
  SELECT GKGRECORDID AS doc_id, DocumentIdentifier AS url,
         LOWER(SourceCommonName) AS source, V2Locations
  FROM `gdelt-bq.gdeltv2.gkg_partitioned`
  WHERE _PARTITIONTIME = TIMESTAMP('2024-03-15')
),
m AS (
  SELECT doc_id,
         SPLIT(loc, '#')[SAFE_OFFSET(0)] AS loc_type,
         SPLIT(loc, '#')[SAFE_OFFSET(2)] AS fips
  FROM a, UNNEST(SPLIT(a.V2Locations, ';')) AS loc WHERE loc != ''
),
p AS (
  SELECT doc_id, fips,
         COUNTIF(loc_type = '1')        AS country_mentions,
         COUNTIF(loc_type IN ('3','4')) AS city_mentions
  FROM m GROUP BY doc_id, fips
)
SELECT a.url, a.source, p.country_mentions, p.city_mentions,
       (p.country_mentions >= 2
        OR (p.city_mentions >= 2 AND (p.country_mentions >= 1
            OR REGEXP_CONTAINS(a.source, r'(\.cn$|^xinhuanet\.com$|^cgtn\.com$|^caixinglobal\.com$|^ifeng\.com$|^china\.com$|^donews\.com$|^cnfol\.com$|^sohu\.com$|^qq\.com$|^163\.com$|^eastmoney\.com$|^stcn\.com$)')))) AS counted
FROM a JOIN p ON p.doc_id = a.doc_id AND p.fips = 'CH'
ORDER BY RAND()
LIMIT 30;


-- =====================================================================
-- TEST 3: LOCAL OUTLETS (one day)
-- For each country: the 15 biggest outlets writing about it, and
-- whether the query treats each as LOCAL. Look for well-known local
-- outlets marked FALSE (e.g. a local site on a .com address) and add
-- them to the 'local' pattern in the countries list of the MAIN query.
-- =====================================================================
WITH countries AS (
  SELECT * FROM UNNEST([
    STRUCT('Taiwan' AS country, 'TW' AS fips,
           r'(\.tw$|^taipeitimes\.com$|^udn\.com$|^ettoday\.net$|^setn\.com$|^yam\.com$|^nownews\.com$|^cnyes\.com$|^storm\.mg$)' AS local),
    ('South Korea',  'KS', r'(\.kr$|^koreaherald\.com$|^joins\.com$|^heraldcorp\.com$|^ohmynews\.com$|^newspim\.com$|^hankookilbo\.com$|^etnews\.com$)'),
    ('China',        'CH', r'(\.cn$|^xinhuanet\.com$|^cgtn\.com$|^caixinglobal\.com$|^ifeng\.com$|^china\.com$|^donews\.com$|^cnfol\.com$|^sohu\.com$|^qq\.com$|^163\.com$|^eastmoney\.com$|^stcn\.com$)'),
    ('Brazil',       'BR', r'(\.br$|^globo\.com$|^r7\.com$)'),
    ('South Africa', 'SF', r'(\.za$|^news24\.com$|^sabcnews\.com$|^thesouthafrican\.com$)')
  ])
),
a AS (
  SELECT GKGRECORDID AS doc_id, LOWER(SourceCommonName) AS source, V2Locations
  FROM `gdelt-bq.gdeltv2.gkg_partitioned`
  WHERE _PARTITIONTIME = TIMESTAMP('2024-03-15')
),
m AS (
  SELECT doc_id,
         SPLIT(loc, '#')[SAFE_OFFSET(0)] AS loc_type,
         SPLIT(loc, '#')[SAFE_OFFSET(2)] AS fips
  FROM a, UNNEST(SPLIT(a.V2Locations, ';')) AS loc WHERE loc != ''
),
counts AS (
  SELECT doc_id, fips,
         COUNTIF(loc_type = '1')        AS cm,
         COUNTIF(loc_type IN ('3','4')) AS ci
  FROM m GROUP BY doc_id, fips
),
about AS (
  SELECT c.country, a.source,
         REGEXP_CONTAINS(a.source, c.local) AS treated_as_local
  FROM counts k
  JOIN a ON a.doc_id = k.doc_id
  JOIN countries c ON c.fips = k.fips
  WHERE k.cm >= 2
     OR (k.ci >= 2 AND (k.cm >= 1 OR REGEXP_CONTAINS(a.source, c.local)))
),
ranked AS (
  SELECT country, source, treated_as_local, COUNT(*) AS n_articles,
         ROW_NUMBER() OVER (PARTITION BY country ORDER BY COUNT(*) DESC) AS r
  FROM about
  GROUP BY country, source, treated_as_local
)
SELECT country, source, n_articles, treated_as_local
FROM ranked WHERE r <= 15
ORDER BY country, n_articles DESC;


-- =====================================================================
-- TEST 4: TOPIC TAGGING (one day)
-- (a) 30 random China articles with their topic flags and URL: open a
--     few and check that 'politics' / 'economy' look right.
-- (b) Uncomment part (b) instead to see the 40 most common themes on
--     China articles, to spot important themes the lists miss.
-- =====================================================================
WITH a AS (
  SELECT GKGRECORDID AS doc_id, DocumentIdentifier AS url,
         LOWER(SourceCommonName) AS source, V2Locations, V2Themes
  FROM `gdelt-bq.gdeltv2.gkg_partitioned`
  WHERE _PARTITIONTIME = TIMESTAMP('2024-03-15')
),
m AS (
  SELECT doc_id,
         SPLIT(loc, '#')[SAFE_OFFSET(0)] AS loc_type,
         SPLIT(loc, '#')[SAFE_OFFSET(2)] AS fips
  FROM a, UNNEST(SPLIT(a.V2Locations, ';')) AS loc WHERE loc != ''
),
about AS (
  SELECT m.doc_id FROM m JOIN a USING (doc_id)
  WHERE m.fips = 'CH' GROUP BY m.doc_id, a.source
  HAVING COUNTIF(loc_type = '1') >= 2
      OR (COUNTIF(loc_type IN ('3','4')) >= 2
          AND (COUNTIF(loc_type = '1') >= 1
               OR REGEXP_CONTAINS(a.source, r'(\.cn$|^xinhuanet\.com$|^cgtn\.com$|^caixinglobal\.com$|^ifeng\.com$|^china\.com$|^donews\.com$|^cnfol\.com$|^sohu\.com$|^qq\.com$|^163\.com$|^eastmoney\.com$|^stcn\.com$)')))
)
SELECT a.url,
  REGEXP_CONTAINS(IFNULL(a.V2Themes,''),
    r'(^|;)(ELECTION|LEGISLATION|DEMOCRACY|IMPEACHMENT|CONSTITUTIONAL|GOV_|TAX_POLITICAL_PARTY|POLITICAL_TURMOIL|PROTEST|CORRUPTION|REBELLION|COUP)') AS politics,
  REGEXP_CONTAINS(IFNULL(a.V2Themes,''), r'(^|;)ECON_') AS economy
FROM about b JOIN a USING (doc_id)
ORDER BY RAND()
LIMIT 30;

/*  (b) most common themes on China articles
WITH a AS (
  SELECT GKGRECORDID AS doc_id, LOWER(SourceCommonName) AS source,
         V2Locations, V2Themes
  FROM `gdelt-bq.gdeltv2.gkg_partitioned`
  WHERE _PARTITIONTIME = TIMESTAMP('2024-03-15')
),
m AS (
  SELECT doc_id, SPLIT(loc, '#')[SAFE_OFFSET(0)] AS loc_type,
         SPLIT(loc, '#')[SAFE_OFFSET(2)] AS fips
  FROM a, UNNEST(SPLIT(a.V2Locations, ';')) AS loc WHERE loc != ''
),
about AS (
  SELECT m.doc_id FROM m JOIN a USING (doc_id)
  WHERE m.fips = 'CH' GROUP BY m.doc_id, a.source
  HAVING COUNTIF(loc_type = '1') >= 2
      OR (COUNTIF(loc_type IN ('3','4')) >= 2
          AND (COUNTIF(loc_type = '1') >= 1
               OR REGEXP_CONTAINS(a.source, r'(\.cn$|^xinhuanet\.com$|^cgtn\.com$|^caixinglobal\.com$|^ifeng\.com$|^china\.com$|^donews\.com$|^cnfol\.com$|^sohu\.com$|^qq\.com$|^163\.com$|^eastmoney\.com$|^stcn\.com$)')))
),
th AS (
  SELECT DISTINCT b.doc_id, SPLIT(t, ',')[SAFE_OFFSET(0)] AS theme
  FROM about b JOIN a USING (doc_id), UNNEST(SPLIT(a.V2Themes, ';')) AS t
  WHERE t != ''
)
SELECT theme, COUNT(*) AS n_articles FROM th
GROUP BY theme ORDER BY n_articles DESC LIMIT 40;
*/


-- =====================================================================
-- TEST 6: DIAGNOSE FALSE POSITIVES (one day)
-- Shows, for 9 articles that passed the China filter in Test 4 but
-- look unrelated: every China-tagged name GDELT found, where in the
-- text it appears (character offset), the article length, and whether
-- the article was machine-translated (TranslationInfo not empty).
-- =====================================================================
WITH a AS (
  SELECT DocumentIdentifier AS url, TranslationInfo,
         SAFE_CAST(SPLIT(V2Tone, ',')[SAFE_OFFSET(6)] AS INT64) AS word_count,
         V2Locations
  FROM `gdelt-bq.gdeltv2.gkg_partitioned`
  WHERE _PARTITIONTIME = TIMESTAMP('2024-03-15')
    AND DocumentIdentifier IN (
      'https://www.rtl.be/actu/monde/international/cryptomonnaies-40-50-ans-de-prison-requis-contre-sam-bankman-fried/2024-03-15/article/648605',
      'https://news.okezone.com/read/2024/03/15/340/2983708/program-desa-brilian-kian-dilirik-bagaimana-cara-daftarnya',
      'https://www.quicomo.it/politica/emilio-russo-segretario-commissione-inchiesta-orlandi.html',
      'https://exitoina.perfil.com/noticias/destacada/bautista-mascia-furioso-con-el-chino-luego-de-que-no-salvara-de-placa-casi-lo-mato.phtml',
      'https://www.marica.bg/region/pazardjik/zadarjaha-tiyneydjarka-i-mlada-jena-s-droga',
      'https://www.ziarelive.ro/stiri/boxer-legitimat-la-csm-bacau-selectionat-in-lotul-de-tineret-al-romaniei-cu-care-va-merge-la-europene.html',
      'https://www.zazoom.it/2024-03-15/i-piatti-della-dolce-vita-caprese-arrivano-a-roma/14437718/',
      'https://www.money.pl/pieniadze/ile-kosztuje-frank-szwajcarski-kurs-franka-do-zlotego-pln-chf-15-03-2024-7006144774294240a.html',
      'https://www.macg.co/aapl/2024/03/un-commentaire-financier-de-tim-cook-sur-la-chine-coute-490-millions-apple-142707')
)
SELECT a.url,
       a.TranslationInfo != '' AND a.TranslationInfo IS NOT NULL AS translated,
       a.word_count,
       STRING_AGG(CONCAT(SPLIT(loc,'#')[SAFE_OFFSET(1)], ' @', SPLIT(loc,'#')[SAFE_OFFSET(8)]), ' | ')
         AS china_mentions_and_positions
FROM a, UNNEST(SPLIT(a.V2Locations, ';')) AS loc
WHERE SPLIT(loc,'#')[SAFE_OFFSET(2)] = 'CH'
GROUP BY a.url, translated, a.word_count;


-- =====================================================================
-- MAIN QUERY (no theme tags)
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
           r'(\.za$|^news24\.com$|^sabcnews\.com$|^thesouthafrican\.com$)')
  ])
),

articles AS (
  SELECT
    GKGRECORDID AS doc_id,
    DATE(PARSE_TIMESTAMP('%Y%m%d%H%M%S', CAST(`DATE` AS STRING))) AS day,
    LOWER(SourceCommonName) AS source,
    SAFE_CAST(SPLIT(V2Tone, ',')[SAFE_OFFSET(0)] AS FLOAT64) AS tone,
    V2Locations
  FROM `gdelt-bq.gdeltv2.gkg_partitioned`
  WHERE _PARTITIONTIME >= TIMESTAMP('2024-03-01')   -- start date
    AND _PARTITIONTIME <  TIMESTAMP('2024-04-01')   -- end date (exclusive)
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
  SELECT a.day, a.tone, c.country,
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
  COUNTIF(k.is_local)                   AS local_articles,
  COUNTIF(NOT k.is_local)               AS intl_articles,
  AVG(IF(k.is_local, k.tone, NULL))     AS local_tone,
  AVG(IF(NOT k.is_local, k.tone, NULL)) AS intl_tone,
  t.all_articles
FROM classified k
JOIN totals t USING (day)
GROUP BY k.day, k.country, t.all_articles
ORDER BY k.country, k.day;
