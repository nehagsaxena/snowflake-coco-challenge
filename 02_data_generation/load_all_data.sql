/*
================================================================================
CRACK MARGIN SENTINEL - DATA LOADING SCRIPT
================================================================================
This script loads all generated CSV files into Snowflake tables.

Prerequisites:
1. Run 01_setup/01_database_setup.sql to create the database and tables
2. Run all Python scripts in 02_data_generation/ to generate CSV files
3. Upload CSV files to the DATA_STAGE or use PUT command

Usage options:
1. Upload via Snowsight: Upload CSVs to @RAW.DATA_STAGE
2. Use PUT command from SnowSQL
3. Load from local file (if running from Snowsight with file browser)

================================================================================
*/

-- Set context
USE DATABASE CRACK_MARGIN_SENTINEL;
USE SCHEMA RAW;
USE WAREHOUSE COMPUTE_WH;  -- Adjust to your warehouse name

-- ============================================================================
-- OPTION 1: Load from staged files (recommended for production)
-- ============================================================================

-- First, upload files to stage using SnowSQL or Snowsight:
-- PUT file://D:/Arsalan/Coco Challenge/crack_margin_sentinel/data/output/*.csv @RAW.DATA_STAGE;

-- Or upload manually via Snowsight UI

-- Load COMMODITY_MASTER
COPY INTO RAW.COMMODITY_MASTER (
    GRADE, COMMODITY_TYPE, BENCHMARK, DENSITY_API, SULFUR_PCT,
    YIELD_GASOLINE, YIELD_DISTILLATE, REGION, ACTIVE
)
FROM @RAW.DATA_STAGE/commodity_master.csv
FILE_FORMAT = RAW.CSV_FORMAT
ON_ERROR = 'CONTINUE';

-- Load LIMITS
COPY INTO RAW.LIMITS (
    LIMIT_ID, BOOK_ID, LIMIT_TYPE, THRESHOLD_VALUE, THRESHOLD_UNIT,
    EARLY_WARNING_PCT, OWNER, EFFECTIVE_DATE, EXPIRY_DATE, ACTIVE
)
FROM @RAW.DATA_STAGE/limits.csv
FILE_FORMAT = RAW.CSV_FORMAT
ON_ERROR = 'CONTINUE';

-- Load PRICE_CURVES
COPY INTO RAW.PRICE_CURVES (
    CURVE_ID, BENCHMARK, TENOR_MONTH, PRICE, PRICE_CHANGE, CURVE_TS, SOURCE
)
FROM @RAW.DATA_STAGE/price_curves.csv
FILE_FORMAT = RAW.CSV_FORMAT
ON_ERROR = 'CONTINUE';

-- Load PHYSICAL_DEALS
COPY INTO RAW.PHYSICAL_DEALS (
    DEAL_ID, BOOK_ID, COMMODITY_TYPE, GRADE, BUY_SELL, VOLUME_BBL,
    DELIVERY_MONTH, INCOTERM, LOAD_PORT, DISCHARGE_PORT,
    LAYCAN_START, LAYCAN_END, PRICE_BASIS, PREMIUM, PRICING_PERIOD,
    TOLERANCE_PCT, COUNTERPARTY, TRADE_TS, SOURCE
)
FROM @RAW.DATA_STAGE/physical_deals.csv
FILE_FORMAT = RAW.CSV_FORMAT
ON_ERROR = 'CONTINUE';

-- Load HEDGE_TRADES
COPY INTO RAW.HEDGE_TRADES (
    TRADE_ID, BOOK_ID, INSTRUMENT_TYPE, BENCHMARK, TENOR_MONTH,
    BUY_SELL, VOLUME_BBL, TRADE_PRICE, TRADE_TS, BROKER, EXCHANGE,
    CLEARING_STATUS, SOURCE
)
FROM @RAW.DATA_STAGE/hedge_trades.csv
FILE_FORMAT = RAW.CSV_FORMAT
ON_ERROR = 'CONTINUE';

-- Load TRADE_RECAPS
COPY INTO RAW.TRADE_RECAPS (
    RECAP_ID, RAW_TEXT, RECEIVED_TS, SENDER, STATUS,
    LABELLED_JSON, EXTRACTED_JSON, DEAL_ID, PROCESSED_TS
)
FROM (
    SELECT
        $1,  -- RECAP_ID
        $2,  -- RAW_TEXT
        $3,  -- RECEIVED_TS
        $4,  -- SENDER
        $5,  -- STATUS
        TRY_PARSE_JSON($6),  -- LABELLED_JSON
        TRY_PARSE_JSON($7),  -- EXTRACTED_JSON
        $8,  -- DEAL_ID
        $9   -- PROCESSED_TS
    FROM @RAW.DATA_STAGE/trade_recaps.csv
)
FILE_FORMAT = RAW.CSV_FORMAT
ON_ERROR = 'CONTINUE';

-- ============================================================================
-- OPTION 2: Direct INSERT statements (for smaller datasets)
-- ============================================================================

-- This section can be used if you want to insert data directly without staging
-- Uncomment and modify as needed

/*
-- Example: Insert commodity master directly
INSERT INTO RAW.COMMODITY_MASTER (GRADE, COMMODITY_TYPE, BENCHMARK, DENSITY_API, SULFUR_PCT, YIELD_GASOLINE, YIELD_DISTILLATE, REGION, ACTIVE)
VALUES
    ('Arab Light', 'CRUDE', 'DUBAI', 33.4, 1.77, 0.46, 0.28, 'Middle East', TRUE),
    ('Arab Medium', 'CRUDE', 'DUBAI', 30.0, 2.45, 0.42, 0.30, 'Middle East', TRUE),
    -- Add more rows...
;
*/

-- ============================================================================
-- VERIFICATION QUERIES
-- ============================================================================

-- Check record counts
SELECT 'COMMODITY_MASTER' AS TABLE_NAME, COUNT(*) AS RECORD_COUNT FROM RAW.COMMODITY_MASTER
UNION ALL
SELECT 'LIMITS', COUNT(*) FROM RAW.LIMITS
UNION ALL
SELECT 'PRICE_CURVES', COUNT(*) FROM RAW.PRICE_CURVES
UNION ALL
SELECT 'PHYSICAL_DEALS', COUNT(*) FROM RAW.PHYSICAL_DEALS
UNION ALL
SELECT 'HEDGE_TRADES', COUNT(*) FROM RAW.HEDGE_TRADES
UNION ALL
SELECT 'TRADE_RECAPS', COUNT(*) FROM RAW.TRADE_RECAPS
ORDER BY TABLE_NAME;

-- Check demo scenario deals
SELECT DEAL_ID, BOOK_ID, GRADE, BUY_SELL, VOLUME_BBL, TRADE_TS
FROM RAW.PHYSICAL_DEALS
WHERE DEAL_ID IN ('PH-2291', 'PH-2288', 'PH-2280')
ORDER BY TRADE_TS;

-- Check March book exposure (should be ~1.74M bbl for demo)
SELECT
    'March Physical Exposure' AS METRIC,
    SUM(CASE
        WHEN COMMODITY_TYPE = 'CRUDE' AND BUY_SELL = 'BUY' THEN VOLUME_BBL
        WHEN COMMODITY_TYPE = 'CRUDE' AND BUY_SELL = 'SELL' THEN -VOLUME_BBL
        WHEN COMMODITY_TYPE = 'PRODUCT' AND BUY_SELL = 'SELL' THEN VOLUME_BBL * 0.5
        WHEN COMMODITY_TYPE = 'PRODUCT' AND BUY_SELL = 'BUY' THEN -VOLUME_BBL * 0.5
        ELSE 0
    END) / 1000000 AS VALUE_M_BBL
FROM RAW.PHYSICAL_DEALS
WHERE BOOK_ID = 'Mar';

-- Check latest prices
SELECT BENCHMARK, PRICE, PRICE_CHANGE, CURVE_TS
FROM RAW.PRICE_CURVES
WHERE CURVE_TS = (SELECT MAX(CURVE_TS) FROM RAW.PRICE_CURVES)
  AND TENOR_MONTH = '2027-03-01'
ORDER BY BENCHMARK;

-- Check trade recap labels (sample)
SELECT RECAP_ID, LEFT(RAW_TEXT, 80) AS RAW_TEXT_PREVIEW,
       LABELLED_JSON:grade::STRING AS GRADE,
       LABELLED_JSON:volume_bbl::NUMBER AS VOLUME_BBL
FROM RAW.TRADE_RECAPS
LIMIT 10;

-- ============================================================================
-- DATA QUALITY CHECKS
-- ============================================================================

-- Check for missing required fields
SELECT 'PHYSICAL_DEALS missing BOOK_ID' AS CHECK_NAME, COUNT(*) AS COUNT
FROM RAW.PHYSICAL_DEALS WHERE BOOK_ID IS NULL
UNION ALL
SELECT 'PHYSICAL_DEALS missing GRADE', COUNT(*)
FROM RAW.PHYSICAL_DEALS WHERE GRADE IS NULL
UNION ALL
SELECT 'HEDGE_TRADES missing BENCHMARK', COUNT(*)
FROM RAW.HEDGE_TRADES WHERE BENCHMARK IS NULL
UNION ALL
SELECT 'PRICE_CURVES missing PRICE', COUNT(*)
FROM RAW.PRICE_CURVES WHERE PRICE IS NULL;

-- Check referential integrity
SELECT 'Unknown grades in PHYSICAL_DEALS' AS CHECK_NAME, COUNT(*) AS COUNT
FROM RAW.PHYSICAL_DEALS p
LEFT JOIN RAW.COMMODITY_MASTER c ON p.GRADE = c.GRADE
WHERE c.GRADE IS NULL;

SELECT 'Unknown books in LIMITS' AS CHECK_NAME, COUNT(*) AS COUNT
FROM RAW.LIMITS
WHERE BOOK_ID NOT IN ('Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'ALL')
  AND LIMIT_TYPE = 'EXPOSURE';

SELECT 'Data loading complete!' AS STATUS;
