-- Dance Crowdfunding Analysis
-- Market Benchmarking and Historical Trends
-- Database engine: DuckDB
-- Run from the repository root.

-- 1. Data Set View Creation
CREATE OR REPLACE VIEW campaigns AS
    SELECT *
    FROM read_parquet('Data/Processed/kickstarter_newfeatures.parquet');

-- 2. Cross-category market benchmarking
SELECT CATEGORY,
       COUNT(*) AS campaign_count,
       ROUND(AVG(SUCCESS_COMPLETED) * 100, 2) AS success_rate_pct
FROM campaigns
WHERE SUCCESS_COMPLETED IS NOT NULL
GROUP BY CATEGORY
HAVING COUNT(*) >= 1000
ORDER BY success_rate_pct DESC;

-- 3. Combined non-dance performing arts benchmark
SELECT COUNT(*) AS campaign_count,
            SUM(SUCCESS_COMPLETED) AS total_successful_campaigns,
            ROUND(AVG(SUCCESS_COMPLETED) * 100,2) AS pooled_success_rate_pct
    FROM campaigns
    WHERE CATEGORY IN ('Music', 'Theater')
    AND SUCCESS_COMPLETED IS NOT NULL;

-- 4. Performing arts campaign counts
SELECT CATEGORY,
        COUNT(*) AS campaign_count,
        SUM(SUCCESS_COMPLETED) AS successful_campaign_count
    FROM campaigns
    WHERE CATEGORY IN ('Dance','Music', 'Theater')
    AND SUCCESS_COMPLETED IS NOT NULL
    GROUP BY CATEGORY;

-- 5. Annual Market Trends
SELECT LAUNCH_YEAR,
           CATEGORY,
           COUNT(*) AS eligible_campaign_count,
           SUM(SUCCESS_COMPLETED) AS total_successful_campaigns,
           ROUND(AVG(SUCCESS_COMPLETED) * 100, 2) AS success_rate_pct
    FROM campaigns
    WHERE CATEGORY IN ('Dance', 'Music', 'Theater')
        AND SUCCESS_COMPLETED IS NOT NULL
        AND LAUNCH_YEAR IS NOT NULL
    GROUP BY LAUNCH_YEAR, CATEGORY
    ORDER BY LAUNCH_YEAR, CATEGORY;