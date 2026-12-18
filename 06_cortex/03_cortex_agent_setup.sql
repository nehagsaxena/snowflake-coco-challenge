/*
================================================================================
CRACK MARGIN SENTINEL - CORTEX AGENT SETUP
================================================================================
Configures the Cortex Agent with tools for:
1. Querying exposure data (Cortex Analyst)
2. Running stress tests
3. Proposing hedges
4. Searching risk policy documents (Cortex Search)

The agent helps traders understand their crack spread exposure, explain movements,
run what-if scenarios, and propose hedges according to risk policy.

================================================================================
*/

USE DATABASE CRACK_MARGIN_SENTINEL;
USE SCHEMA AGENT;

-- ============================================================================
-- AGENT CONFIGURATION TABLE
-- ============================================================================

CREATE OR REPLACE TABLE AGENT_CONFIG (
    CONFIG_KEY VARCHAR(100) PRIMARY KEY,
    CONFIG_VALUE VARIANT,
    DESCRIPTION VARCHAR(500),
    UPDATED_AT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Insert agent configuration
INSERT INTO AGENT_CONFIG (CONFIG_KEY, CONFIG_VALUE, DESCRIPTION)
VALUES
('AGENT_NAME', '"Crack Margin Sentinel"', 'Display name for the agent'),
('AGENT_DESCRIPTION', '"AI assistant for oil trading risk management. Monitors crack spread exposure, explains movements, runs stress tests, and proposes hedges."', 'Agent description'),
('SYSTEM_PROMPT', '"You are Crack Margin Sentinel, an AI assistant for oil trading risk management at a Gulf refinery. You help traders understand their crack spread exposure, explain why exposure changed, run stress test scenarios, and propose hedges according to the risk policy.

Key responsibilities:
1. Monitor net crack exposure by book against limits
2. Explain drivers of exposure changes using physical deals and hedges
3. Run stress tests to show MTM impact of price moves
4. Propose hedges to bring exposure back within limits
5. Answer questions about risk policy and escalation procedures

Always cite policy sections when discussing limits and approvals. Never execute trades automatically - all hedges must be approved by the trader. Be concise and use trading terminology."', 'System prompt for the agent'),
('MAX_TOKENS', '1500', 'Maximum tokens for agent response'),
('TEMPERATURE', '0.3', 'Temperature for response generation'),
('ENABLED_TOOLS', '["analyst", "stress_test", "hedge_proposer", "policy_search"]', 'List of enabled tools');

-- ============================================================================
-- TOOL DEFINITIONS
-- ============================================================================

CREATE OR REPLACE TABLE AGENT_TOOLS (
    TOOL_ID VARCHAR(50) PRIMARY KEY,
    TOOL_NAME VARCHAR(100) NOT NULL,
    TOOL_TYPE VARCHAR(50) NOT NULL,  -- 'CORTEX_ANALYST', 'CORTEX_SEARCH', 'STORED_PROCEDURE', 'SQL_FUNCTION'
    DESCRIPTION VARCHAR(500),
    PARAMETERS VARIANT,
    IMPLEMENTATION VARIANT,
    ENABLED BOOLEAN DEFAULT TRUE,
    CREATED_AT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- Tool 1: Cortex Analyst for data queries
INSERT INTO AGENT_TOOLS (TOOL_ID, TOOL_NAME, TOOL_TYPE, DESCRIPTION, PARAMETERS, IMPLEMENTATION)
VALUES (
    'analyst',
    'Query Exposure Data',
    'CORTEX_ANALYST',
    'Query exposure, deals, hedges, prices, and limits using natural language. Use this to answer questions about current positions, what drove exposure changes, deal details, and limit utilization.',
    PARSE_JSON('{
        "question": {
            "type": "string",
            "description": "Natural language question about trading data"
        }
    }'),
    PARSE_JSON('{
        "semantic_model": "@CRACK_MARGIN_SENTINEL.AGENT.semantic_model.yaml",
        "warehouse": "COMPUTE_WH"
    }')
);

-- Tool 2: Stress Test
INSERT INTO AGENT_TOOLS (TOOL_ID, TOOL_NAME, TOOL_TYPE, DESCRIPTION, PARAMETERS, IMPLEMENTATION)
VALUES (
    'stress_test',
    'Run Stress Test',
    'STORED_PROCEDURE',
    'Run a price shock scenario to see the MTM impact and breach risk. Use when asked "what if Dubai rises $X" or "stress test crude up $Y".',
    PARSE_JSON('{
        "crude_shock": {
            "type": "number",
            "description": "Price change in $/bbl for crude (positive = rise, negative = fall)"
        },
        "product_shock": {
            "type": "number",
            "description": "Optional: Price change for products. Defaults to 30% of crude shock.",
            "optional": true
        },
        "book_id": {
            "type": "string",
            "description": "Optional: Specific book to stress test. Defaults to all books.",
            "optional": true
        }
    }'),
    PARSE_JSON('{
        "procedure": "ANALYTICS.STRESS_TEST_CRACK",
        "call_pattern": "CALL ANALYTICS.STRESS_TEST_CRACK(:crude_shock, :product_shock, :book_id)"
    }')
);

-- Tool 3: Hedge Proposer
INSERT INTO AGENT_TOOLS (TOOL_ID, TOOL_NAME, TOOL_TYPE, DESCRIPTION, PARAMETERS, IMPLEMENTATION)
VALUES (
    'hedge_proposer',
    'Propose Hedge',
    'STORED_PROCEDURE',
    'Generate a hedge recommendation to bring a book back within limits. Use when asked "what should I do", "how do I fix this", or "propose a hedge".',
    PARSE_JSON('{
        "book_id": {
            "type": "string",
            "description": "Book to hedge (e.g., Mar, Apr)"
        },
        "target_utilization": {
            "type": "number",
            "description": "Target utilization percentage. Default is 60%.",
            "optional": true,
            "default": 60
        }
    }'),
    PARSE_JSON('{
        "procedure": "CURATED.PROPOSE_HEDGE",
        "call_pattern": "CALL CURATED.PROPOSE_HEDGE(:book_id, :target_utilization)"
    }')
);

-- Tool 4: Policy Search
INSERT INTO AGENT_TOOLS (TOOL_ID, TOOL_NAME, TOOL_TYPE, DESCRIPTION, PARAMETERS, IMPLEMENTATION)
VALUES (
    'policy_search',
    'Search Risk Policy',
    'CORTEX_SEARCH',
    'Search the risk policy documents for rules, limits, escalation procedures, and approval requirements. Use when asked about policy, rules, what''s allowed, or escalation.',
    PARSE_JSON('{
        "query": {
            "type": "string",
            "description": "Search query for policy documents"
        }
    }'),
    PARSE_JSON('{
        "search_service": "AGENT.RISK_POLICY_SEARCH",
        "columns": ["SECTION_NUMBER", "SECTION_TITLE", "CONTENT"],
        "limit": 3
    }')
);

-- ============================================================================
-- HELPER PROCEDURES FOR AGENT
-- ============================================================================

-- Get current exposure summary (quick lookup for agent)
CREATE OR REPLACE FUNCTION GET_EXPOSURE_SUMMARY()
RETURNS TABLE (
    BOOK_ID VARCHAR,
    EXPOSURE_M_BBL FLOAT,
    UTILIZATION_PCT FLOAT,
    STATUS VARCHAR,
    HEDGE_RATIO_PCT FLOAT,
    MTM_M_USD FLOAT
)
AS
$$
    SELECT
        BOOK_ID,
        ROUND(NET_EXPOSURE_BBL / 1000000, 2) AS EXPOSURE_M_BBL,
        ROUND(LIMIT_UTILIZATION_PCT, 1) AS UTILIZATION_PCT,
        STATUS,
        ROUND(HEDGE_RATIO_PCT, 1) AS HEDGE_RATIO_PCT,
        ROUND(MTM_USD / 1000000, 2) AS MTM_M_USD
    FROM ANALYTICS.BOOK_EXPOSURE
    ORDER BY LIMIT_UTILIZATION_PCT DESC
$$;

-- Get deals that moved exposure today
CREATE OR REPLACE FUNCTION GET_TODAYS_DRIVERS(P_BOOK_ID VARCHAR DEFAULT NULL)
RETURNS TABLE (
    DEAL_ID VARCHAR,
    GRADE VARCHAR,
    BUY_SELL VARCHAR,
    VOLUME_M_BBL FLOAT,
    EXPOSURE_IMPACT_M_BBL FLOAT,
    TRADE_TIME VARCHAR,
    SOURCE VARCHAR
)
AS
$$
    SELECT
        DEAL_ID,
        GRADE,
        BUY_SELL,
        ROUND(VOLUME_BBL / 1000000, 2) AS VOLUME_M_BBL,
        ROUND(
            CASE
                WHEN COMMODITY_TYPE = 'CRUDE' AND BUY_SELL = 'BUY' THEN VOLUME_BBL
                WHEN COMMODITY_TYPE = 'CRUDE' AND BUY_SELL = 'SELL' THEN -VOLUME_BBL
                WHEN COMMODITY_TYPE = 'PRODUCT' AND BUY_SELL = 'SELL' THEN -VOLUME_BBL * 0.5
                WHEN COMMODITY_TYPE = 'PRODUCT' AND BUY_SELL = 'BUY' THEN VOLUME_BBL * 0.5
                ELSE 0
            END / 1000000, 2
        ) AS EXPOSURE_IMPACT_M_BBL,
        TO_CHAR(TRADE_TS, 'HH24:MI') AS TRADE_TIME,
        SOURCE
    FROM RAW.PHYSICAL_DEALS
    WHERE DATE(TRADE_TS) = CURRENT_DATE()
      AND (P_BOOK_ID IS NULL OR BOOK_ID = P_BOOK_ID)
    ORDER BY TRADE_TS DESC
$$;

-- Get current prices
CREATE OR REPLACE FUNCTION GET_CURRENT_PRICES()
RETURNS TABLE (
    BENCHMARK VARCHAR,
    PRICE FLOAT,
    CHANGE FLOAT
)
AS
$$
    SELECT
        BENCHMARK,
        ROUND(PRICE, 2) AS PRICE,
        ROUND(PRICE_CHANGE, 2) AS CHANGE
    FROM ANALYTICS.V_LATEST_PRICES
    WHERE TENOR_MONTH = DATE_TRUNC('MONTH', CURRENT_DATE())
    ORDER BY BENCHMARK
$$;

-- ============================================================================
-- AGENT WRAPPER PROCEDURE
-- Main entry point for the Streamlit app to call the agent
-- ============================================================================

CREATE OR REPLACE PROCEDURE CALL_AGENT(
    P_USER_MESSAGE VARCHAR,
    P_SESSION_ID VARCHAR DEFAULT NULL
)
RETURNS VARIANT
LANGUAGE SQL
AS
$$
DECLARE
    v_session_id VARCHAR;
    v_response VARCHAR;
    v_tools_called VARIANT;
    v_result VARIANT;
BEGIN
    -- Generate session ID if not provided
    v_session_id := COALESCE(P_SESSION_ID, UUID_STRING());

    -- Log the query
    INSERT INTO AGENT.AGENT_AUDIT_LOG (
        LOG_ID,
        SESSION_ID,
        ACTION_TYPE,
        USER_QUERY,
        STATUS,
        ACTION_TS
    ) VALUES (
        UUID_STRING(),
        :v_session_id,
        'QUERY',
        :P_USER_MESSAGE,
        'PROCESSING',
        CURRENT_TIMESTAMP()
    );

    -- Call Cortex Agent (pseudo-code - actual syntax depends on Cortex Agent API)
    -- In practice, this would call SNOWFLAKE.CORTEX.AGENT or similar

    -- For now, we'll use COMPLETE with tool simulation
    SELECT SNOWFLAKE.CORTEX.COMPLETE(
        'mistral-large2',
        ARRAY_CONSTRUCT(
            OBJECT_CONSTRUCT(
                'role', 'system',
                'content', (SELECT CONFIG_VALUE::VARCHAR FROM AGENT_CONFIG WHERE CONFIG_KEY = 'SYSTEM_PROMPT')
            ),
            OBJECT_CONSTRUCT(
                'role', 'user',
                'content', :P_USER_MESSAGE
            )
        ),
        OBJECT_CONSTRUCT(
            'temperature', 0.3,
            'max_tokens', 1500
        )
    ) INTO :v_response;

    -- Update audit log
    UPDATE AGENT.AGENT_AUDIT_LOG
    SET STATUS = 'SUCCESS',
        RESPONSE_SUMMARY = LEFT(:v_response::VARIANT:choices[0]:messages::VARCHAR, 500)
    WHERE SESSION_ID = :v_session_id
      AND STATUS = 'PROCESSING';

    -- Build result
    v_result := OBJECT_CONSTRUCT(
        'session_id', v_session_id,
        'response', v_response::VARIANT:choices[0]:messages::VARCHAR,
        'tools_called', v_tools_called
    );

    RETURN v_result;
END;
$$;

-- ============================================================================
-- VERIFICATION
-- ============================================================================

-- View agent configuration
SELECT * FROM AGENT_CONFIG;

-- View available tools
SELECT TOOL_ID, TOOL_NAME, TOOL_TYPE, ENABLED
FROM AGENT_TOOLS
ORDER BY TOOL_ID;

-- Test helper functions
SELECT * FROM TABLE(GET_EXPOSURE_SUMMARY());
SELECT * FROM TABLE(GET_TODAYS_DRIVERS(NULL));
SELECT * FROM TABLE(GET_CURRENT_PRICES());

SELECT 'Cortex Agent setup complete!' AS STATUS;
