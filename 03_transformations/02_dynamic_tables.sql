/*
================================================================================
CRACK MARGIN SENTINEL - DYNAMIC TABLES
================================================================================
Creates Dynamic Tables for real-time exposure calculation and monitoring.

Dynamic Table Hierarchy:
1. BOOK_POSITIONS - Net volume by book, commodity, and month
2. BOOK_MTM - Mark-to-market per position
3. BOOK_EXPOSURE - Net crack exposure and limit utilization
4. EXPOSURE_HISTORY - Historical snapshots for ML training

Prerequisites:
1. Run 01_supporting_tables.sql first
2. Load data into RAW tables

================================================================================
*/

USE DATABASE CRACK_MARGIN_SENTINEL;
USE SCHEMA ANALYTICS;

-- ============================================================================
-- BOOK_POSITIONS: Net volume by book, commodity, and delivery month
-- Lag: 1 minute for near-real-time updates
-- ============================================================================

CREATE OR REPLACE DYNAMIC TABLE BOOK_POSITIONS
    TARGET_LAG = '1 minute'
    WAREHOUSE = COMPUTE_WH  -- Adjust to your warehouse
AS
SELECT
    BOOK_ID,
    DELIVERY_MONTH,
    COMMODITY_TYPE,

    -- Physical positions
    SUM(CASE WHEN BUY_SELL = 'BUY' THEN VOLUME_BBL ELSE 0 END) AS PHYSICAL_LONG_BBL,
    SUM(CASE WHEN BUY_SELL = 'SELL' THEN VOLUME_BBL ELSE 0 END) AS PHYSICAL_SHORT_BBL,
    SUM(CASE
        WHEN BUY_SELL = 'BUY' THEN VOLUME_BBL
        ELSE -VOLUME_BBL
    END) AS PHYSICAL_NET_BBL,

    -- Exposure (adjusted for commodity type)
    SUM(EXPOSURE_BBL) AS GROSS_EXPOSURE_BBL,

    -- Deal counts
    COUNT(DISTINCT DEAL_ID) AS DEAL_COUNT,

    -- Latest trade timestamp
    MAX(TRADE_TS) AS LAST_TRADE_TS,

    CURRENT_TIMESTAMP() AS REFRESHED_AT

FROM V_DEAL_EXPOSURE
GROUP BY BOOK_ID, DELIVERY_MONTH, COMMODITY_TYPE;

-- ============================================================================
-- HEDGE_POSITIONS: Net hedge volume by book and delivery month
-- ============================================================================

CREATE OR REPLACE DYNAMIC TABLE HEDGE_POSITIONS
    TARGET_LAG = '1 minute'
    WAREHOUSE = COMPUTE_WH
AS
SELECT
    BOOK_ID,
    DELIVERY_MONTH,
    BENCHMARK,

    -- Hedge positions
    SUM(CASE WHEN BUY_SELL = 'BUY' THEN VOLUME_BBL ELSE 0 END) AS HEDGE_LONG_BBL,
    SUM(CASE WHEN BUY_SELL = 'SELL' THEN VOLUME_BBL ELSE 0 END) AS HEDGE_SHORT_BBL,
    SUM(HEDGE_EXPOSURE_BBL) AS HEDGE_NET_EXPOSURE_BBL,

    -- Trade counts
    COUNT(DISTINCT TRADE_ID) AS TRADE_COUNT,

    -- Latest trade timestamp
    MAX(TRADE_TS) AS LAST_TRADE_TS,

    CURRENT_TIMESTAMP() AS REFRESHED_AT

FROM V_HEDGE_EXPOSURE
GROUP BY BOOK_ID, DELIVERY_MONTH, BENCHMARK;

-- ============================================================================
-- BOOK_MTM: Mark-to-market per position
-- Uses latest prices to calculate current value
-- ============================================================================

CREATE OR REPLACE DYNAMIC TABLE BOOK_MTM
    TARGET_LAG = '1 minute'
    WAREHOUSE = COMPUTE_WH
AS
WITH physical_mtm AS (
    SELECT
        d.BOOK_ID,
        d.DELIVERY_MONTH,
        d.DEAL_ID,
        d.GRADE,
        d.BUY_SELL,
        d.VOLUME_BBL,
        d.PRICE_BASIS,
        d.PREMIUM,
        c.BENCHMARK,
        p.PRICE AS CURRENT_PRICE,
        -- MTM = (current price - deal price) * volume * direction
        -- For simplicity, using benchmark + premium as deal price proxy
        CASE
            WHEN d.BUY_SELL = 'BUY' THEN
                (p.PRICE - (p.PRICE + COALESCE(d.PREMIUM, 0))) * d.VOLUME_BBL
            ELSE
                ((p.PRICE + COALESCE(d.PREMIUM, 0)) - p.PRICE) * d.VOLUME_BBL
        END AS MTM_USD
    FROM RAW.PHYSICAL_DEALS d
    LEFT JOIN V_COMMODITY_INFO c ON d.GRADE = c.GRADE
    LEFT JOIN V_LATEST_PRICES p ON c.BENCHMARK = p.BENCHMARK
        AND d.DELIVERY_MONTH = p.TENOR_MONTH
),
hedge_mtm AS (
    SELECT
        h.BOOK_ID,
        h.TENOR_MONTH AS DELIVERY_MONTH,
        h.TRADE_ID,
        h.BENCHMARK,
        h.BUY_SELL,
        h.VOLUME_BBL,
        h.TRADE_PRICE,
        p.PRICE AS CURRENT_PRICE,
        -- Hedge MTM = (current price - trade price) * volume * direction
        CASE
            WHEN h.BUY_SELL = 'BUY' THEN
                (p.PRICE - h.TRADE_PRICE) * h.VOLUME_BBL
            ELSE
                (h.TRADE_PRICE - p.PRICE) * h.VOLUME_BBL
        END AS MTM_USD
    FROM RAW.HEDGE_TRADES h
    LEFT JOIN V_LATEST_PRICES p ON h.BENCHMARK = p.BENCHMARK
        AND h.TENOR_MONTH = p.TENOR_MONTH
)
SELECT
    BOOK_ID,
    DELIVERY_MONTH,
    SUM(CASE WHEN SOURCE = 'PHYSICAL' THEN MTM_USD ELSE 0 END) AS PHYSICAL_MTM_USD,
    SUM(CASE WHEN SOURCE = 'HEDGE' THEN MTM_USD ELSE 0 END) AS HEDGE_MTM_USD,
    SUM(MTM_USD) AS TOTAL_MTM_USD,
    COUNT(DISTINCT CASE WHEN SOURCE = 'PHYSICAL' THEN ID END) AS PHYSICAL_COUNT,
    COUNT(DISTINCT CASE WHEN SOURCE = 'HEDGE' THEN ID END) AS HEDGE_COUNT,
    CURRENT_TIMESTAMP() AS REFRESHED_AT
FROM (
    SELECT BOOK_ID, DELIVERY_MONTH, DEAL_ID AS ID, 'PHYSICAL' AS SOURCE, MTM_USD FROM physical_mtm
    UNION ALL
    SELECT BOOK_ID, DELIVERY_MONTH, TRADE_ID AS ID, 'HEDGE' AS SOURCE, MTM_USD FROM hedge_mtm
)
GROUP BY BOOK_ID, DELIVERY_MONTH;

-- ============================================================================
-- BOOK_EXPOSURE: Net crack exposure and limit utilization
-- This is the primary table for the dashboard
-- ============================================================================

CREATE OR REPLACE DYNAMIC TABLE BOOK_EXPOSURE
    TARGET_LAG = '1 minute'
    WAREHOUSE = COMPUTE_WH
AS
WITH physical_exp AS (
    SELECT
        BOOK_ID,
        SUM(GROSS_EXPOSURE_BBL) AS PHYSICAL_EXPOSURE_BBL,
        SUM(PHYSICAL_LONG_BBL) AS TOTAL_LONG_BBL,
        SUM(PHYSICAL_SHORT_BBL) AS TOTAL_SHORT_BBL
    FROM BOOK_POSITIONS
    GROUP BY BOOK_ID
),
hedge_exp AS (
    SELECT
        BOOK_ID,
        SUM(HEDGE_NET_EXPOSURE_BBL) AS HEDGE_EXPOSURE_BBL,
        SUM(HEDGE_LONG_BBL) AS HEDGE_LONG_BBL,
        SUM(HEDGE_SHORT_BBL) AS HEDGE_SHORT_BBL
    FROM HEDGE_POSITIONS
    GROUP BY BOOK_ID
),
mtm AS (
    SELECT
        BOOK_ID,
        SUM(TOTAL_MTM_USD) AS TOTAL_MTM_USD
    FROM BOOK_MTM
    GROUP BY BOOK_ID
),
limits AS (
    SELECT
        BOOK_ID,
        THRESHOLD_VALUE AS EXPOSURE_LIMIT_BBL,
        EARLY_WARNING_PCT
    FROM V_ACTIVE_LIMITS
    WHERE LIMIT_TYPE = 'EXPOSURE'
),
crack AS (
    -- Get the nearest available crack spread (use min available tenor if current date not in data)
    SELECT
        CRACK_SPREAD_321,
        AS_OF_TS,
        TENOR_MONTH
    FROM V_CRACK_SPREAD
    WHERE TENOR_MONTH = (
        SELECT MIN(TENOR_MONTH)
        FROM V_CRACK_SPREAD
        WHERE TENOR_MONTH >= DATE_TRUNC('MONTH', CURRENT_DATE())
    )
    OR (
        -- Fallback: if no future tenors, get the most recent one
        NOT EXISTS (
            SELECT 1 FROM V_CRACK_SPREAD
            WHERE TENOR_MONTH >= DATE_TRUNC('MONTH', CURRENT_DATE())
        )
        AND TENOR_MONTH = (SELECT MAX(TENOR_MONTH) FROM V_CRACK_SPREAD)
    )
    ORDER BY AS_OF_TS DESC
    LIMIT 1
)
SELECT
    COALESCE(p.BOOK_ID, h.BOOK_ID) AS BOOK_ID,

    -- Physical exposure
    COALESCE(p.PHYSICAL_EXPOSURE_BBL, 0) AS PHYSICAL_EXPOSURE_BBL,
    COALESCE(p.TOTAL_LONG_BBL, 0) AS PHYSICAL_LONG_BBL,
    COALESCE(p.TOTAL_SHORT_BBL, 0) AS PHYSICAL_SHORT_BBL,

    -- Hedge exposure
    COALESCE(h.HEDGE_EXPOSURE_BBL, 0) AS HEDGE_EXPOSURE_BBL,
    COALESCE(h.HEDGE_LONG_BBL, 0) AS HEDGE_LONG_BBL,
    COALESCE(h.HEDGE_SHORT_BBL, 0) AS HEDGE_SHORT_BBL,

    -- Net exposure (physical + hedge offset)
    COALESCE(p.PHYSICAL_EXPOSURE_BBL, 0) + COALESCE(h.HEDGE_EXPOSURE_BBL, 0) AS NET_EXPOSURE_BBL,

    -- Limit utilization
    COALESCE(l.EXPOSURE_LIMIT_BBL, 2000000) AS EXPOSURE_LIMIT_BBL,
    COALESCE(l.EARLY_WARNING_PCT, 85) AS EARLY_WARNING_PCT,
    ROUND(
        ABS(COALESCE(p.PHYSICAL_EXPOSURE_BBL, 0) + COALESCE(h.HEDGE_EXPOSURE_BBL, 0))
        / NULLIF(COALESCE(l.EXPOSURE_LIMIT_BBL, 2000000), 0) * 100,
        2
    ) AS LIMIT_UTILIZATION_PCT,

    -- Warning/breach status
    CASE
        WHEN ABS(COALESCE(p.PHYSICAL_EXPOSURE_BBL, 0) + COALESCE(h.HEDGE_EXPOSURE_BBL, 0))
            >= COALESCE(l.EXPOSURE_LIMIT_BBL, 2000000) THEN 'BREACH'
        WHEN ABS(COALESCE(p.PHYSICAL_EXPOSURE_BBL, 0) + COALESCE(h.HEDGE_EXPOSURE_BBL, 0))
            >= COALESCE(l.EXPOSURE_LIMIT_BBL, 2000000) * COALESCE(l.EARLY_WARNING_PCT, 85) / 100 THEN 'WARNING'
        ELSE 'OK'
    END AS STATUS,

    -- Hedge ratio
    CASE
        WHEN COALESCE(p.PHYSICAL_EXPOSURE_BBL, 0) = 0 THEN 100
        ELSE ROUND(
            ABS(COALESCE(h.HEDGE_EXPOSURE_BBL, 0)) /
            NULLIF(ABS(COALESCE(p.PHYSICAL_EXPOSURE_BBL, 0)), 0) * 100,
            2
        )
    END AS HEDGE_RATIO_PCT,

    -- MTM
    COALESCE(m.TOTAL_MTM_USD, 0) AS MTM_USD,

    -- Crack spread (with fallback to NULL if no data)
    COALESCE(c.CRACK_SPREAD_321, 0) AS CRACK_SPREAD_321,

    -- Timestamps
    CURRENT_TIMESTAMP() AS REFRESHED_AT

FROM physical_exp p
FULL OUTER JOIN hedge_exp h ON p.BOOK_ID = h.BOOK_ID
LEFT JOIN mtm m ON COALESCE(p.BOOK_ID, h.BOOK_ID) = m.BOOK_ID
LEFT JOIN limits l ON COALESCE(p.BOOK_ID, h.BOOK_ID) = l.BOOK_ID
LEFT JOIN crack c ON TRUE;  -- LEFT JOIN instead of CROSS JOIN for safety

-- ============================================================================
-- EXPOSURE_HISTORY: Historical snapshots for ML model training
-- Captures exposure at regular intervals for breach prediction
-- ============================================================================

CREATE OR REPLACE DYNAMIC TABLE EXPOSURE_HISTORY
    TARGET_LAG = '15 minutes'
    WAREHOUSE = COMPUTE_WH
AS
SELECT
    BOOK_ID,
    NET_EXPOSURE_BBL,
    LIMIT_UTILIZATION_PCT,
    HEDGE_RATIO_PCT,
    MTM_USD,
    CRACK_SPREAD_321,
    STATUS,
    REFRESHED_AT AS SNAPSHOT_TS,

    -- Lag features for ML (compare to previous values)
    LAG(NET_EXPOSURE_BBL, 1) OVER (PARTITION BY BOOK_ID ORDER BY REFRESHED_AT) AS PREV_EXPOSURE_BBL,
    LAG(LIMIT_UTILIZATION_PCT, 1) OVER (PARTITION BY BOOK_ID ORDER BY REFRESHED_AT) AS PREV_UTILIZATION_PCT,

    -- Change metrics
    NET_EXPOSURE_BBL - LAG(NET_EXPOSURE_BBL, 1) OVER (PARTITION BY BOOK_ID ORDER BY REFRESHED_AT) AS EXPOSURE_CHANGE_BBL,
    LIMIT_UTILIZATION_PCT - LAG(LIMIT_UTILIZATION_PCT, 1) OVER (PARTITION BY BOOK_ID ORDER BY REFRESHED_AT) AS UTILIZATION_CHANGE_PCT,

    -- Trend direction
    CASE
        WHEN NET_EXPOSURE_BBL > LAG(NET_EXPOSURE_BBL, 1) OVER (PARTITION BY BOOK_ID ORDER BY REFRESHED_AT) THEN 'UP'
        WHEN NET_EXPOSURE_BBL < LAG(NET_EXPOSURE_BBL, 1) OVER (PARTITION BY BOOK_ID ORDER BY REFRESHED_AT) THEN 'DOWN'
        ELSE 'FLAT'
    END AS EXPOSURE_TREND,

    -- Target variable for breach prediction (did breach occur within 3 days?)
    -- This will be populated by a separate process for training data
    NULL::BOOLEAN AS BREACHED_WITHIN_3_DAYS

FROM BOOK_EXPOSURE;

-- ============================================================================
-- VERIFICATION
-- ============================================================================

-- Check Dynamic Tables
SHOW DYNAMIC TABLES;

-- Check BOOK_EXPOSURE (main dashboard table)
SELECT
    BOOK_ID,
    ROUND(NET_EXPOSURE_BBL / 1000000, 2) AS NET_EXPOSURE_M_BBL,
    LIMIT_UTILIZATION_PCT,
    STATUS,
    HEDGE_RATIO_PCT,
    ROUND(MTM_USD / 1000000, 2) AS MTM_M_USD
FROM BOOK_EXPOSURE
ORDER BY BOOK_ID;

-- Verify March book is at ~87% (demo scenario)
SELECT
    BOOK_ID,
    ROUND(NET_EXPOSURE_BBL / 1000000, 2) AS NET_EXPOSURE_M_BBL,
    LIMIT_UTILIZATION_PCT,
    STATUS
FROM BOOK_EXPOSURE
WHERE BOOK_ID = 'Mar';

SELECT 'Dynamic Tables created successfully!' AS STATUS;
