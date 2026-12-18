/*
================================================================================
CRACK MARGIN SENTINEL - CONFIRM RECAP DEAL PROCEDURE
================================================================================
Confirms an extracted deal and books it to PHYSICAL_DEALS.

This procedure:
1. Validates required fields are present
2. Creates a new PHYSICAL_DEAL record
3. Updates the EXTRACTED_DEAL status
4. Logs the action to AGENT_AUDIT_LOG
5. Returns the new deal ID and exposure impact

Usage:
    CALL CONFIRM_RECAP_DEAL('EX-1001', 'trader@example.com');

================================================================================
*/

USE DATABASE CRACK_MARGIN_SENTINEL;
USE SCHEMA CURATED;

-- ============================================================================
-- Create sequence for deal IDs
-- ============================================================================

CREATE SEQUENCE IF NOT EXISTS RAW.SEQ_DEAL_ID START = 2500;

-- ============================================================================
-- CONFIRM_RECAP_DEAL: Book extracted deal to physical deals
-- ============================================================================

CREATE OR REPLACE PROCEDURE CONFIRM_RECAP_DEAL(
    P_EXTRACTED_ID VARCHAR,
    P_CONFIRMED_BY VARCHAR DEFAULT 'SYSTEM'
)
RETURNS VARIANT
LANGUAGE SQL
AS
$$
DECLARE
    v_deal_id VARCHAR;
    v_book_id VARCHAR;
    v_volume_bbl NUMBER;
    v_buy_sell VARCHAR;
    v_commodity_type VARCHAR;
    v_grade VARCHAR;
    v_exposure_change NUMBER;
    v_new_utilization NUMBER;
    v_result VARIANT;
    v_recap_id VARCHAR;
BEGIN
    -- Get the extracted deal
    SELECT
        RECAP_ID,
        GRADE,
        COMMODITY_TYPE,
        BUY_SELL,
        VOLUME_BBL,
        BOOK_ID
    INTO
        :v_recap_id,
        :v_grade,
        :v_commodity_type,
        :v_buy_sell,
        :v_volume_bbl,
        :v_book_id
    FROM CURATED.EXTRACTED_DEALS
    WHERE EXTRACTED_ID = :P_EXTRACTED_ID
      AND STATUS = 'PENDING';

    -- Check if deal exists
    IF (v_grade IS NULL) THEN
        RETURN OBJECT_CONSTRUCT(
            'success', FALSE,
            'error', 'Extracted deal not found or already processed',
            'extracted_id', P_EXTRACTED_ID
        );
    END IF;

    -- Validate required fields
    IF (v_volume_bbl IS NULL OR v_volume_bbl <= 0) THEN
        RETURN OBJECT_CONSTRUCT(
            'success', FALSE,
            'error', 'Volume is required and must be positive',
            'extracted_id', P_EXTRACTED_ID
        );
    END IF;

    IF (v_book_id IS NULL) THEN
        RETURN OBJECT_CONSTRUCT(
            'success', FALSE,
            'error', 'Book ID (delivery month) is required',
            'extracted_id', P_EXTRACTED_ID
        );
    END IF;

    -- Generate deal ID
    -- Sequences must be read via SELECT ... INTO, not in an assignment
    SELECT 'PH-' || TO_VARCHAR(RAW.SEQ_DEAL_ID.NEXTVAL) INTO :v_deal_id;

    -- Insert into PHYSICAL_DEALS
    INSERT INTO RAW.PHYSICAL_DEALS (
        DEAL_ID,
        BOOK_ID,
        COMMODITY_TYPE,
        GRADE,
        BUY_SELL,
        VOLUME_BBL,
        DELIVERY_MONTH,
        INCOTERM,
        LOAD_PORT,
        DISCHARGE_PORT,
        LAYCAN_START,
        LAYCAN_END,
        PRICE_BASIS,
        PREMIUM,
        PRICING_PERIOD,
        TOLERANCE_PCT,
        COUNTERPARTY,
        TRADE_TS,
        SOURCE
    )
    SELECT
        :v_deal_id,
        BOOK_ID,
        COALESCE(COMMODITY_TYPE, 'CRUDE'),
        GRADE,
        BUY_SELL,
        VOLUME_BBL,
        DELIVERY_MONTH,
        INCOTERM,
        LOAD_PORT,
        NULL,  -- DISCHARGE_PORT
        TRY_TO_DATE(SPLIT_PART(LAYCAN, '-', 1) || ' 2027', 'MON DD YYYY'),
        TRY_TO_DATE(SPLIT_PART(LAYCAN, '-', 2) || ' 2027', 'DD YYYY'),
        PRICE_BASIS,
        PREMIUM,
        PRICING_PERIOD,
        TOLERANCE_PCT,
        COUNTERPARTY,
        CURRENT_TIMESTAMP(),
        'Recap ' || RECAP_ID
    FROM CURATED.EXTRACTED_DEALS
    WHERE EXTRACTED_ID = :P_EXTRACTED_ID;

    -- Update extracted deal status
    UPDATE CURATED.EXTRACTED_DEALS
    SET STATUS = 'CONFIRMED',
        CONFIRMED_TS = CURRENT_TIMESTAMP(),
        CONFIRMED_BY = :P_CONFIRMED_BY
    WHERE EXTRACTED_ID = :P_EXTRACTED_ID;

    -- Update recap status
    UPDATE RAW.TRADE_RECAPS
    SET STATUS = 'CONFIRMED',
        DEAL_ID = :v_deal_id
    WHERE RECAP_ID = :v_recap_id;

    -- Calculate exposure change
    -- Crude BUY = positive exposure, SELL = negative
    -- Product SELL = negative (offsets crack risk), BUY = positive
    SELECT
        CASE
            WHEN :v_commodity_type = 'CRUDE' AND :v_buy_sell = 'BUY' THEN :v_volume_bbl
            WHEN :v_commodity_type = 'CRUDE' AND :v_buy_sell = 'SELL' THEN -:v_volume_bbl
            WHEN :v_commodity_type = 'PRODUCT' AND :v_buy_sell = 'SELL' THEN -:v_volume_bbl * 0.5
            WHEN :v_commodity_type = 'PRODUCT' AND :v_buy_sell = 'BUY' THEN :v_volume_bbl * 0.5
            ELSE 0
        END
    INTO :v_exposure_change;

    -- Get new utilization (will be updated when Dynamic Table refreshes)
    SELECT LIMIT_UTILIZATION_PCT
    INTO :v_new_utilization
    FROM ANALYTICS.BOOK_EXPOSURE
    WHERE BOOK_ID = :v_book_id;

    -- Log to audit
    INSERT INTO AGENT.AGENT_AUDIT_LOG (
        LOG_ID,
        ACTION_TYPE,
        RESPONSE_SUMMARY,
        DATA_SOURCES,
        STATUS,
        ACTION_TS
    ) VALUES (
        UUID_STRING(),
        'DEAL_CONFIRMED',
        :v_recap_id || ' confirmed as ' || :v_deal_id || '; ' || :v_book_id ||
        ' book exposure ' || IFF(:v_exposure_change >= 0, '+', '') ||
        ROUND(:v_exposure_change / 1000000, 2) || 'M bbl',
        ARRAY_CONSTRUCT('EXTRACTED_DEALS', 'PHYSICAL_DEALS', 'BOOK_EXPOSURE'),
        'SUCCESS',
        CURRENT_TIMESTAMP()
    );

    -- Build result
    v_result := OBJECT_CONSTRUCT(
        'success', TRUE,
        'deal_id', v_deal_id,
        'recap_id', v_recap_id,
        'book_id', v_book_id,
        'grade', v_grade,
        'buy_sell', v_buy_sell,
        'volume_bbl', v_volume_bbl,
        'exposure_change_bbl', v_exposure_change,
        'exposure_change_m_bbl', ROUND(v_exposure_change / 1000000, 2),
        'message', v_deal_id || ' booked to ' || v_book_id || ' book. Exposure ' ||
                  IFF(v_exposure_change >= 0, 'rose', 'fell') || ' by ' ||
                  ABS(ROUND(v_exposure_change / 1000000, 2)) || 'M bbl.'
    );

    RETURN v_result;
END;
$$;

-- ============================================================================
-- HELPER PROCEDURE: Update extracted deal fields before confirmation
-- ============================================================================

CREATE OR REPLACE PROCEDURE UPDATE_EXTRACTED_DEAL(
    P_EXTRACTED_ID VARCHAR,
    P_FIELD_NAME VARCHAR,
    P_FIELD_VALUE VARCHAR
)
RETURNS VARIANT
LANGUAGE SQL
AS
$$
DECLARE
    v_sql VARCHAR;
BEGIN
    -- Validate field name (prevent SQL injection)
    IF (P_FIELD_NAME NOT IN ('GRADE', 'COMMODITY_TYPE', 'BUY_SELL', 'VOLUME_BBL',
                              'DELIVERY_MONTH', 'BOOK_ID', 'INCOTERM', 'LOAD_PORT',
                              'LAYCAN', 'PRICE_BASIS', 'PREMIUM', 'PRICING_PERIOD',
                              'TOLERANCE_PCT', 'COUNTERPARTY')) THEN
        RETURN OBJECT_CONSTRUCT(
            'success', FALSE,
            'error', 'Invalid field name'
        );
    END IF;

    -- Update the field
    EXECUTE IMMEDIATE
        'UPDATE CURATED.EXTRACTED_DEALS SET ' || P_FIELD_NAME || ' = ? WHERE EXTRACTED_ID = ?'
        USING (P_FIELD_VALUE, P_EXTRACTED_ID);

    -- Update book_id if delivery_month changed
    IF (P_FIELD_NAME = 'DELIVERY_MONTH') THEN
        UPDATE CURATED.EXTRACTED_DEALS
        SET BOOK_ID = CASE MONTH(TRY_TO_DATE(:P_FIELD_VALUE))
            WHEN 1 THEN 'Jan'
            WHEN 2 THEN 'Feb'
            WHEN 3 THEN 'Mar'
            WHEN 4 THEN 'Apr'
            WHEN 5 THEN 'May'
            WHEN 6 THEN 'Jun'
            ELSE BOOK_ID
        END
        WHERE EXTRACTED_ID = :P_EXTRACTED_ID;
    END IF;

    RETURN OBJECT_CONSTRUCT(
        'success', TRUE,
        'extracted_id', P_EXTRACTED_ID,
        'field', P_FIELD_NAME,
        'new_value', P_FIELD_VALUE
    );
END;
$$;

SELECT 'CONFIRM_RECAP_DEAL procedure created successfully!' AS STATUS;
