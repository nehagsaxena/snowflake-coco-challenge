-- /*
-- ================================================================================
-- CRACK MARGIN SENTINEL - PROCESS RECAP PROCEDURE
-- ================================================================================
-- Processes a trade recap text using the fine-tuned LLM to extract deal fields.

-- This procedure:
-- 1. Inserts the recap into RECAP_INBOX
-- 2. Calls the fine-tuned RECAP_EXTRACTOR model
-- 3. Writes extracted fields to EXTRACTED_DEALS
-- 4. Returns the extraction result

-- Usage:
--     CALL PROCESS_RECAP('Done: we bought 250 kb Murban, FOB Fujairah...');

-- ================================================================================
-- */

-- USE DATABASE CRACK_MARGIN_SENTINEL;
-- USE SCHEMA CURATED;

-- -- ============================================================================
-- -- HELPER FUNCTION: Generate unique IDs
-- -- ============================================================================

-- CREATE OR REPLACE FUNCTION GENERATE_RECAP_ID()
-- RETURNS VARCHAR
-- AS
-- $$
--     'RC-' || TO_VARCHAR(SEQ_RECAP_ID.NEXTVAL)
-- $$;

-- CREATE OR REPLACE FUNCTION GENERATE_EXTRACTED_ID()
-- RETURNS VARCHAR
-- AS
-- $$
--     'EX-' || TO_VARCHAR(SEQ_EXTRACTED_ID.NEXTVAL)
-- $$;

-- -- Create sequences for ID generation
-- CREATE SEQUENCE IF NOT EXISTS SEQ_RECAP_ID START = 3000;
-- CREATE SEQUENCE IF NOT EXISTS SEQ_EXTRACTED_ID START = 1000;

-- -- ============================================================================
-- -- PROCESS_RECAP: Main procedure to extract deals from recap text
-- -- ============================================================================

-- CREATE OR REPLACE PROCEDURE PROCESS_RECAP(
--     P_RAW_TEXT VARCHAR,
--     P_SENDER VARCHAR DEFAULT NULL
-- )
-- RETURNS VARIANT
-- LANGUAGE SQL
-- AS
-- $$
-- DECLARE
--     v_recap_id VARCHAR;
--     v_extracted_id VARCHAR;
--     v_extracted_json VARIANT;
--     v_confidence FLOAT;
--     v_missing_fields VARIANT;
--     v_result VARIANT;
-- BEGIN
--     -- Generate IDs
--     v_recap_id := 'RC-' || TO_VARCHAR(SEQ_RECAP_ID.NEXTVAL);
--     v_extracted_id := 'EX-' || TO_VARCHAR(SEQ_EXTRACTED_ID.NEXTVAL);

--     -- Insert into RECAP_INBOX
--     INSERT INTO RAW.TRADE_RECAPS (
--         RECAP_ID, RAW_TEXT, RECEIVED_TS, SENDER, STATUS
--     ) VALUES (
--         :v_recap_id,
--         :P_RAW_TEXT,
--         CURRENT_TIMESTAMP(),
--         :P_SENDER,
--         'PROCESSING'
--     );

--     -- Call the fine-tuned model for extraction
--     -- Note: In production, this would call the actual fine-tuned model
--     -- For now, we use SNOWFLAKE.CORTEX.COMPLETE with a detailed prompt

--     SELECT SNOWFLAKE.CORTEX.COMPLETE(
--         'mistral-large2',
--         ARRAY_CONSTRUCT(
--             OBJECT_CONSTRUCT(
--                 'role', 'system',
--                 'content', 'You are a trade recap extractor for oil trading. Extract deal fields from the recap text and return a JSON object with these fields: grade, commodity_type (CRUDE or PRODUCT), buy_sell (BUY or SELL), volume_bbl (integer), incoterm, port, laycan, delivery_month (YYYY-MM-01 format), price_basis, premium (number), pricing_period, tolerance_pct, counterparty. Use null for missing fields. Return ONLY valid JSON, no explanation.'
--             ),
--             OBJECT_CONSTRUCT(
--                 'role', 'user',
--                 'content', :P_RAW_TEXT
--             )
--         ),
--         OBJECT_CONSTRUCT(
--             'temperature', 0.1,
--             'max_tokens', 500
--         )
--     ) INTO :v_extracted_json;

--     -- Parse the response
--     -- The model returns a string, so we need to parse it as JSON
--     LET v_json_str VARCHAR := v_extracted_json:choices[0]:messages::VARCHAR;

--     -- Try to parse as JSON
--     BEGIN
--         v_extracted_json := TRY_PARSE_JSON(v_json_str);
--         IF (v_extracted_json IS NULL) THEN
--             -- Try to extract JSON from the response
--             v_extracted_json := TRY_PARSE_JSON(
--                 REGEXP_SUBSTR(v_json_str, '\\{.*\\}', 1, 1, 's')
--             );
--         END IF;
--     EXCEPTION
--         WHEN OTHER THEN
--             v_extracted_json := NULL;
--     END;

--     -- Determine confidence and missing fields
--     IF (v_extracted_json IS NOT NULL) THEN
--         v_confidence := 0.85;  -- Base confidence

--         -- Check for required fields
--         LET required_fields ARRAY := ARRAY_CONSTRUCT('grade', 'buy_sell', 'volume_bbl', 'price_basis', 'delivery_month');
--         LET missing ARRAY := ARRAY_CONSTRUCT();

--         FOR i IN 0 TO ARRAY_SIZE(required_fields) - 1 DO
--             LET field VARCHAR := required_fields[i]::VARCHAR;
--             IF (v_extracted_json[field] IS NULL OR v_extracted_json[field]::VARCHAR = '') THEN
--                 missing := ARRAY_APPEND(missing, field);
--                 v_confidence := v_confidence - 0.1;
--             END IF;
--         END FOR;

--         v_missing_fields := missing;
--     ELSE
--         v_confidence := 0;
--         v_missing_fields := ARRAY_CONSTRUCT('ALL - EXTRACTION FAILED');
--     END IF;

--     -- Determine book from delivery month
--     LET v_book_id VARCHAR := NULL;
--     IF (v_extracted_json:delivery_month IS NOT NULL) THEN
--         LET month_num INTEGER := MONTH(TRY_TO_DATE(v_extracted_json:delivery_month::VARCHAR));
--         IF (month_num BETWEEN 1 AND 6) THEN
--             v_book_id := CASE month_num
--                 WHEN 1 THEN 'Jan'
--                 WHEN 2 THEN 'Feb'
--                 WHEN 3 THEN 'Mar'
--                 WHEN 4 THEN 'Apr'
--                 WHEN 5 THEN 'May'
--                 WHEN 6 THEN 'Jun'
--             END;
--         END IF;
--     END IF;

--     -- Insert into EXTRACTED_DEALS
--     INSERT INTO CURATED.EXTRACTED_DEALS (
--         EXTRACTED_ID,
--         RECAP_ID,
--         GRADE,
--         COMMODITY_TYPE,
--         BUY_SELL,
--         VOLUME_BBL,
--         DELIVERY_MONTH,
--         BOOK_ID,
--         INCOTERM,
--         LOAD_PORT,
--         LAYCAN,
--         PRICE_BASIS,
--         PREMIUM,
--         PRICING_PERIOD,
--         TOLERANCE_PCT,
--         COUNTERPARTY,
--         CONFIDENCE_SCORE,
--         MISSING_FIELDS,
--         STATUS,
--         EXTRACTED_TS
--     ) VALUES (
--         :v_extracted_id,
--         :v_recap_id,
--         :v_extracted_json:grade::VARCHAR,
--         :v_extracted_json:commodity_type::VARCHAR,
--         :v_extracted_json:buy_sell::VARCHAR,
--         :v_extracted_json:volume_bbl::NUMBER,
--         TRY_TO_DATE(:v_extracted_json:delivery_month::VARCHAR),
--         :v_book_id,
--         :v_extracted_json:incoterm::VARCHAR,
--         :v_extracted_json:port::VARCHAR,
--         :v_extracted_json:laycan::VARCHAR,
--         :v_extracted_json:price_basis::VARCHAR,
--         :v_extracted_json:premium::NUMBER,
--         :v_extracted_json:pricing_period::VARCHAR,
--         :v_extracted_json:tolerance_pct::NUMBER,
--         :v_extracted_json:counterparty::VARCHAR,
--         :v_confidence,
--         :v_missing_fields,
--         'PENDING',
--         CURRENT_TIMESTAMP()
--     );

--     -- Update recap status
--     UPDATE RAW.TRADE_RECAPS
--     SET STATUS = 'EXTRACTED',
--         EXTRACTED_JSON = :v_extracted_json,
--         PROCESSED_TS = CURRENT_TIMESTAMP()
--     WHERE RECAP_ID = :v_recap_id;

--     -- Build result
--     v_result := OBJECT_CONSTRUCT(
--         'recap_id', v_recap_id,
--         'extracted_id', v_extracted_id,
--         'extracted_fields', v_extracted_json,
--         'confidence', v_confidence,
--         'missing_fields', v_missing_fields,
--         'book_id', v_book_id,
--         'status', IFF(ARRAY_SIZE(v_missing_fields) = 0, 'COMPLETE', 'INCOMPLETE')
--     );

--     RETURN v_result;
-- END;
-- $$;

-- -- ============================================================================
-- -- TEST THE PROCEDURE
-- -- ============================================================================

-- -- Test with a complete recap
-- -- CALL PROCESS_RECAP('Done: we bought 250 kb Murban, FOB Fujairah, Mar 18-20 laycan, Murban IFAD + 0.85, pricing Mar avg, 1% tol. Cpty ADNOC Trading.');

-- -- Test with an incomplete recap
-- -- CALL PROCESS_RECAP('Done Arab Medium FOB Ras Tanura, OSP - 0.20, pricing BL month avg Dubai. Vol and laycan tbc.');

-- SELECT 'PROCESS_RECAP procedure created successfully!' AS STATUS;


/*
================================================================================
CRACK MARGIN SENTINEL - PROCESS RECAP PROCEDURE
================================================================================
Processes a trade recap text using the fine-tuned LLM to extract deal fields.

This procedure:
1. Inserts the recap into RECAP_INBOX
2. Calls the fine-tuned RECAP_EXTRACTOR model
3. Writes extracted fields to EXTRACTED_DEALS
4. Returns the extraction result

Usage:
    CALL PROCESS_RECAP('Done: we bought 250 kb Murban, FOB Fujairah...');

================================================================================
*/

USE DATABASE CRACK_MARGIN_SENTINEL;
USE SCHEMA CURATED;

-- Create sequences for ID generation (must exist before the functions below)
CREATE SEQUENCE IF NOT EXISTS SEQ_RECAP_ID START = 3000;
CREATE SEQUENCE IF NOT EXISTS SEQ_EXTRACTED_ID START = 1000;

-- ============================================================================
-- HELPER FUNCTION: Generate unique IDs
-- ============================================================================

CREATE OR REPLACE FUNCTION GENERATE_RECAP_ID()
RETURNS VARCHAR
AS
$$
    'RC-' || TO_VARCHAR(SEQ_RECAP_ID.NEXTVAL)
$$;

CREATE OR REPLACE FUNCTION GENERATE_EXTRACTED_ID()
RETURNS VARCHAR
AS
$$
    'EX-' || TO_VARCHAR(SEQ_EXTRACTED_ID.NEXTVAL)
$$;

-- ============================================================================
-- PROCESS_RECAP: Main procedure to extract deals from recap text
-- ============================================================================

CREATE OR REPLACE PROCEDURE PROCESS_RECAP(
    P_RAW_TEXT VARCHAR,
    P_SENDER VARCHAR DEFAULT NULL
)
RETURNS VARIANT
LANGUAGE SQL
AS
$$
DECLARE
    v_recap_id VARCHAR;
    v_extracted_id VARCHAR;
    v_json_str VARCHAR;
    v_json_clean VARCHAR;
    v_confidence FLOAT;
    v_missing_fields ARRAY;
    v_book_id VARCHAR;
BEGIN
    -- Generate IDs (sequences must be read via SELECT ... INTO, not in an assignment)
    SELECT 'RC-' || TO_VARCHAR(SEQ_RECAP_ID.NEXTVAL),
           'EX-' || TO_VARCHAR(SEQ_EXTRACTED_ID.NEXTVAL)
      INTO :v_recap_id, :v_extracted_id;

    -- Insert into RECAP_INBOX
    INSERT INTO RAW.TRADE_RECAPS (RECAP_ID, RAW_TEXT, RECEIVED_TS, SENDER, STATUS)
    VALUES (:v_recap_id, :P_RAW_TEXT, CURRENT_TIMESTAMP(), :P_SENDER, 'PROCESSING');

    -- Call the model for extraction (single-string AI_COMPLETE returns the model text)
    SELECT AI_COMPLETE(
        'llama3.3-70b',  -- mistral-large2 is retired (legacy)
        'You are a trade recap extractor for oil trading. Extract deal fields from the recap text and return a JSON object with these fields: grade, commodity_type (CRUDE or PRODUCT), buy_sell (BUY or SELL), volume_bbl (integer), incoterm, port, laycan, delivery_month (YYYY-MM-01 format), price_basis, premium (number), pricing_period, tolerance_pct, counterparty. Use null for missing fields. Return ONLY valid JSON, no explanation.\n\nRecap:\n' || :P_RAW_TEXT,
        {'temperature': 0.1, 'max_tokens': 500}
    ) INTO :v_json_str;

    -- Parse; fall back to the first {...} block if the model added extra text
    SELECT COALESCE(TRY_PARSE_JSON(:v_json_str),
                    TRY_PARSE_JSON(REGEXP_SUBSTR(:v_json_str, '\\{.*\\}', 1, 1, 's')))::VARCHAR
      INTO :v_json_clean;

    IF (v_json_clean IS NOT NULL) THEN
        -- Required fields that are missing; each lowers confidence by 0.1
        SELECT ARRAY_AGG(f.value::VARCHAR)
          INTO :v_missing_fields
          FROM TABLE(FLATTEN(INPUT => ARRAY_CONSTRUCT('grade', 'buy_sell', 'volume_bbl', 'price_basis', 'delivery_month'))) f
         WHERE GET(PARSE_JSON(:v_json_clean), f.value::VARCHAR) IS NULL
            OR IS_NULL_VALUE(GET(PARSE_JSON(:v_json_clean), f.value::VARCHAR))
            OR GET(PARSE_JSON(:v_json_clean), f.value::VARCHAR)::VARCHAR = '';
        v_missing_fields := COALESCE(v_missing_fields, ARRAY_CONSTRUCT());
        v_confidence := 0.85 - 0.1 * ARRAY_SIZE(v_missing_fields);

        -- Determine book from delivery month (Jan-Jun only)
        SELECT DECODE(MONTH(TRY_TO_DATE(PARSE_JSON(:v_json_clean):delivery_month::VARCHAR)),
                      1, 'Jan', 2, 'Feb', 3, 'Mar', 4, 'Apr', 5, 'May', 6, 'Jun')
          INTO :v_book_id;
    ELSE
        v_confidence := 0;
        v_missing_fields := ARRAY_CONSTRUCT('ALL - EXTRACTION FAILED');
    END IF;

    -- Insert into EXTRACTED_DEALS
    INSERT INTO CURATED.EXTRACTED_DEALS (
        EXTRACTED_ID, RECAP_ID, GRADE, COMMODITY_TYPE, BUY_SELL, VOLUME_BBL, DELIVERY_MONTH,
        BOOK_ID, INCOTERM, LOAD_PORT, LAYCAN, PRICE_BASIS, PREMIUM, PRICING_PERIOD,
        TOLERANCE_PCT, COUNTERPARTY, CONFIDENCE_SCORE, MISSING_FIELDS, STATUS, EXTRACTED_TS
    )
    SELECT
        :v_extracted_id, :v_recap_id,
        j:grade::VARCHAR, j:commodity_type::VARCHAR, j:buy_sell::VARCHAR,
        TRY_TO_NUMBER(j:volume_bbl::VARCHAR), TRY_TO_DATE(j:delivery_month::VARCHAR),
        :v_book_id,
        j:incoterm::VARCHAR, j:port::VARCHAR, j:laycan::VARCHAR, j:price_basis::VARCHAR,
        TRY_TO_NUMBER(j:premium::VARCHAR, 18, 4), j:pricing_period::VARCHAR,
        TRY_TO_NUMBER(j:tolerance_pct::VARCHAR, 9, 4), j:counterparty::VARCHAR,
        :v_confidence, :v_missing_fields, 'PENDING', CURRENT_TIMESTAMP()
    FROM (SELECT PARSE_JSON(:v_json_clean) AS j);

    -- Update recap status
    UPDATE RAW.TRADE_RECAPS
       SET STATUS = 'EXTRACTED',
           EXTRACTED_JSON = PARSE_JSON(:v_json_clean),
           PROCESSED_TS = CURRENT_TIMESTAMP()
     WHERE RECAP_ID = :v_recap_id;

    RETURN OBJECT_CONSTRUCT(
        'recap_id', v_recap_id,
        'extracted_id', v_extracted_id,
        'extracted_fields', PARSE_JSON(v_json_clean),
        'confidence', v_confidence,
        'missing_fields', v_missing_fields,
        'book_id', v_book_id,
        'status', IFF(ARRAY_SIZE(v_missing_fields) = 0, 'COMPLETE', 'INCOMPLETE')
    );
END;
$$;

-- ============================================================================
-- TEST THE PROCEDURE
-- ============================================================================

-- Test with a complete recap
-- CALL PROCESS_RECAP('Done: we bought 250 kb Murban, FOB Fujairah, Mar 18-20 laycan, Murban IFAD + 0.85, pricing Mar avg, 1% tol. Cpty ADNOC Trading.');

-- Test with an incomplete recap
-- CALL PROCESS_RECAP('Done Arab Medium FOB Ras Tanura, OSP - 0.20, pricing BL month avg Dubai. Vol and laycan tbc.');



