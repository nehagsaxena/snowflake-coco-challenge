/*
================================================================================
CRACK MARGIN SENTINEL - CORTEX SEARCH SETUP
================================================================================
Sets up Cortex Search for querying risk policy documents.

This enables the agent to answer questions like:
- "What does the risk policy say about limit breaches?"
- "What is the escalation procedure for a breach?"
- "What approval is needed above 90%?"

================================================================================
*/

USE DATABASE CRACK_MARGIN_SENTINEL;
USE SCHEMA AGENT;

-- ============================================================================
-- POLICY DOCUMENTS TABLE
-- Store policy content for Cortex Search indexing
-- ============================================================================

CREATE OR REPLACE TABLE RISK_POLICY_DOCS (
    DOC_ID VARCHAR(50) PRIMARY KEY,
    SECTION_NUMBER VARCHAR(20),
    SECTION_TITLE VARCHAR(200),
    CONTENT VARCHAR(10000),
    DOCUMENT_NAME VARCHAR(200),
    VERSION VARCHAR(20),
    EFFECTIVE_DATE DATE,
    CREATED_AT TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ============================================================================
-- INSERT SAMPLE POLICY DOCUMENTS
-- These are the risk policies the agent can search
-- ============================================================================

INSERT INTO RISK_POLICY_DOCS (DOC_ID, SECTION_NUMBER, SECTION_TITLE, CONTENT, DOCUMENT_NAME, VERSION, EFFECTIVE_DATE)
VALUES
-- Section 1: Overview
('POL-001', '1.0', 'Risk Management Framework Overview',
'This policy establishes the risk management framework for Commercial & Supply trading activities. It applies to all physical and paper trading in crude oil and refined products. The framework is designed to protect the company''s margin while enabling effective commercial operations.',
'Trading Risk Policy', '2.3', '2027-01-01'),

-- Section 2: Exposure Limits
('POL-002', '2.0', 'Exposure Limits',
'Exposure limits are set to control the maximum net crack spread exposure by delivery month (book). The standard exposure limit is 2,000,000 barrels (2M bbl) per book. Net exposure is calculated as the sum of physical crude purchases minus physical crude sales, plus product sales (at crack factor weighting), minus product purchases.',
'Trading Risk Policy', '2.3', '2027-01-01'),

('POL-003', '2.1', 'Limit Calculation Methodology',
'Net crack exposure is calculated using the following formula: Physical crude long - Physical crude short + (Product short x crack factor) - (Product long x crack factor). Crack factors: Gasoline = 0.667, Gasoil/Distillate = 0.333. This reflects the 3-2-1 crack spread where 3 barrels of crude produce approximately 2 barrels of gasoline and 1 barrel of distillate.',
'Trading Risk Policy', '2.3', '2027-01-01'),

-- Section 3: Early Warning
('POL-004', '3.0', 'Early Warning Thresholds',
'An early warning alert is triggered when any book reaches 85% of its exposure limit. At this level, the desk head is automatically notified and must review the position. No immediate action is required, but the trading desk should consider reducing exposure or increasing hedges.',
'Trading Risk Policy', '2.3', '2027-01-01'),

-- Section 4: Breach Procedures (KEY SECTION)
('POL-005', '4.0', 'Limit Breach Procedures',
'A limit breach occurs when net exposure exceeds 100% of the allocated limit. Breaches must be cured within one trading day. All breaches are reported to the Risk Committee. Intentional breaches require pre-approval from the Head of Risk.',
'Trading Risk Policy', '2.3', '2027-01-01'),

('POL-006', '4.1', 'Escalation Matrix',
'Escalation requirements based on utilization level:
- 85-89%: Notify desk head, review position, no approval required
- 90-99%: Desk head must approve any new risk-adding trades, notify Head of Risk
- 100%+: Immediate escalation to Head of Risk, no new risk-adding trades without sign-off
- Cure required within one trading day of breach discovery',
'Trading Risk Policy', '2.3', '2027-01-01'),

('POL-007', '4.2', 'Approval Requirements',
'Approval matrix for new trades when near limit:
- Below 85%: Normal trading authority, desk head approval
- 85-90%: Desk head approval for risk-increasing trades
- Above 90%: Head of Risk sign-off required for ANY new physical or paper position that increases net exposure
- Breach status: No new risk without CEO approval; focus on cure trades only',
'Trading Risk Policy', '2.3', '2027-01-01'),

-- Section 5: Hedging
('POL-008', '5.0', 'Hedging Policy',
'The trading desk should maintain a hedge ratio of at least 60% on all books. Hedge ratio is calculated as: |Hedge exposure| / |Physical exposure| x 100. Acceptable hedge instruments include ICE Brent futures, Dubai swaps, Singapore gasoil swaps, and RBOB gasoline futures.',
'Trading Risk Policy', '2.3', '2027-01-01'),

('POL-009', '5.1', 'Hedge Execution Guidelines',
'Hedges should be executed through approved brokers and cleared through recognized clearing houses. Preferred execution venues: ICE, CME/NYMEX, SGX. All hedge trades must be recorded in the trading system within 2 hours of execution. Hedge trades proposed by the AI agent require trader approval before execution.',
'Trading Risk Policy', '2.3', '2027-01-01'),

-- Section 6: MTM and VaR
('POL-010', '6.0', 'Mark-to-Market Limits',
'Daily MTM loss limits are set at $5,000,000 (5M USD) per book and $20,000,000 (20M USD) globally. MTM is calculated using end-of-day settlement prices from the designated price sources. Any single-day loss exceeding these limits must be reported to the CFO.',
'Trading Risk Policy', '2.3', '2027-01-01'),

('POL-011', '6.1', 'Value at Risk',
'Daily VaR limits are set at $2,000,000 (2M USD) per book using a 95% confidence interval, 1-day horizon. VaR is calculated using historical simulation with 500 trading days of history. VaR breaches trigger a review of portfolio risk and potential position reduction.',
'Trading Risk Policy', '2.3', '2027-01-01'),

-- Section 7: AI Agent
('POL-012', '7.0', 'AI Agent Authorization',
'The Crack Margin Sentinel AI agent is authorized to monitor exposure, generate alerts, propose hedges, and answer questions about risk. The agent is NOT authorized to execute any trades automatically. All hedge proposals generated by the agent must be approved by an authorized trader before execution.',
'Trading Risk Policy', '2.3', '2027-01-01'),

('POL-013', '7.1', 'Agent Audit Requirements',
'All agent actions must be logged to the AGENT_AUDIT_LOG table. Logs must include: timestamp, action type, user query, tools called, response summary, and data sources accessed. Audit logs are retained for 7 years and are subject to compliance review.',
'Trading Risk Policy', '2.3', '2027-01-01'),

-- Section 8: Counterparty Risk
('POL-014', '8.0', 'Counterparty Credit Limits',
'Each trading counterparty has an assigned credit limit in barrels of open exposure. Credit exposure is the sum of all open physical deals with the counterparty. Standard limits range from 1M to 8M barrels depending on credit rating. Gulf Petro Trading has a reduced limit of 1M barrels due to credit concerns.',
'Trading Risk Policy', '2.3', '2027-01-01');

-- ============================================================================
-- CREATE CORTEX SEARCH SERVICE
-- ============================================================================

-- Note: Cortex Search syntax may vary by region and version
-- This is the general approach

CREATE OR REPLACE CORTEX SEARCH SERVICE RISK_POLICY_SEARCH
  ON CONTENT
  ATTRIBUTES SECTION_NUMBER, SECTION_TITLE, DOCUMENT_NAME
  WAREHOUSE = COMPUTE_WH
  TARGET_LAG = '1 hour'
  AS (
    SELECT
        DOC_ID,
        SECTION_NUMBER,
        SECTION_TITLE,
        CONTENT,
        DOCUMENT_NAME,
        VERSION,
        EFFECTIVE_DATE
    FROM AGENT.RISK_POLICY_DOCS
);

-- ============================================================================
-- HELPER FUNCTION: Search policy documents
-- ============================================================================

CREATE OR REPLACE FUNCTION SEARCH_RISK_POLICY(
    P_QUERY VARCHAR,
    P_LIMIT INTEGER DEFAULT 3
)
RETURNS TABLE (
    SECTION_NUMBER VARCHAR,
    SECTION_TITLE VARCHAR,
    CONTENT VARCHAR,
    RELEVANCE_SCORE FLOAT
)
AS
$$
    SELECT
        SECTION_NUMBER,
        SECTION_TITLE,
        CONTENT,
        0.9 AS RELEVANCE_SCORE  -- Placeholder
    FROM AGENT.RISK_POLICY_DOCS
    WHERE LOWER(CONTENT) LIKE '%' || LOWER(P_QUERY) || '%'
       OR LOWER(SECTION_TITLE) LIKE '%' || LOWER(P_QUERY) || '%'
    LIMIT P_LIMIT
$$;

-- ============================================================================
-- TEST QUERIES
-- ============================================================================

-- Search for breach procedures
SELECT * FROM TABLE(SEARCH_RISK_POLICY('breach'));

-- Search for approval requirements
SELECT * FROM TABLE(SEARCH_RISK_POLICY('approval'));

-- Search for escalation
SELECT * FROM TABLE(SEARCH_RISK_POLICY('escalation'));

-- View all policy sections
SELECT SECTION_NUMBER, SECTION_TITLE, LEFT(CONTENT, 100) || '...' AS PREVIEW
FROM AGENT.RISK_POLICY_DOCS
ORDER BY SECTION_NUMBER;

SELECT 'Cortex Search setup complete!' AS STATUS;
