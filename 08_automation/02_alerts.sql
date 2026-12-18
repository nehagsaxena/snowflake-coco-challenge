/*
================================================================================
CRACK MARGIN SENTINEL - SNOWFLAKE ALERTS
================================================================================
Creates Snowflake Alerts for proactive notification when:
1. Exposure exceeds early warning threshold (85%)
2. Exposure exceeds limit (100%)
3. MTM loss exceeds threshold
4. Breach risk model predicts high probability

================================================================================
*/

USE DATABASE CRACK_MARGIN_SENTINEL;
USE SCHEMA AGENT;

-- ============================================================================
-- ALERT 1: EARLY WARNING ALERT
-- Fires when any book reaches 85% of exposure limit
-- ============================================================================

CREATE OR REPLACE ALERT EARLY_WARNING_ALERT
    WAREHOUSE = COMPUTE_WH
    SCHEDULE = '1 MINUTE'
    IF (EXISTS (
        SELECT 1
        FROM ANALYTICS.BOOK_EXPOSURE
        WHERE LIMIT_UTILIZATION_PCT >= 85
          AND LIMIT_UTILIZATION_PCT < 100
    ))
    THEN
        CALL SYSTEM$SEND_EMAIL(
            'crack_margin_alerts',
            'trading-desk@example.com',
            'Early Warning: Exposure approaching limit',
            (SELECT LISTAGG(
                BOOK_ID || ' book is at ' ||
                ROUND(LIMIT_UTILIZATION_PCT, 1) || '% of limit (' ||
                ROUND(NET_EXPOSURE_BBL / 1000000, 2) || 'M bbl)',
                '\n'
            )
            FROM ANALYTICS.BOOK_EXPOSURE
            WHERE LIMIT_UTILIZATION_PCT >= 85 AND LIMIT_UTILIZATION_PCT < 100)
        );

-- Note: SYSTEM$SEND_EMAIL requires email integration to be configured
-- Alternative: Insert into a notifications table

-- ============================================================================
-- ALERT 2: LIMIT BREACH ALERT
-- Fires when any book exceeds 100% of exposure limit
-- ============================================================================

CREATE OR REPLACE ALERT LIMIT_BREACH_ALERT
    WAREHOUSE = COMPUTE_WH
    SCHEDULE = '1 MINUTE'
    IF (EXISTS (
        SELECT 1
        FROM ANALYTICS.BOOK_EXPOSURE
        WHERE LIMIT_UTILIZATION_PCT >= 100
    ))
    THEN
        CALL SYSTEM$SEND_EMAIL(
            'crack_margin_alerts',
            'risk-committee@example.com,trading-desk@example.com',
            'CRITICAL: Exposure Limit BREACHED',
            (SELECT LISTAGG(
                '*** BREACH *** ' || BOOK_ID || ' book is at ' ||
                ROUND(LIMIT_UTILIZATION_PCT, 1) || '% of limit.\n' ||
                'Net exposure: ' || ROUND(NET_EXPOSURE_BBL / 1000000, 2) || 'M bbl\n' ||
                'Limit: ' || ROUND(EXPOSURE_LIMIT_BBL / 1000000, 1) || 'M bbl\n' ||
                'Immediate action required. Policy 4.2 applies.',
                '\n\n'
            )
            FROM ANALYTICS.BOOK_EXPOSURE
            WHERE LIMIT_UTILIZATION_PCT >= 100)
        );

-- ============================================================================
-- ALERT 3: HIGH BREACH RISK ALERT
-- Fires when breach probability exceeds 60%
-- ============================================================================

CREATE OR REPLACE ALERT HIGH_BREACH_RISK_ALERT
    WAREHOUSE = COMPUTE_WH
    SCHEDULE = '15 MINUTE'
    IF (EXISTS (
        SELECT 1
        FROM ANALYTICS.BREACH_RISK_SCORES
        WHERE BREACH_RISK_PCT >= 60
    ))
    THEN
        CALL SYSTEM$SEND_EMAIL(
            'crack_margin_alerts',
            'trading-desk@example.com',
            'High Breach Risk Warning',
            (SELECT LISTAGG(
                BOOK_ID || ' book has ' ||
                ROUND(BREACH_RISK_PCT, 0) || '% probability of breaching within 3 days.\n' ||
                'Consider reducing exposure or increasing hedges.',
                '\n\n'
            )
            FROM ANALYTICS.BREACH_RISK_SCORES
            WHERE BREACH_RISK_PCT >= 60)
        );

-- ============================================================================
-- ALERT 4: MTM LOSS ALERT
-- Fires when daily MTM loss exceeds threshold
-- ============================================================================

CREATE OR REPLACE ALERT MTM_LOSS_ALERT
    WAREHOUSE = COMPUTE_WH
    SCHEDULE = '5 MINUTE'
    IF (EXISTS (
        SELECT 1
        FROM ANALYTICS.BOOK_EXPOSURE
        WHERE MTM_USD < -4000000  -- $4M loss threshold (80% of $5M limit)
    ))
    THEN
        CALL SYSTEM$SEND_EMAIL(
            'crack_margin_alerts',
            'cfo@example.com,risk-committee@example.com',
            'MTM Loss Warning',
            (SELECT LISTAGG(
                BOOK_ID || ' book has MTM loss of $' ||
                ROUND(ABS(MTM_USD) / 1000000, 1) || 'M today.\n' ||
                'Daily loss limit is $5M.',
                '\n\n'
            )
            FROM ANALYTICS.BOOK_EXPOSURE
            WHERE MTM_USD < -4000000)
        );

-- ============================================================================
-- NOTIFICATION TABLE (Alternative to email)
-- For systems without email integration configured
-- ============================================================================

CREATE TABLE IF NOT EXISTS NOTIFICATIONS (
    NOTIFICATION_ID VARCHAR(36) PRIMARY KEY DEFAULT UUID_STRING(),
    NOTIFICATION_TYPE VARCHAR(50) NOT NULL,
    SEVERITY VARCHAR(20) NOT NULL,
    SUBJECT VARCHAR(200) NOT NULL,
    MESSAGE VARCHAR(4000) NOT NULL,
    RECIPIENTS VARCHAR(500),
    ACKNOWLEDGED BOOLEAN DEFAULT FALSE,
    ACKNOWLEDGED_BY VARCHAR(100),
    ACKNOWLEDGED_TS TIMESTAMP_NTZ,
    CREATED_AT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ============================================================================
-- NOTIFICATION PROCEDURE (Alternative to email)
-- ============================================================================

CREATE OR REPLACE PROCEDURE SEND_NOTIFICATION(
    P_TYPE VARCHAR,
    P_SEVERITY VARCHAR,
    P_SUBJECT VARCHAR,
    P_MESSAGE VARCHAR,
    P_RECIPIENTS VARCHAR DEFAULT NULL
)
RETURNS VARCHAR
LANGUAGE SQL
AS
$$
BEGIN
    INSERT INTO NOTIFICATIONS (
        NOTIFICATION_TYPE, SEVERITY, SUBJECT, MESSAGE, RECIPIENTS
    ) VALUES (
        :P_TYPE, :P_SEVERITY, :P_SUBJECT, :P_MESSAGE, :P_RECIPIENTS
    );

    -- In production, this could also:
    -- - Send to Slack/Teams webhook
    -- - Push to mobile notification service
    -- - Trigger PagerDuty alert

    RETURN 'Notification sent';
END;
$$;

-- ============================================================================
-- STREAM-BASED ALERT (Alternative approach)
-- Uses a stream on BOOK_EXPOSURE for real-time alerts
-- ============================================================================

CREATE OR REPLACE STREAM EXPOSURE_CHANGES_STREAM
    ON TABLE ANALYTICS.BOOK_EXPOSURE
    APPEND_ONLY = FALSE
    SHOW_INITIAL_ROWS = FALSE;

-- Task to process stream
CREATE OR REPLACE TASK PROCESS_EXPOSURE_CHANGES_TASK
    WAREHOUSE = COMPUTE_WH
    SCHEDULE = '1 MINUTE'
    WHEN SYSTEM$STREAM_HAS_DATA('EXPOSURE_CHANGES_STREAM')
AS
BEGIN
    -- Check for threshold crossings
    FOR rec IN (
        SELECT
            BOOK_ID,
            LIMIT_UTILIZATION_PCT,
            METADATA$ACTION AS ACTION,
            METADATA$ISUPDATE AS IS_UPDATE
        FROM EXPOSURE_CHANGES_STREAM
        WHERE LIMIT_UTILIZATION_PCT >= 85
    ) DO
        CALL SEND_NOTIFICATION(
            'EXPOSURE_CHANGE',
            IFF(rec.LIMIT_UTILIZATION_PCT >= 100, 'CRITICAL', 'WARNING'),
            rec.BOOK_ID || ' exposure changed',
            rec.BOOK_ID || ' book is now at ' ||
                ROUND(rec.LIMIT_UTILIZATION_PCT, 1) || '% of limit.',
            'trading-desk@example.com'
        );
    END FOR;
END;

-- ============================================================================
-- START ALERTS
-- ============================================================================

-- Resume alerts (they are created in suspended state)
-- ALTER ALERT EARLY_WARNING_ALERT RESUME;
-- ALTER ALERT LIMIT_BREACH_ALERT RESUME;
-- ALTER ALERT HIGH_BREACH_RISK_ALERT RESUME;
-- ALTER ALERT MTM_LOSS_ALERT RESUME;
-- ALTER TASK PROCESS_EXPOSURE_CHANGES_TASK RESUME;

-- ============================================================================
-- VERIFICATION
-- ============================================================================

SHOW ALERTS;

-- View recent notifications
SELECT * FROM NOTIFICATIONS ORDER BY CREATED_AT DESC LIMIT 10;

SELECT 'Alerts created successfully!' AS STATUS;
SELECT 'Run ALTER ALERT <alert_name> RESUME to start each alert.' AS NOTE;
