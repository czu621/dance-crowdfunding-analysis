-- Dance Crowdfunding Analysis | Day 8: SQL Campaign Segmentation
-- DuckDB SQL. Run from the repository root so the Parquet path resolves.
-- If running from the SQL/ directory or Notebooks/, prefix the path with ../.
-- Primary outcome: SUCCESS_COMPLETED (eligible binary outcomes only).

-- 1. Data Preparation
-- 1.1 Load the feature-engineered dataset.
CREATE OR REPLACE VIEW campaigns AS
SELECT *
FROM read_parquet('Data/Processed/kickstarter_newfeatures.parquet');

-- 1.2 Audit eligibility in the three performing arts categories.
SELECT
    CATEGORY,
    COUNT(*) AS total_campaigns,
    SUM(CASE WHEN GOAL_IN_USD IS NULL OR GOAL_IN_USD <= 0
        THEN 1 ELSE 0 END) AS invalid_goal,
    SUM(CASE WHEN CAMPAIGN_DURATION_DAYS IS NULL OR CAMPAIGN_DURATION_DAYS <= 0
        THEN 1 ELSE 0 END) AS invalid_duration,
    SUM(CASE WHEN SUCCESS_COMPLETED IS NULL OR SUCCESS_COMPLETED NOT IN (0, 1)
        THEN 1 ELSE 0 END) AS ineligible_outcome,
    SUM(CASE WHEN GOAL_IN_USD > 0
        AND CAMPAIGN_DURATION_DAYS > 0
        AND SUCCESS_COMPLETED IN (0, 1)
        THEN 1 ELSE 0 END) AS eligible_campaigns
FROM campaigns
WHERE CATEGORY IN ('Dance', 'Music', 'Theater')
GROUP BY CATEGORY
ORDER BY CATEGORY;

-- 1.3 Define the reusable analytical sample.
CREATE OR REPLACE VIEW eligible_campaigns AS
SELECT *
FROM campaigns
WHERE CATEGORY IN ('Dance', 'Music', 'Theater')
    AND GOAL_IN_USD > 0
    AND CAMPAIGN_DURATION_DAYS > 0
    AND SUCCESS_COMPLETED IN (0, 1);

-- 2. Campaign Segmentation
-- 2.1 Assign funding-goal and duration bands. Preserve the 30-day category.
CREATE OR REPLACE VIEW segmented_campaigns AS
SELECT
    CATEGORY,
    GOAL_IN_USD,
    CAMPAIGN_DURATION_DAYS,
    SUCCESS_COMPLETED,
    CASE
        WHEN GOAL_IN_USD < 1000 THEN 'Under $1,000'
        WHEN GOAL_IN_USD < 3000 THEN '$1,000–<$3,000'
        WHEN GOAL_IN_USD < 10000 THEN '$3,000–<$10,000'
        ELSE '$10,000+'
    END AS goal_band,
    CASE
        WHEN CAMPAIGN_DURATION_DAYS < 16 THEN '1–15 Days'
        WHEN CAMPAIGN_DURATION_DAYS < 30 THEN '16–29 Days'
        WHEN CAMPAIGN_DURATION_DAYS < 31 THEN '30 Days'
        WHEN CAMPAIGN_DURATION_DAYS < 46 THEN '31–45 Days'
        WHEN CAMPAIGN_DURATION_DAYS < 61 THEN '46–60 Days'
        ELSE 'Over 60 Days'
    END AS duration_band
FROM eligible_campaigns;

-- 2.2 Calculate campaign volume and success rate for each joint segment.
CREATE OR REPLACE VIEW segment_summary AS
SELECT
    CATEGORY,
    goal_band,
    duration_band,
    COUNT(*) AS total_campaigns,
    SUM(SUCCESS_COMPLETED) AS successful_campaigns,
    AVG(SUCCESS_COMPLETED) AS success_rate
FROM segmented_campaigns
GROUP BY CATEGORY, goal_band, duration_band;

-- Inspect all Dance segments before applying a minimum sample size.
SELECT *
FROM segment_summary
WHERE CATEGORY = 'Dance'
ORDER BY success_rate DESC;

-- 3. Segment Performance Ranking
-- 3.1–3.2 Require at least 30 campaigns and rank within each category.
-- The threshold is a practical screen, not a test of statistical significance.
CREATE OR REPLACE VIEW ranked_segments AS
SELECT
    CATEGORY,
    goal_band,
    duration_band,
    total_campaigns,
    successful_campaigns,
    success_rate,
    RANK() OVER (
        PARTITION BY CATEGORY
        ORDER BY success_rate DESC
    ) AS success_rank
FROM segment_summary
WHERE total_campaigns >= 30;

-- Show the top three ranks per category (ties may yield more than three rows).
SELECT *
FROM ranked_segments
WHERE success_rank <= 3
ORDER BY CATEGORY, success_rank;

-- 4. Comparative Benchmarking
-- 4.1 Match Dance segments with eligible Music and Theater segments.
-- LEFT JOIN retains Dance segments even when a peer benchmark is unavailable.
CREATE OR REPLACE VIEW segment_comparison AS
WITH dance_segments AS (
    SELECT *
    FROM ranked_segments
    WHERE CATEGORY = 'Dance'
),
music_segments AS (
    SELECT *
    FROM ranked_segments
    WHERE CATEGORY = 'Music'
),
theater_segments AS (
    SELECT *
    FROM ranked_segments
    WHERE CATEGORY = 'Theater'
)
SELECT
    d.goal_band,
    d.duration_band,
    d.total_campaigns AS dance_count,
    d.success_rate AS dance_success_rate,
    m.total_campaigns AS music_count,
    m.success_rate AS music_success_rate,
    t.total_campaigns AS theater_count,
    t.success_rate AS theater_success_rate,
    100 * (d.success_rate - m.success_rate) AS dance_music_gap_pp,
    100 * (d.success_rate - t.success_rate) AS dance_theater_gap_pp
FROM dance_segments AS d
LEFT JOIN music_segments AS m
    ON d.goal_band = m.goal_band
    AND d.duration_band = m.duration_band
LEFT JOIN theater_segments AS t
    ON d.goal_band = t.goal_band
    AND d.duration_band = t.duration_band;

-- Positive gaps indicate higher Dance success rates (percentage points).
-- NULL peer rates/gaps represent unavailable benchmarks, not zero success.
SELECT *
FROM segment_comparison
ORDER BY dance_success_rate DESC;

-- 4.2 Composition-Adjusted Benchmarking
-- Restrict comparisons to the same segments across all three categories.
-- Standardized rates use Dance counts as weights; unadjusted peer rates use
-- their own counts. Coverage is calculated against all eligible Dance campaigns.
WITH matched_segments AS (
    SELECT *
    FROM segment_comparison
    WHERE music_success_rate IS NOT NULL
        AND theater_success_rate IS NOT NULL
),
adjusted_rates AS (
    SELECT
        COUNT(*) AS matched_segment_count,
        SUM(dance_count) AS matched_dance_campaigns,
        SUM(dance_count * dance_success_rate)
            / SUM(dance_count) AS dance_rate,
        SUM(dance_count * music_success_rate)
            / SUM(dance_count) AS adjusted_music_rate,
        SUM(dance_count * theater_success_rate)
            / SUM(dance_count) AS adjusted_theater_rate,
        SUM(music_count * music_success_rate)
            / SUM(music_count) AS unadjusted_music_rate,
        SUM(theater_count * theater_success_rate)
            / SUM(theater_count) AS unadjusted_theater_rate
    FROM matched_segments
)
SELECT
    *,
    100 * (dance_rate - adjusted_music_rate) AS adjusted_music_gap_pp,
    100 * (dance_rate - adjusted_theater_rate) AS adjusted_theater_gap_pp,
    100 * (dance_rate - unadjusted_music_rate) AS unadjusted_music_gap_pp,
    100 * (dance_rate - unadjusted_theater_rate) AS unadjusted_theater_gap_pp,
    100.0 * matched_dance_campaigns / (
        SELECT COUNT(*)
        FROM eligible_campaigns
        WHERE CATEGORY = 'Dance'
    ) AS coverage_pct
FROM adjusted_rates;

-- Rates are proportions (0–1); gap_pp is measured in percentage points
-- (−100 to 100); coverage_pct is a percentage (0–100).
-- All comparisons are descriptive, not causal.
