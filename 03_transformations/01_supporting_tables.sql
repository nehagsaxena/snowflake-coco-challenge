/*
================================================================================
CRACK MARGIN SENTINEL - SUPPORTING TABLES
================================================================================
Creates supporting tables and views that are used by Dynamic Tables.
These need to be created before the Dynamic Tables.

================================================================================
*/

USE DATABASE CRACK_MARGIN_SENTINEL;
USE SCHEMA ANALYTICS;

-- ============================================================================
-- LATEST PRICE CURVE VIEW
-- Get the most recent price for each benchmark and tenor
-- ============================================================================

CREATE OR REPLACE VIEW V_LATEST_PRICES AS
SELECT
    BENCHMARK,
    TENOR_MONTH,
    PRICE,
    PRICE_CHANGE,
    CURVE_TS,
    SOURCE
FROM (
    SELECT
        *,
        ROW_NUMBER() OVER (PARTITION BY BENCHMARK, TENOR_MONTH ORDER BY CURVE_TS DESC) AS RN
    FROM RAW.PRICE_CURVES
)
WHERE RN = 1;

-- ============================================================================
-- COMMODITY ENRICHMENT VIEW
-- Enrich deals with commodity characteristics
-- ============================================================================

CREATE OR REPLACE VIEW V_COMMODITY_INFO AS
SELECT
    GRADE,
    COMMODITY_TYPE,
    BENCHMARK,
    COALESCE(YIELD_GASOLINE, 0.45) AS YIELD_GASOLINE,
    COALESCE(YIELD_DISTILLATE, 0.28) AS YIELD_DISTILLATE,
    -- For crack spread: 2 parts gasoline + 1 part distillate from 3 parts crude
    -- Yield factor converts crude volume to equivalent crack exposure
    CASE
        WHEN COMMODITY_TYPE = 'CRUDE' THEN 1.0
        WHEN COMMODITY_TYPE = 'PRODUCT' AND BENCHMARK = 'GASOLINE' THEN 0.667  -- 2/3 of crack
        WHEN COMMODITY_TYPE = 'PRODUCT' AND BENCHMARK = 'GASOIL' THEN 0.333    -- 1/3 of crack
        ELSE 0.5
    END AS CRACK_FACTOR
FROM RAW.COMMODITY_MASTER
WHERE ACTIVE = TRUE;

-- ============================================================================
-- ACTIVE LIMITS VIEW
-- Current active limits by book
-- ============================================================================

CREATE OR REPLACE VIEW V_ACTIVE_LIMITS AS
SELECT
    LIMIT_ID,
    BOOK_ID,
    LIMIT_TYPE,
    THRESHOLD_VALUE,
    THRESHOLD_UNIT,
    EARLY_WARNING_PCT,
    OWNER
FROM RAW.LIMITS
WHERE ACTIVE = TRUE
  AND (EXPIRY_DATE IS NULL OR EXPIRY_DATE >= CURRENT_DATE())
  AND EFFECTIVE_DATE <= CURRENT_DATE();

-- ============================================================================
-- 3-2-1 CRACK SPREAD CALCULATION
-- Current crack spread based on latest prices
-- ============================================================================

CREATE OR REPLACE VIEW V_CRACK_SPREAD AS
WITH latest AS (
    SELECT
        TENOR_MONTH,
        MAX(CASE WHEN BENCHMARK = 'DUBAI' THEN PRICE END) AS DUBAI_PRICE,
        MAX(CASE WHEN BENCHMARK = 'BRENT' THEN PRICE END) AS BRENT_PRICE,
        MAX(CASE WHEN BENCHMARK = 'GASOLINE' THEN PRICE END) AS GASOLINE_PRICE,
        MAX(CASE WHEN BENCHMARK = 'GASOIL' THEN PRICE END) AS GASOIL_PRICE,
        MAX(CURVE_TS) AS AS_OF_TS
    FROM V_LATEST_PRICES
    GROUP BY TENOR_MONTH
)
SELECT
    TENOR_MONTH,
    DUBAI_PRICE,
    BRENT_PRICE,
    GASOLINE_PRICE,
    GASOIL_PRICE,
    -- 3-2-1 crack spread formula:
    -- (2 * Gasoline + 1 * Gasoil) / 3 - Crude price
    -- Using Dubai as the crude benchmark
    ROUND(
        (2 * GASOLINE_PRICE + 1 * GASOIL_PRICE) / 3 - DUBAI_PRICE,
        2
    ) AS CRACK_SPREAD_321,
    AS_OF_TS
FROM latest
WHERE DUBAI_PRICE IS NOT NULL
  AND GASOLINE_PRICE IS NOT NULL
  AND GASOIL_PRICE IS NOT NULL;

-- ============================================================================
-- DEAL EXPOSURE VIEW
-- Calculate exposure contribution from each physical deal
-- ============================================================================

CREATE OR REPLACE VIEW V_DEAL_EXPOSURE AS
SELECT
    d.DEAL_ID,
    d.BOOK_ID,
    d.COMMODITY_TYPE,
    d.GRADE,
    d.BUY_SELL,
    d.VOLUME_BBL,
    d.DELIVERY_MONTH,
    d.COUNTERPARTY,
    d.TRADE_TS,
    c.BENCHMARK,
    c.CRACK_FACTOR,
    -- Exposure calculation:
    -- Crude BUY = long crude = short crack = positive exposure
    -- Crude SELL = short crude = long crack = negative exposure
    -- Product SELL = long product side of crack = negative exposure (reduces crack risk)
    -- Product BUY = short product = positive exposure
    CASE
        WHEN d.COMMODITY_TYPE = 'CRUDE' AND d.BUY_SELL = 'BUY' THEN d.VOLUME_BBL
        WHEN d.COMMODITY_TYPE = 'CRUDE' AND d.BUY_SELL = 'SELL' THEN -d.VOLUME_BBL
        WHEN d.COMMODITY_TYPE = 'PRODUCT' AND d.BUY_SELL = 'SELL' THEN -d.VOLUME_BBL * c.CRACK_FACTOR
        WHEN d.COMMODITY_TYPE = 'PRODUCT' AND d.BUY_SELL = 'BUY' THEN d.VOLUME_BBL * c.CRACK_FACTOR
        ELSE 0
    END AS EXPOSURE_BBL
FROM RAW.PHYSICAL_DEALS d
LEFT JOIN V_COMMODITY_INFO c ON d.GRADE = c.GRADE;

-- ============================================================================
-- HEDGE EXPOSURE VIEW
-- Calculate exposure offset from hedge trades
-- ============================================================================

CREATE OR REPLACE VIEW V_HEDGE_EXPOSURE AS
SELECT
    h.TRADE_ID,
    h.BOOK_ID,
    h.INSTRUMENT_TYPE,
    h.BENCHMARK,
    h.TENOR_MONTH AS DELIVERY_MONTH,
    h.BUY_SELL,
    h.VOLUME_BBL,
    h.TRADE_TS,
    -- Hedge exposure (opposite of physical):
    -- Crude hedge SELL (selling futures) = offsets crude long = negative exposure
    -- Crude hedge BUY = offsets crude short = positive exposure
    -- Product hedge BUY (buying product futures) = offsets product short = positive exposure
    -- Product hedge SELL = offsets product long = negative exposure
    CASE
        WHEN h.BENCHMARK IN ('DUBAI', 'BRENT', 'MURBAN', 'WTI') THEN
            CASE
                WHEN h.BUY_SELL = 'SELL' THEN -h.VOLUME_BBL
                ELSE h.VOLUME_BBL
            END
        ELSE  -- Products
            CASE
                WHEN h.BUY_SELL = 'BUY' THEN h.VOLUME_BBL * 0.5  -- Approximate crack factor
                ELSE -h.VOLUME_BBL * 0.5
            END
    END AS HEDGE_EXPOSURE_BBL
FROM RAW.HEDGE_TRADES h;

-- ============================================================================
-- VERIFICATION
-- ============================================================================

-- Check views
SELECT 'V_LATEST_PRICES' AS VIEW_NAME, COUNT(*) AS ROWS FROM V_LATEST_PRICES
UNION ALL
SELECT 'V_COMMODITY_INFO', COUNT(*) FROM V_COMMODITY_INFO
UNION ALL
SELECT 'V_ACTIVE_LIMITS', COUNT(*) FROM V_ACTIVE_LIMITS
UNION ALL
SELECT 'V_CRACK_SPREAD', COUNT(*) FROM V_CRACK_SPREAD
UNION ALL
SELECT 'V_DEAL_EXPOSURE', COUNT(*) FROM V_DEAL_EXPOSURE
UNION ALL
SELECT 'V_HEDGE_EXPOSURE', COUNT(*) FROM V_HEDGE_EXPOSURE;

-- Check crack spread
SELECT * FROM V_CRACK_SPREAD ORDER BY TENOR_MONTH;

-- Check March book exposure
SELECT
    'March Net Physical Exposure' AS METRIC,
    SUM(EXPOSURE_BBL) AS VALUE
FROM V_DEAL_EXPOSURE
WHERE BOOK_ID = 'Mar';

SELECT 'Supporting tables created successfully!' AS STATUS;
