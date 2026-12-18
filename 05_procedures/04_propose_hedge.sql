/*
================================================================================
CRACK MARGIN SENTINEL - PROPOSE HEDGE PROCEDURE
================================================================================
Proposes a hedge to bring a book's exposure back within limits.

This procedure:
1. Calculates the hedge volume needed
2. Splits between crude and product hedges
3. Estimates execution cost
4. Creates a proposal in PROPOSED_HEDGES
5. Returns the proposal for trader approval

Usage:
    CALL PROPOSE_HEDGE('Mar', 60);  -- Bring March to 60% of limit

================================================================================
*/

USE DATABASE CRACK_MARGIN_SENTINEL;
USE SCHEMA CURATED;

-- Create sequence for hedge IDs
CREATE SEQUENCE IF NOT EXISTS SEQ_HEDGE_ID START = 500;

-- ============================================================================
-- PROPOSE_HEDGE: Generate hedge recommendation
-- ============================================================================

CREATE OR REPLACE PROCEDURE PROPOSE_HEDGE(
    P_BOOK_ID VARCHAR,
    P_TARGET_UTILIZATION_PCT FLOAT DEFAULT 60  -- Target 60% of limit
)
RETURNS VARIANT
LANGUAGE SQL
AS
$$
DECLARE
    v_hedge_id VARCHAR;
    v_current_exposure FLOAT;
    v_current_utilization FLOAT;
    v_exposure_limit FLOAT;
    v_target_exposure FLOAT;
    v_hedge_needed FLOAT;
    v_dubai_volume FLOAT;
    v_gasoil_volume FLOAT;
    v_estimated_cost FLOAT;
    v_instruments VARIANT;
    v_rationale VARCHAR;
    v_policy_ref VARCHAR;
    v_result VARIANT;
BEGIN
    -- Get current exposure
    SELECT
        NET_EXPOSURE_BBL,
        LIMIT_UTILIZATION_PCT,
        EXPOSURE_LIMIT_BBL
    INTO
        :v_current_exposure,
        :v_current_utilization,
        :v_exposure_limit
    FROM ANALYTICS.BOOK_EXPOSURE
    WHERE BOOK_ID = :P_BOOK_ID;

    -- Check if hedge is needed
    IF (v_current_utilization <= P_TARGET_UTILIZATION_PCT) THEN
        RETURN OBJECT_CONSTRUCT(
            'success', FALSE,
            'book_id', P_BOOK_ID,
            'current_utilization_pct', v_current_utilization,
            'target_utilization_pct', P_TARGET_UTILIZATION_PCT,
            'message', 'No hedge needed. Current utilization (' ||
                      ROUND(v_current_utilization, 1) || '%) is already at or below target (' ||
                      P_TARGET_UTILIZATION_PCT || '%).'
        );
    END IF;

    -- Calculate target exposure and hedge needed
    v_target_exposure := v_exposure_limit * P_TARGET_UTILIZATION_PCT / 100;
    v_hedge_needed := v_current_exposure - v_target_exposure;

    -- Split hedge: 60% crude (Dubai swap), 40% product (gasoil swap)
    v_dubai_volume := ROUND(v_hedge_needed * 0.6 / 10000, 0) * 10000;  -- Round to 10k
    v_gasoil_volume := ROUND(v_hedge_needed * 0.4 / 10000, 0) * 10000;

    -- Estimate execution cost (spread cost)
    -- Assume $0.05/bbl spread for swaps
    v_estimated_cost := (v_dubai_volume + v_gasoil_volume) * 0.05;

    -- Generate hedge ID
    v_hedge_id := 'HT-' || TO_VARCHAR(SEQ_HEDGE_ID.NEXTVAL);

    -- Build instruments array
    v_instruments := ARRAY_CONSTRUCT(
        OBJECT_CONSTRUCT(
            'benchmark', 'DUBAI',
            'instrument_type', 'SWAP',
            'buy_sell', 'SELL',  -- Sell Dubai swap to hedge long crude
            'volume_bbl', v_dubai_volume,
            'tenor_month', DATE_TRUNC('MONTH', CURRENT_DATE())
        ),
        OBJECT_CONSTRUCT(
            'benchmark', 'GASOIL',
            'instrument_type', 'SWAP',
            'buy_sell', 'BUY',  -- Buy gasoil swap to lock in product side
            'volume_bbl', v_gasoil_volume,
            'tenor_month', DATE_TRUNC('MONTH', CURRENT_DATE())
        )
    );

    -- Build rationale
    v_rationale := 'To bring the ' || P_BOOK_ID || ' book from ' ||
                   ROUND(v_current_utilization, 1) || '% to ' ||
                   P_TARGET_UTILIZATION_PCT || '% of limit, hedge approximately ' ||
                   ROUND(v_hedge_needed / 1000000, 2) || 'M bbl. ' ||
                   'Recommended split: ' ||
                   ROUND(v_dubai_volume / 1000, 0) || ' kb Dubai swap (SELL) + ' ||
                   ROUND(v_gasoil_volume / 1000, 0) || ' kb gasoil swap (BUY).';

    -- Policy reference
    v_policy_ref := CASE
        WHEN v_current_utilization >= 90 THEN 'Policy 4.2: Above 90%, Head of Risk sign-off required.'
        WHEN v_current_utilization >= 85 THEN 'Policy 4.2: Above 85%, desk head approval sufficient.'
        ELSE 'Standard hedge within normal operating limits.'
    END;

    -- Insert into PROPOSED_HEDGES
    INSERT INTO CURATED.PROPOSED_HEDGES (
        HEDGE_ID,
        BOOK_ID,
        PROPOSAL_TYPE,
        INSTRUMENTS,
        TOTAL_VOLUME_BBL,
        TARGET_UTILIZATION_PCT,
        ESTIMATED_COST_USD,
        RATIONALE,
        POLICY_REFERENCE,
        STATUS,
        PROPOSED_TS
    ) VALUES (
        :v_hedge_id,
        :P_BOOK_ID,
        IFF(:v_current_utilization >= 85, 'LIMIT_BREACH', 'OPTIMIZATION'),
        :v_instruments,
        :v_dubai_volume + :v_gasoil_volume,
        :P_TARGET_UTILIZATION_PCT,
        :v_estimated_cost,
        :v_rationale,
        :v_policy_ref,
        'PROPOSED',
        CURRENT_TIMESTAMP()
    );

    -- Log to audit
    INSERT INTO AGENT.AGENT_AUDIT_LOG (
        LOG_ID,
        ACTION_TYPE,
        TOOLS_CALLED,
        RESPONSE_SUMMARY,
        DATA_SOURCES,
        STATUS,
        ACTION_TS
    ) VALUES (
        UUID_STRING(),
        'HEDGE_PROPOSAL',
        ARRAY_CONSTRUCT('PROPOSE_HEDGE'),
        'Agent proposed ' || :v_hedge_id || ' (' ||
            ROUND((:v_dubai_volume + :v_gasoil_volume) / 1000000, 2) ||
            'M bbl) to bring ' || :P_BOOK_ID || ' book to ' ||
            :P_TARGET_UTILIZATION_PCT || '%.',
        ARRAY_CONSTRUCT('BOOK_EXPOSURE', 'PROPOSED_HEDGES'),
        'SUCCESS',
        CURRENT_TIMESTAMP()
    );

    -- Build result
    v_result := OBJECT_CONSTRUCT(
        'success', TRUE,
        'hedge_id', v_hedge_id,
        'book_id', P_BOOK_ID,
        'current_utilization_pct', ROUND(v_current_utilization, 1),
        'target_utilization_pct', P_TARGET_UTILIZATION_PCT,
        'hedge_volume_bbl', v_dubai_volume + v_gasoil_volume,
        'hedge_volume_m_bbl', ROUND((v_dubai_volume + v_gasoil_volume) / 1000000, 2),
        'instruments', v_instruments,
        'estimated_cost_usd', ROUND(v_estimated_cost, 0),
        'estimated_cost_k_usd', ROUND(v_estimated_cost / 1000, 0),
        'rationale', v_rationale,
        'policy_reference', v_policy_ref,
        'approval_required', IFF(v_current_utilization >= 90, 'Head of Risk', 'Desk Head'),
        'status', 'PROPOSED'
    );

    RETURN v_result;
END;
$$;

-- ============================================================================
-- APPROVE_HEDGE: Approve and execute a proposed hedge
-- ============================================================================

CREATE OR REPLACE PROCEDURE APPROVE_HEDGE(
    P_HEDGE_ID VARCHAR,
    P_APPROVED_BY VARCHAR DEFAULT 'TRADER'
)
RETURNS VARIANT
LANGUAGE SQL
AS
$$
DECLARE
    v_book_id VARCHAR;
    v_instruments VARIANT;
    v_total_volume FLOAT;
    v_trade_counter INTEGER;
    v_result VARIANT;
BEGIN
    -- Get the proposal
    SELECT
        BOOK_ID,
        INSTRUMENTS,
        TOTAL_VOLUME_BBL
    INTO
        :v_book_id,
        :v_instruments,
        :v_total_volume
    FROM CURATED.PROPOSED_HEDGES
    WHERE HEDGE_ID = :P_HEDGE_ID
      AND STATUS = 'PROPOSED';

    IF (v_book_id IS NULL) THEN
        RETURN OBJECT_CONSTRUCT(
            'success', FALSE,
            'error', 'Hedge proposal not found or already processed',
            'hedge_id', P_HEDGE_ID
        );
    END IF;

    -- Insert hedge trades
    v_trade_counter := 0;
    FOR i IN 0 TO ARRAY_SIZE(v_instruments) - 1 DO
        LET instr VARIANT := v_instruments[i];
        v_trade_counter := v_trade_counter + 1;

        INSERT INTO RAW.HEDGE_TRADES (
            TRADE_ID,
            BOOK_ID,
            INSTRUMENT_TYPE,
            BENCHMARK,
            TENOR_MONTH,
            BUY_SELL,
            VOLUME_BBL,
            TRADE_PRICE,
            TRADE_TS,
            BROKER,
            EXCHANGE,
            CLEARING_STATUS,
            SOURCE
        )
        SELECT
            :P_HEDGE_ID || '-' || :v_trade_counter,
            :v_book_id,
            instr:instrument_type::VARCHAR,
            instr:benchmark::VARCHAR,
            instr:tenor_month::DATE,
            instr:buy_sell::VARCHAR,
            instr:volume_bbl::NUMBER,
            p.PRICE,  -- Use current market price
            CURRENT_TIMESTAMP(),
            'AGENT_PROPOSED',
            'ICE',
            'PENDING',
            'Agent ' || :P_HEDGE_ID
        FROM ANALYTICS.V_LATEST_PRICES p
        WHERE p.BENCHMARK = instr:benchmark::VARCHAR
          AND p.TENOR_MONTH = instr:tenor_month::DATE;
    END FOR;

    -- Update proposal status
    UPDATE CURATED.PROPOSED_HEDGES
    SET STATUS = 'APPROVED',
        DECIDED_TS = CURRENT_TIMESTAMP(),
        DECIDED_BY = :P_APPROVED_BY
    WHERE HEDGE_ID = :P_HEDGE_ID;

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
        'HEDGE_APPROVED',
        'Trader approved ' || :P_HEDGE_ID || '; ticket written to HEDGE_TRADES and risk notified.',
        ARRAY_CONSTRUCT('PROPOSED_HEDGES', 'HEDGE_TRADES'),
        'SUCCESS',
        CURRENT_TIMESTAMP()
    );

    -- Build result
    v_result := OBJECT_CONSTRUCT(
        'success', TRUE,
        'hedge_id', P_HEDGE_ID,
        'book_id', v_book_id,
        'approved_by', P_APPROVED_BY,
        'trades_created', v_trade_counter,
        'message', 'Ticket ' || P_HEDGE_ID || ' drafted and sent to risk. ' ||
                  'The ' || v_book_id || ' book exposure will be updated when Dynamic Tables refresh.'
    );

    RETURN v_result;
END;
$$;

-- ============================================================================
-- REJECT_HEDGE: Reject a proposed hedge
-- ============================================================================

CREATE OR REPLACE PROCEDURE REJECT_HEDGE(
    P_HEDGE_ID VARCHAR,
    P_REJECTED_BY VARCHAR DEFAULT 'TRADER',
    P_REASON VARCHAR DEFAULT NULL
)
RETURNS VARIANT
LANGUAGE SQL
AS
$$
BEGIN
    UPDATE CURATED.PROPOSED_HEDGES
    SET STATUS = 'REJECTED',
        DECIDED_TS = CURRENT_TIMESTAMP(),
        DECIDED_BY = :P_REJECTED_BY,
        EXECUTION_NOTES = :P_REASON
    WHERE HEDGE_ID = :P_HEDGE_ID
      AND STATUS = 'PROPOSED';

    -- Log to audit
    INSERT INTO AGENT.AGENT_AUDIT_LOG (
        LOG_ID,
        ACTION_TYPE,
        RESPONSE_SUMMARY,
        STATUS,
        ACTION_TS
    ) VALUES (
        UUID_STRING(),
        'HEDGE_REJECTED',
        'Trader declined ' || :P_HEDGE_ID || IFF(:P_REASON IS NOT NULL, ': ' || :P_REASON, '.'),
        'SUCCESS',
        CURRENT_TIMESTAMP()
    );

    RETURN OBJECT_CONSTRUCT(
        'success', TRUE,
        'hedge_id', P_HEDGE_ID,
        'status', 'REJECTED',
        'message', 'Declined. The proposal is kept in the audit log.'
    );
END;
$$;

SELECT 'PROPOSE_HEDGE procedures created successfully!' AS STATUS;
