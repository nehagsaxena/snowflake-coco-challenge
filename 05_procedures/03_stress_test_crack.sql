/*
================================================================================
CRACK MARGIN SENTINEL - STRESS TEST PROCEDURE
================================================================================
Runs a stress test scenario by shocking crude oil prices and calculating
the impact on MTM and limit utilization.

This procedure:
1. Takes a price shock amount ($/bbl)
2. Recalculates MTM for all positions with shocked prices
3. Returns the impact by book
4. Logs the stress test to audit

Usage:
    CALL STRESS_TEST_CRACK(3.0);  -- What if Dubai rises $3?
    CALL STRESS_TEST_CRACK(-2.5); -- What if Dubai falls $2.50?

================================================================================
*/

USE DATABASE CRACK_MARGIN_SENTINEL;
USE SCHEMA ANALYTICS;

-- ============================================================================
-- STRESS_TEST_CRACK: Run price shock scenario
-- ============================================================================

CREATE OR REPLACE PROCEDURE STRESS_TEST_CRACK(
    P_CRUDE_SHOCK FLOAT,          -- $/bbl change in crude (Dubai)
    P_PRODUCT_SHOCK FLOAT DEFAULT NULL,  -- $/bbl change in products (optional)
    P_BOOK_ID VARCHAR DEFAULT NULL -- Optional: stress test single book
)
RETURNS VARIANT
LANGUAGE SQL
AS
$$
DECLARE
    v_product_shock FLOAT;
    v_results VARIANT;
    v_total_loss FLOAT;
    v_breach_books ARRAY;
BEGIN
    -- Default product shock to half of crude (crack narrows)
    v_product_shock := COALESCE(P_PRODUCT_SHOCK, P_CRUDE_SHOCK * 0.3);

    -- Calculate stressed MTM and exposure for each book
    CREATE OR REPLACE TEMPORARY TABLE STRESS_TEST_RESULTS AS
    WITH current_exposure AS (
        SELECT
            BOOK_ID,
            NET_EXPOSURE_BBL,
            PHYSICAL_EXPOSURE_BBL,
            HEDGE_EXPOSURE_BBL,
            MTM_USD,
            LIMIT_UTILIZATION_PCT,
            EXPOSURE_LIMIT_BBL,
            CRACK_SPREAD_321
        FROM ANALYTICS.BOOK_EXPOSURE
        WHERE P_BOOK_ID IS NULL OR BOOK_ID = P_BOOK_ID
    ),
    stressed AS (
        SELECT
            BOOK_ID,
            NET_EXPOSURE_BBL,
            PHYSICAL_EXPOSURE_BBL,
            HEDGE_EXPOSURE_BBL,
            MTM_USD AS CURRENT_MTM_USD,

            -- Stressed MTM calculation
            -- Crude positions: lose money when crude rises (long crude = short crack)
            -- Product positions: gain money when products rise
            -- Net impact on crack exposure when crude rises more than products
            MTM_USD - (PHYSICAL_EXPOSURE_BBL * :P_CRUDE_SHOCK) +
                     (ABS(HEDGE_EXPOSURE_BBL) * :P_CRUDE_SHOCK * 0.8)  -- Hedges offset ~80%
            AS STRESSED_MTM_USD,

            -- MTM change
            -(PHYSICAL_EXPOSURE_BBL * :P_CRUDE_SHOCK) +
             (ABS(HEDGE_EXPOSURE_BBL) * :P_CRUDE_SHOCK * 0.8)
            AS MTM_CHANGE_USD,

            LIMIT_UTILIZATION_PCT AS CURRENT_UTILIZATION_PCT,
            EXPOSURE_LIMIT_BBL,

            -- Stressed utilization (exposure doesn't change, just MTM)
            LIMIT_UTILIZATION_PCT +
                (:P_CRUDE_SHOCK * ABS(NET_EXPOSURE_BBL) / EXPOSURE_LIMIT_BBL * 2)
            AS STRESSED_UTILIZATION_PCT,

            CRACK_SPREAD_321 AS CURRENT_CRACK,
            CRACK_SPREAD_321 - :P_CRUDE_SHOCK + :v_product_shock AS STRESSED_CRACK

        FROM current_exposure
    )
    SELECT
        *,
        CASE
            WHEN STRESSED_UTILIZATION_PCT >= 100 THEN 'BREACH'
            WHEN STRESSED_UTILIZATION_PCT >= 85 THEN 'WARNING'
            ELSE 'OK'
        END AS STRESSED_STATUS
    FROM stressed;

    -- Calculate totals
    SELECT SUM(MTM_CHANGE_USD), ARRAY_AGG(BOOK_ID)
    INTO :v_total_loss, :v_breach_books
    FROM STRESS_TEST_RESULTS
    WHERE STRESSED_STATUS = 'BREACH';

    -- Build detailed results
    SELECT ARRAY_AGG(
        OBJECT_CONSTRUCT(
            'book_id', BOOK_ID,
            'current_mtm_usd', ROUND(CURRENT_MTM_USD, 0),
            'stressed_mtm_usd', ROUND(STRESSED_MTM_USD, 0),
            'mtm_change_usd', ROUND(MTM_CHANGE_USD, 0),
            'mtm_change_m_usd', ROUND(MTM_CHANGE_USD / 1000000, 2),
            'current_utilization_pct', ROUND(CURRENT_UTILIZATION_PCT, 1),
            'stressed_utilization_pct', ROUND(STRESSED_UTILIZATION_PCT, 1),
            'current_crack', ROUND(CURRENT_CRACK, 2),
            'stressed_crack', ROUND(STRESSED_CRACK, 2),
            'status', STRESSED_STATUS,
            'exposure_bbl', ROUND(NET_EXPOSURE_BBL, 0)
        )
    )
    INTO :v_results
    FROM STRESS_TEST_RESULTS
    ORDER BY ABS(MTM_CHANGE_USD) DESC;

    -- Log to audit
    INSERT INTO AGENT.AGENT_AUDIT_LOG (
        LOG_ID,
        ACTION_TYPE,
        USER_QUERY,
        TOOLS_CALLED,
        RESPONSE_SUMMARY,
        DATA_SOURCES,
        STATUS,
        ACTION_TS
    ) VALUES (
        UUID_STRING(),
        'STRESS_TEST',
        'What if crude rises $' || :P_CRUDE_SHOCK || '?',
        ARRAY_CONSTRUCT('STRESS_TEST_CRACK'),
        'Stress test: Dubai ' || IFF(:P_CRUDE_SHOCK >= 0, '+', '') || :P_CRUDE_SHOCK ||
        ' $/bbl. Total MTM impact: ' || ROUND(:v_total_loss / 1000000, 1) || 'M USD. ' ||
        IFF(ARRAY_SIZE(:v_breach_books) > 0,
            'Books at risk of breach: ' || ARRAY_TO_STRING(:v_breach_books, ', '),
            'No breaches projected.'),
        ARRAY_CONSTRUCT('BOOK_EXPOSURE', 'PRICE_CURVES'),
        'SUCCESS',
        CURRENT_TIMESTAMP()
    );

    -- Return comprehensive result
    RETURN OBJECT_CONSTRUCT(
        'scenario', OBJECT_CONSTRUCT(
            'crude_shock', P_CRUDE_SHOCK,
            'product_shock', v_product_shock,
            'description', 'What if Dubai ' || IFF(P_CRUDE_SHOCK >= 0, 'rises', 'falls') ||
                          ' $' || ABS(P_CRUDE_SHOCK) || '/bbl'
        ),
        'summary', OBJECT_CONSTRUCT(
            'total_mtm_impact_usd', ROUND((SELECT SUM(MTM_CHANGE_USD) FROM STRESS_TEST_RESULTS), 0),
            'total_mtm_impact_m_usd', ROUND((SELECT SUM(MTM_CHANGE_USD) FROM STRESS_TEST_RESULTS) / 1000000, 2),
            'books_at_breach', COALESCE(v_breach_books, ARRAY_CONSTRUCT()),
            'worst_book', (SELECT BOOK_ID FROM STRESS_TEST_RESULTS ORDER BY MTM_CHANGE_USD LIMIT 1),
            'worst_loss_m_usd', ROUND((SELECT MIN(MTM_CHANGE_USD) FROM STRESS_TEST_RESULTS) / 1000000, 2)
        ),
        'details', v_results,
        'loss_limit_check', OBJECT_CONSTRUCT(
            'daily_loss_limit_usd', 5000000,
            'projected_loss_usd', ABS(ROUND((SELECT SUM(MTM_CHANGE_USD) FROM STRESS_TEST_RESULTS), 0)),
            'exceeds_limit', ABS((SELECT SUM(MTM_CHANGE_USD) FROM STRESS_TEST_RESULTS)) > 5000000
        )
    );
END;
$$;

-- ============================================================================
-- QUICK STRESS TEST: Simplified version for agent
-- ============================================================================

CREATE OR REPLACE FUNCTION QUICK_STRESS_TEST(
    P_BOOK_ID VARCHAR,
    P_CRUDE_SHOCK FLOAT
)
RETURNS TABLE (
    BOOK_ID VARCHAR,
    EXPOSURE_BBL NUMBER,
    MTM_LOSS_USD NUMBER,
    STRESSED_UTILIZATION_PCT FLOAT,
    EXCEEDS_LIMIT BOOLEAN
)
AS
$$
    SELECT
        BOOK_ID,
        NET_EXPOSURE_BBL AS EXPOSURE_BBL,
        ROUND(NET_EXPOSURE_BBL * P_CRUDE_SHOCK, 0) AS MTM_LOSS_USD,
        ROUND(LIMIT_UTILIZATION_PCT + (P_CRUDE_SHOCK * 3), 1) AS STRESSED_UTILIZATION_PCT,
        (LIMIT_UTILIZATION_PCT + (P_CRUDE_SHOCK * 3)) >= 100 AS EXCEEDS_LIMIT
    FROM ANALYTICS.BOOK_EXPOSURE
    WHERE BOOK_ID = P_BOOK_ID
$$;

SELECT 'STRESS_TEST_CRACK procedure created successfully!' AS STATUS;
