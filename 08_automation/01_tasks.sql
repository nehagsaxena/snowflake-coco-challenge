/*
================================================================================
CRACK MARGIN SENTINEL - TASKS
================================================================================
Creates scheduled tasks for:
1. Periodic exposure refresh monitoring
2. ML model scoring
3. Alert generation

================================================================================
*/

USE DATABASE CRACK_MARGIN_SENTINEL;
USE SCHEMA AGENT;

-- ============================================================================
-- TASK 1: MONITOR EXPOSURE
-- Runs every minute to check for threshold breaches
-- ============================================================================

CREATE OR REPLACE TASK MONITOR_EXPOSURE_TASK
    WAREHOUSE = COMPUTE_WH
    SCHEDULE = '1 MINUTE'
    ALLOW_OVERLAPPING_EXECUTION = FALSE
AS
BEGIN
    -- Check for books exceeding warning threshold
    INSERT INTO AGENT.ALERTS (
        ALERT_ID,
        ALERT_TYPE,
        SEVERITY,
        BOOK_ID,
        MESSAGE,
        METRIC_NAME,
        METRIC_VALUE,
        THRESHOLD_VALUE
    )
    SELECT
        'ALT-' || TO_VARCHAR(SEQ_ALERT_ID.NEXTVAL),
        CASE
            WHEN LIMIT_UTILIZATION_PCT >= 100 THEN 'BREACH'
            WHEN LIMIT_UTILIZATION_PCT >= 85 THEN 'EARLY_WARNING'
        END,
        CASE
            WHEN LIMIT_UTILIZATION_PCT >= 100 THEN 'CRITICAL'
            WHEN LIMIT_UTILIZATION_PCT >= 90 THEN 'WARNING'
            ELSE 'INFO'
        END,
        BOOK_ID,
        CASE
            WHEN LIMIT_UTILIZATION_PCT >= 100 THEN
                'LIMIT BREACHED: ' || BOOK_ID || ' book at ' ||
                ROUND(LIMIT_UTILIZATION_PCT, 1) || '% of limit. Immediate action required.'
            ELSE
                'Early warning: ' || BOOK_ID || ' book at ' ||
                ROUND(LIMIT_UTILIZATION_PCT, 1) || '% of limit.'
        END,
        'LIMIT_UTILIZATION_PCT',
        LIMIT_UTILIZATION_PCT,
        CASE WHEN LIMIT_UTILIZATION_PCT >= 100 THEN 100 ELSE 85 END
    FROM ANALYTICS.BOOK_EXPOSURE
    WHERE LIMIT_UTILIZATION_PCT >= 85
      AND NOT EXISTS (
          -- Don't create duplicate alerts within last 15 minutes
          SELECT 1 FROM AGENT.ALERTS a
          WHERE a.BOOK_ID = BOOK_EXPOSURE.BOOK_ID
            AND a.ALERT_TYPE IN ('BREACH', 'EARLY_WARNING')
            AND a.CREATED_AT > DATEADD('MINUTE', -15, CURRENT_TIMESTAMP())
      );
END;

-- Create sequence for alert IDs
CREATE SEQUENCE IF NOT EXISTS SEQ_ALERT_ID START = 1000;

-- ============================================================================
-- TASK 2: SCORE BREACH RISK MODEL
-- Runs every 15 minutes to update breach probability
-- ============================================================================

CREATE OR REPLACE TASK SCORE_BREACH_RISK_TASK
    WAREHOUSE = COMPUTE_WH
    SCHEDULE = '15 MINUTE'
    ALLOW_OVERLAPPING_EXECUTION = FALSE
AS
BEGIN
    -- This would call the ML model in production
    -- For now, we calculate a simple heuristic

    -- Create or update breach risk scores
    MERGE INTO ANALYTICS.BREACH_RISK_SCORES t
    USING (
        SELECT
            BOOK_ID,
            -- Simple logistic function based on utilization
            ROUND(1 / (1 + EXP(-(LIMIT_UTILIZATION_PCT - 83.5) * 0.14)) * 100, 1) AS BREACH_RISK_PCT,
            CURRENT_TIMESTAMP() AS SCORED_AT
        FROM ANALYTICS.BOOK_EXPOSURE
    ) s
    ON t.BOOK_ID = s.BOOK_ID
    WHEN MATCHED THEN UPDATE SET
        BREACH_RISK_PCT = s.BREACH_RISK_PCT,
        SCORED_AT = s.SCORED_AT
    WHEN NOT MATCHED THEN INSERT (BOOK_ID, BREACH_RISK_PCT, SCORED_AT)
        VALUES (s.BOOK_ID, s.BREACH_RISK_PCT, s.SCORED_AT);

    -- Generate alert if breach risk is high
    INSERT INTO AGENT.ALERTS (
        ALERT_ID,
        ALERT_TYPE,
        SEVERITY,
        BOOK_ID,
        MESSAGE,
        METRIC_NAME,
        METRIC_VALUE,
        THRESHOLD_VALUE
    )
    SELECT
        'ALT-' || TO_VARCHAR(SEQ_ALERT_ID.NEXTVAL),
        'HIGH_BREACH_RISK',
        'WARNING',
        BOOK_ID,
        BOOK_ID || ' book has ' || BREACH_RISK_PCT || '% probability of breaching within 3 days.',
        'BREACH_RISK_PCT',
        BREACH_RISK_PCT,
        60
    FROM ANALYTICS.BREACH_RISK_SCORES
    WHERE BREACH_RISK_PCT >= 60
      AND NOT EXISTS (
          SELECT 1 FROM AGENT.ALERTS a
          WHERE a.BOOK_ID = BREACH_RISK_SCORES.BOOK_ID
            AND a.ALERT_TYPE = 'HIGH_BREACH_RISK'
            AND a.CREATED_AT > DATEADD('HOUR', -1, CURRENT_TIMESTAMP())
      );
END;

-- Create breach risk scores table
CREATE TABLE IF NOT EXISTS ANALYTICS.BREACH_RISK_SCORES (
    BOOK_ID VARCHAR(10) PRIMARY KEY,
    BREACH_RISK_PCT FLOAT,
    SCORED_AT TIMESTAMP_NTZ
);

-- ============================================================================
-- TASK 3: SCORE CRACK FORECAST MODEL
-- Runs every 15 minutes to update crack spread forecast
-- ============================================================================

CREATE OR REPLACE TASK SCORE_CRACK_FORECAST_TASK
    WAREHOUSE = COMPUTE_WH
    SCHEDULE = '15 MINUTE'
    ALLOW_OVERLAPPING_EXECUTION = FALSE
    AFTER SCORE_BREACH_RISK_TASK
AS
BEGIN
    -- This would call the ML model in production
    -- For now, we store a simple forecast

    MERGE INTO ANALYTICS.CRACK_FORECAST t
    USING (
        SELECT
            TENOR_MONTH,
            CRACK_SPREAD_321 AS CURRENT_CRACK,
            -- Simple mean-reversion forecast
            CRACK_SPREAD_321 + (20 - CRACK_SPREAD_321) * 0.1 AS FORECAST_1D,
            CRACK_SPREAD_321 + (20 - CRACK_SPREAD_321) * 0.2 AS FORECAST_3D,
            CRACK_SPREAD_321 + (20 - CRACK_SPREAD_321) * 0.3 AS FORECAST_5D,
            CURRENT_TIMESTAMP() AS SCORED_AT
        FROM (
            SELECT DISTINCT
                DATE_TRUNC('MONTH', CURRENT_DATE()) AS TENOR_MONTH,
                CRACK_SPREAD_321
            FROM ANALYTICS.BOOK_EXPOSURE
            LIMIT 1
        )
    ) s
    ON t.TENOR_MONTH = s.TENOR_MONTH
    WHEN MATCHED THEN UPDATE SET
        CURRENT_CRACK = s.CURRENT_CRACK,
        FORECAST_1D = s.FORECAST_1D,
        FORECAST_3D = s.FORECAST_3D,
        FORECAST_5D = s.FORECAST_5D,
        SCORED_AT = s.SCORED_AT
    WHEN NOT MATCHED THEN INSERT
        (TENOR_MONTH, CURRENT_CRACK, FORECAST_1D, FORECAST_3D, FORECAST_5D, SCORED_AT)
        VALUES (s.TENOR_MONTH, s.CURRENT_CRACK, s.FORECAST_1D, s.FORECAST_3D, s.FORECAST_5D, s.SCORED_AT);
END;

-- Create crack forecast table
CREATE TABLE IF NOT EXISTS ANALYTICS.CRACK_FORECAST (
    TENOR_MONTH DATE PRIMARY KEY,
    CURRENT_CRACK FLOAT,
    FORECAST_1D FLOAT,
    FORECAST_3D FLOAT,
    FORECAST_5D FLOAT,
    SCORED_AT TIMESTAMP_NTZ
);

-- ============================================================================
-- TASK 4: CLEANUP OLD ALERTS
-- Runs daily to archive old alerts
-- ============================================================================

CREATE OR REPLACE TASK CLEANUP_ALERTS_TASK
    WAREHOUSE = COMPUTE_WH
    SCHEDULE = 'USING CRON 0 2 * * * UTC'  -- 2 AM UTC daily
    ALLOW_OVERLAPPING_EXECUTION = FALSE
AS
BEGIN
    -- Archive alerts older than 30 days
    INSERT INTO AGENT.ALERTS_ARCHIVE
    SELECT * FROM AGENT.ALERTS
    WHERE CREATED_AT < DATEADD('DAY', -30, CURRENT_TIMESTAMP());

    -- Delete archived alerts
    DELETE FROM AGENT.ALERTS
    WHERE CREATED_AT < DATEADD('DAY', -30, CURRENT_TIMESTAMP());
END;

-- Create alerts archive table
CREATE TABLE IF NOT EXISTS AGENT.ALERTS_ARCHIVE LIKE AGENT.ALERTS;

-- ============================================================================
-- START TASKS
-- ============================================================================

-- Resume tasks (they are created in suspended state)
-- ALTER TASK MONITOR_EXPOSURE_TASK RESUME;
-- ALTER TASK SCORE_BREACH_RISK_TASK RESUME;
-- ALTER TASK SCORE_CRACK_FORECAST_TASK RESUME;
-- ALTER TASK CLEANUP_ALERTS_TASK RESUME;

-- ============================================================================
-- VERIFICATION
-- ============================================================================

SHOW TASKS;

SELECT 'Tasks created successfully!' AS STATUS;
SELECT 'Run ALTER TASK <task_name> RESUME to start each task.' AS NOTE;
