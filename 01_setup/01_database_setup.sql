/*
================================================================================
CRACK MARGIN SENTINEL - DATABASE SETUP
================================================================================
This script creates the database, schemas, and base table structures for the
Crack Margin Sentinel application.

Run this script first before loading any data.
================================================================================
*/

-- ============================================================================
-- DATABASE AND SCHEMAS
-- ============================================================================

CREATE DATABASE IF NOT EXISTS CRACK_MARGIN_SENTINEL;

USE DATABASE CRACK_MARGIN_SENTINEL;

-- RAW: Landing zone for source data (ETRM, brokers, price feeds)
CREATE SCHEMA IF NOT EXISTS RAW;

-- CURATED: Cleaned and validated data
CREATE SCHEMA IF NOT EXISTS CURATED;

-- ANALYTICS: Derived tables, Dynamic Tables, and aggregations
CREATE SCHEMA IF NOT EXISTS ANALYTICS;

-- ML: Model artifacts, training data, and predictions
CREATE SCHEMA IF NOT EXISTS ML;

-- AGENT: Cortex Agent configuration, audit logs, and agent outputs
CREATE SCHEMA IF NOT EXISTS AGENT;

-- STREAMLIT: Objects for the Streamlit application
CREATE SCHEMA IF NOT EXISTS STREAMLIT;

-- ============================================================================
-- RAW TABLES - Base datasets
-- ============================================================================

USE SCHEMA RAW;

-- Physical deals from ETRM system (Endur, Allegro, RightAngle)
CREATE OR REPLACE TABLE PHYSICAL_DEALS (
    DEAL_ID VARCHAR(20) PRIMARY KEY,
    BOOK_ID VARCHAR(10) NOT NULL,
    COMMODITY_TYPE VARCHAR(20) NOT NULL,  -- 'CRUDE' or 'PRODUCT'
    GRADE VARCHAR(50) NOT NULL,
    BUY_SELL VARCHAR(4) NOT NULL,  -- 'BUY' or 'SELL'
    VOLUME_BBL NUMBER(15,2) NOT NULL,
    DELIVERY_MONTH DATE NOT NULL,  -- First day of delivery month
    INCOTERM VARCHAR(10),
    LOAD_PORT VARCHAR(50),
    DISCHARGE_PORT VARCHAR(50),
    LAYCAN_START DATE,
    LAYCAN_END DATE,
    PRICE_BASIS VARCHAR(50),
    PREMIUM NUMBER(10,4),
    PRICING_PERIOD VARCHAR(50),
    TOLERANCE_PCT NUMBER(5,2),
    COUNTERPARTY VARCHAR(100),
    TRADE_TS TIMESTAMP_NTZ NOT NULL,
    SOURCE VARCHAR(20) DEFAULT 'ETRM',
    CREATED_AT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Hedge trades from brokers and clearing houses (ICE, CME)
CREATE OR REPLACE TABLE HEDGE_TRADES (
    TRADE_ID VARCHAR(20) PRIMARY KEY,
    BOOK_ID VARCHAR(10) NOT NULL,
    INSTRUMENT_TYPE VARCHAR(20) NOT NULL,  -- 'FUTURE', 'SWAP', 'OPTION'
    BENCHMARK VARCHAR(30) NOT NULL,  -- 'BRENT', 'DUBAI', 'GASOIL', 'GASOLINE'
    TENOR_MONTH DATE NOT NULL,  -- Contract month
    BUY_SELL VARCHAR(4) NOT NULL,
    VOLUME_BBL NUMBER(15,2) NOT NULL,
    TRADE_PRICE NUMBER(10,4) NOT NULL,
    TRADE_TS TIMESTAMP_NTZ NOT NULL,
    BROKER VARCHAR(50),
    EXCHANGE VARCHAR(20),
    CLEARING_STATUS VARCHAR(20) DEFAULT 'CLEARED',
    SOURCE VARCHAR(20) DEFAULT 'BROKER',
    CREATED_AT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Price curves from market data vendors (Platts, Argus, ICE, CME)
CREATE OR REPLACE TABLE PRICE_CURVES (
    CURVE_ID VARCHAR(50) PRIMARY KEY,
    BENCHMARK VARCHAR(30) NOT NULL,
    TENOR_MONTH DATE NOT NULL,
    PRICE NUMBER(10,4) NOT NULL,
    PRICE_CHANGE NUMBER(10,4),  -- Change from previous close
    CURVE_TS TIMESTAMP_NTZ NOT NULL,
    SOURCE VARCHAR(20) NOT NULL,  -- 'PLATTS', 'ARGUS', 'ICE', 'CME'
    CREATED_AT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Commodity master data (reference data for grades and benchmarks)
CREATE OR REPLACE TABLE COMMODITY_MASTER (
    GRADE VARCHAR(50) PRIMARY KEY,
    COMMODITY_TYPE VARCHAR(20) NOT NULL,  -- 'CRUDE' or 'PRODUCT'
    BENCHMARK VARCHAR(30) NOT NULL,  -- Linked pricing benchmark
    DENSITY_API NUMBER(5,2),  -- API gravity for crude
    SULFUR_PCT NUMBER(5,3),  -- Sulfur content %
    YIELD_GASOLINE NUMBER(5,4),  -- Yield factor for 3-2-1 crack (gasoline portion)
    YIELD_DISTILLATE NUMBER(5,4),  -- Yield factor for 3-2-1 crack (distillate portion)
    REGION VARCHAR(30),
    ACTIVE BOOLEAN DEFAULT TRUE,
    CREATED_AT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Risk limits by book
CREATE OR REPLACE TABLE LIMITS (
    LIMIT_ID VARCHAR(20) PRIMARY KEY,
    BOOK_ID VARCHAR(10) NOT NULL,
    LIMIT_TYPE VARCHAR(30) NOT NULL,  -- 'EXPOSURE', 'MTM_LOSS', 'VAR'
    THRESHOLD_VALUE NUMBER(15,2) NOT NULL,
    THRESHOLD_UNIT VARCHAR(20) NOT NULL,  -- 'BBL', 'USD', 'PCT'
    EARLY_WARNING_PCT NUMBER(5,2) DEFAULT 85,  -- Early warning at this % of limit
    OWNER VARCHAR(100),  -- Responsible person
    EFFECTIVE_DATE DATE NOT NULL,
    EXPIRY_DATE DATE,
    ACTIVE BOOLEAN DEFAULT TRUE,
    CREATED_AT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Trade recaps (raw text from traders for LLM extraction)
CREATE OR REPLACE TABLE TRADE_RECAPS (
    RECAP_ID VARCHAR(20) PRIMARY KEY,
    RAW_TEXT VARCHAR(2000) NOT NULL,
    RECEIVED_TS TIMESTAMP_NTZ NOT NULL,
    SENDER VARCHAR(100),
    STATUS VARCHAR(20) DEFAULT 'PENDING',  -- 'PENDING', 'EXTRACTED', 'CONFIRMED', 'REJECTED'
    LABELLED_JSON VARIANT,  -- Ground truth for training
    EXTRACTED_JSON VARIANT,  -- LLM output
    DEAL_ID VARCHAR(20),  -- Link to confirmed deal
    PROCESSED_TS TIMESTAMP_NTZ,
    CREATED_AT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ============================================================================
-- CURATED TABLES - Cleaned and validated data
-- ============================================================================

USE SCHEMA CURATED;

-- Extracted deals pending confirmation (output from LLM extraction)
CREATE OR REPLACE TABLE EXTRACTED_DEALS (
    EXTRACTED_ID VARCHAR(20) PRIMARY KEY,
    RECAP_ID VARCHAR(20) NOT NULL,
    GRADE VARCHAR(50),
    COMMODITY_TYPE VARCHAR(20),
    BUY_SELL VARCHAR(4),
    VOLUME_BBL NUMBER(15,2),
    DELIVERY_MONTH DATE,
    BOOK_ID VARCHAR(10),
    INCOTERM VARCHAR(10),
    LOAD_PORT VARCHAR(50),
    LAYCAN VARCHAR(50),
    PRICE_BASIS VARCHAR(50),
    PREMIUM NUMBER(10,4),
    PRICING_PERIOD VARCHAR(50),
    TOLERANCE_PCT NUMBER(5,2),
    COUNTERPARTY VARCHAR(100),
    CONFIDENCE_SCORE NUMBER(5,4),
    MISSING_FIELDS VARIANT,  -- Array of field names that couldn't be extracted
    STATUS VARCHAR(20) DEFAULT 'PENDING',  -- 'PENDING', 'CONFIRMED', 'REJECTED'
    EXTRACTED_TS TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    CONFIRMED_TS TIMESTAMP_NTZ,
    CONFIRMED_BY VARCHAR(100)
);

-- Proposed hedges from the agent awaiting approval
CREATE OR REPLACE TABLE PROPOSED_HEDGES (
    HEDGE_ID VARCHAR(20) PRIMARY KEY,
    BOOK_ID VARCHAR(10) NOT NULL,
    PROPOSAL_TYPE VARCHAR(30) NOT NULL,  -- 'LIMIT_BREACH', 'OPTIMIZATION', 'MANUAL'
    INSTRUMENTS VARIANT NOT NULL,  -- Array of {benchmark, buy_sell, volume_bbl, tenor_month}
    TOTAL_VOLUME_BBL NUMBER(15,2) NOT NULL,
    TARGET_UTILIZATION_PCT NUMBER(5,2),
    ESTIMATED_COST_USD NUMBER(15,2),
    RATIONALE VARCHAR(2000),
    POLICY_REFERENCE VARCHAR(200),
    STATUS VARCHAR(20) DEFAULT 'PROPOSED',  -- 'PROPOSED', 'APPROVED', 'REJECTED', 'EXECUTED'
    PROPOSED_TS TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
    DECIDED_TS TIMESTAMP_NTZ,
    DECIDED_BY VARCHAR(100),
    EXECUTION_NOTES VARCHAR(500)
);

-- ============================================================================
-- ANALYTICS TABLES - Aggregations and derived data (some will be Dynamic Tables)
-- ============================================================================

USE SCHEMA ANALYTICS;

-- Placeholder for Dynamic Tables (created separately)
-- BOOK_POSITIONS: Net volume by book, commodity, and month
-- BOOK_MTM: Mark-to-market per position
-- BOOK_EXPOSURE: Net crack exposure and limit utilization
-- EXPOSURE_HISTORY: Historical snapshots for ML training

-- ============================================================================
-- AGENT TABLES - Audit logs and agent configuration
-- ============================================================================

USE SCHEMA AGENT;

-- Audit log for all agent actions
CREATE OR REPLACE TABLE AGENT_AUDIT_LOG (
    LOG_ID VARCHAR(36) PRIMARY KEY,
    SESSION_ID VARCHAR(36),
    ACTION_TYPE VARCHAR(50) NOT NULL,  -- 'QUERY', 'STRESS_TEST', 'HEDGE_PROPOSAL', 'POLICY_SEARCH', 'ALERT'
    USER_QUERY VARCHAR(2000),
    TOOLS_CALLED VARIANT,  -- Array of tool names and parameters
    RESPONSE_SUMMARY VARCHAR(2000),
    DATA_SOURCES VARIANT,  -- Tables/views accessed
    EXECUTION_TIME_MS NUMBER(10),
    TOKEN_COUNT NUMBER(10),
    STATUS VARCHAR(20) DEFAULT 'SUCCESS',  -- 'SUCCESS', 'ERROR', 'PARTIAL'
    ERROR_MESSAGE VARCHAR(1000),
    ACTION_TS TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Live alerts generated by the system
CREATE OR REPLACE TABLE ALERTS (
    ALERT_ID VARCHAR(20) PRIMARY KEY,
    ALERT_TYPE VARCHAR(30) NOT NULL,  -- 'EARLY_WARNING', 'BREACH', 'HIGH_RISK', 'PRICE_MOVE'
    SEVERITY VARCHAR(10) NOT NULL,  -- 'INFO', 'WARNING', 'CRITICAL'
    BOOK_ID VARCHAR(10),
    MESSAGE VARCHAR(1000) NOT NULL,
    METRIC_NAME VARCHAR(50),
    METRIC_VALUE NUMBER(15,4),
    THRESHOLD_VALUE NUMBER(15,4),
    ACKNOWLEDGED BOOLEAN DEFAULT FALSE,
    ACKNOWLEDGED_BY VARCHAR(100),
    ACKNOWLEDGED_TS TIMESTAMP_NTZ,
    CREATED_AT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ============================================================================
-- STAGES FOR FILE UPLOADS
-- ============================================================================

-- Stage for policy documents (PDFs for Cortex Search)
CREATE STAGE IF NOT EXISTS AGENT.POLICY_DOCS
    DIRECTORY = (ENABLE = TRUE)
    COMMENT = 'Risk policy documents for Cortex Search';

-- Stage for data loading
CREATE STAGE IF NOT EXISTS RAW.DATA_STAGE
    DIRECTORY = (ENABLE = TRUE)
    COMMENT = 'Stage for loading CSV data files';

-- ============================================================================
-- FILE FORMATS
-- ============================================================================

CREATE OR REPLACE FILE FORMAT RAW.CSV_FORMAT
    TYPE = 'CSV'
    FIELD_DELIMITER = ','
    SKIP_HEADER = 1
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    NULL_IF = ('NULL', 'null', '')
    EMPTY_FIELD_AS_NULL = TRUE;

-- ============================================================================
-- GRANTS (adjust roles as needed)
-- ============================================================================

-- Example grants - uncomment and modify based on your roles
-- GRANT USAGE ON DATABASE CRACK_MARGIN_SENTINEL TO ROLE <your_role>;
-- GRANT USAGE ON ALL SCHEMAS IN DATABASE CRACK_MARGIN_SENTINEL TO ROLE <your_role>;
-- GRANT SELECT ON ALL TABLES IN SCHEMA RAW TO ROLE <your_role>;
-- GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA CURATED TO ROLE <your_role>;

-- ============================================================================
-- VERIFICATION
-- ============================================================================

-- Show created objects
SHOW SCHEMAS IN DATABASE CRACK_MARGIN_SENTINEL;
SHOW TABLES IN SCHEMA RAW;
SHOW TABLES IN SCHEMA CURATED;
SHOW TABLES IN SCHEMA AGENT;
SHOW STAGES;

SELECT 'Database setup complete!' AS STATUS;
