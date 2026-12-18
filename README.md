# Crack Margin Sentinel - Agentic AI on Snowflake

An AI agent on Snowflake that warns a refinery's trading desk about exposure-limit breaches before they happen, explains why, and proposes hedges for human approval.

## Overview

**Business Context:** A refinery buys crude oil and sells refined products. Its margin is the crack spread - the gap between product prices and crude price. The challenge: physical deals, paper hedges, and prices come from multiple systems, and nobody sees the net crack exposure until end-of-day.

**Solution:** Crack Margin Sentinel provides:
- Near-real-time exposure monitoring via Dynamic Tables
- AI-powered trade recap extraction via fine-tuned LLM
- Agentic chat for analysis, stress testing, and hedge proposals
- Risk policy compliance via Cortex Search
- Human-in-the-loop hedge approval workflow

## Snowflake Features Used

| Feature | Purpose |
|---------|---------|
| **Dynamic Tables** | Real-time exposure calculation from physical deals and hedges |
| **Cortex Training** | Fine-tune small LLM for trade recap extraction |
| **Cortex Analyst** | Natural language queries over trading data |
| **Cortex Search** | Search risk policy documents |
| **Cortex Agent** | Agentic chat with tools for analysis and recommendations |
| **Snowpark ML** | XGBoost models for crack forecast and breach prediction |
| **Model Registry** | Version and deploy ML models |
| **Streamlit** | Interactive trading workbench UI |
| **Tasks & Alerts** | Automated monitoring and notifications |

## Project Structure

```
crack_margin_sentinel/
├── 01_setup/
│   └── 01_database_setup.sql          # Database, schemas, base tables
├── 02_data_generation/
│   ├── 01_commodity_master.py         # Oil grades reference data
│   ├── 02_limits.py                   # Risk limits by book
│   ├── 03_price_curves.py             # 60 days of price history
│   ├── 04_physical_deals.py           # Physical crude/product deals
│   ├── 05_hedge_trades.py             # Futures and swaps
│   ├── 06_trade_recaps.py             # 300 labeled recaps for fine-tuning
│   ├── generate_all_data.py           # Master runner script
│   └── load_all_data.sql              # Load CSVs into Snowflake
├── 03_transformations/
│   ├── 01_supporting_tables.sql       # Views for exposure calculation
│   └── 02_dynamic_tables.sql          # Real-time exposure tables
├── 04_models/
│   ├── 01_crack_mtm_model.py          # Mark-to-market calculation
│   ├── 02_crack_forecast_model.py     # Crack spread prediction
│   ├── 03_breach_risk_model.py        # Breach probability classifier
│   └── 04_fine_tune_recap_extractor.py # LLM fine-tuning
├── 05_procedures/
│   ├── 01_process_recap.sql           # Extract deals from recaps
│   ├── 02_confirm_recap_deal.sql      # Book extracted deals
│   ├── 03_stress_test_crack.sql       # Price shock scenarios
│   └── 04_propose_hedge.sql           # Generate hedge recommendations
├── 06_cortex/
│   ├── 01_semantic_model.yaml         # Cortex Analyst semantic model
│   ├── 02_cortex_search_setup.sql     # Risk policy search index
│   └── 03_cortex_agent_setup.sql      # Agent configuration
├── 07_streamlit/
│   └── main.py                        # Trading workbench UI
├── 08_automation/
│   ├── 01_tasks.sql                   # Scheduled tasks
│   └── 02_alerts.sql                  # Threshold alerts
└── 09_testing/
    ├── test_data_quality.sql          # Data validation
    └── test_demo_flow.sql             # End-to-end test
```

## Quick Start

### Prerequisites
- Snowflake account (AWS ap-southeast-1 or region with Cortex features)
- Python 3.9+ with pandas, numpy
- Snowflake warehouse with appropriate permissions

### Step 1: Generate Synthetic Data
```bash
cd crack_margin_sentinel/02_data_generation
pip install pandas numpy
python generate_all_data.py
```

This creates CSV files in `data/output/`:
- commodity_master.csv (17 grades)
- limits.csv (26 limits)
- price_curves.csv (~1,200 price points)
- physical_deals.csv (~60 deals)
- hedge_trades.csv (~80 trades)
- trade_recaps.csv (300 labeled recaps)

### Step 2: Setup Snowflake Database
```sql
-- Run in Snowflake
!source 01_setup/01_database_setup.sql
```

### Step 3: Load Data
```sql
-- Upload CSVs to stage
PUT file://data/output/*.csv @RAW.DATA_STAGE;

-- Load data
!source 02_data_generation/load_all_data.sql
```

### Step 4: Create Transformations
```sql
!source 03_transformations/01_supporting_tables.sql
!source 03_transformations/02_dynamic_tables.sql
```

### Step 5: Create Procedures
```sql
!source 05_procedures/01_process_recap.sql
!source 05_procedures/02_confirm_recap_deal.sql
!source 05_procedures/03_stress_test_crack.sql
!source 05_procedures/04_propose_hedge.sql
```

### Step 6: Setup Cortex Components
```sql
!source 06_cortex/02_cortex_search_setup.sql
!source 06_cortex/03_cortex_agent_setup.sql
```

### Step 7: Deploy Streamlit App
```sql
-- In Snowsight, create a new Streamlit app
-- Upload 07_streamlit/main.py as the main file
```

### Step 8: Start Automation
```sql
!source 08_automation/01_tasks.sql
!source 08_automation/02_alerts.sql

-- Resume tasks
ALTER TASK MONITOR_EXPOSURE_TASK RESUME;
ALTER TASK SCORE_BREACH_RISK_TASK RESUME;
```

## Demo Scenario

The synthetic data includes a **planted demo scenario**:

1. **Morning state**: March book at ~61% of limit (1.22M bbl)
2. **09:40 deal (PH-2291)**: 1M bbl Arab Light purchased, unhedged
3. **Result**: March book jumps to 87% of limit, triggering early warning
4. **Agent alert**: Notifies trader, explains drivers, calculates breach risk

### Demo Flow (15 minutes)

1. **Set the scene** (1 min): Show dashboard with March at 87%
2. **Fine-tuning demo** (2 min): Paste recap, extract deal, confirm booking
3. **Agent conversation** (4 min):
   - "Why did exposure jump?"
   - "What if Dubai rises $3?"
   - "What should I do?"
4. **Hedge approval** (1 min): Review and approve proposed hedge
5. **Result**: March book drops to ~60%, breach risk reduced

## Key Tables

| Table | Purpose |
|-------|---------|
| `RAW.PHYSICAL_DEALS` | Physical crude and product deals |
| `RAW.HEDGE_TRADES` | Futures and swaps |
| `RAW.PRICE_CURVES` | Daily benchmark prices |
| `RAW.TRADE_RECAPS` | Trade recap text with labels |
| `ANALYTICS.BOOK_EXPOSURE` | Real-time exposure by book (Dynamic Table) |
| `CURATED.EXTRACTED_DEALS` | LLM-extracted deals pending confirmation |
| `CURATED.PROPOSED_HEDGES` | Agent hedge proposals |
| `AGENT.AGENT_AUDIT_LOG` | Full audit trail |

## Agent Tools

The Cortex Agent has four tools:

1. **Query Exposure Data** (Cortex Analyst): Natural language queries over trading data
2. **Run Stress Test**: Price shock scenarios with MTM impact
3. **Propose Hedge**: Generate hedge recommendations
4. **Search Risk Policy** (Cortex Search): Look up policy rules

## Sample Queries

```sql
-- Current exposure by book
SELECT BOOK_ID, ROUND(NET_EXPOSURE_BBL/1e6, 2) AS EXPOSURE_M,
       LIMIT_UTILIZATION_PCT, STATUS
FROM ANALYTICS.BOOK_EXPOSURE ORDER BY LIMIT_UTILIZATION_PCT DESC;

-- Today's deals
SELECT DEAL_ID, BOOK_ID, GRADE, BUY_SELL, VOLUME_BBL, TRADE_TS
FROM RAW.PHYSICAL_DEALS WHERE DATE(TRADE_TS) = CURRENT_DATE();

-- Call the agent
CALL AGENT.CALL_AGENT('Why did March exposure increase?');

-- Run stress test
CALL ANALYTICS.STRESS_TEST_CRACK(3.0);  -- Dubai +$3

-- Propose hedge
CALL CURATED.PROPOSE_HEDGE('Mar', 60);  -- Target 60% of limit
```

## Configuration

Adjust these settings for your environment:

```sql
-- Warehouse (all scripts)
WAREHOUSE = COMPUTE_WH

-- Dynamic Table lag (02_dynamic_tables.sql)
TARGET_LAG = '1 minute'  -- Increase for production

-- Alert email recipients (02_alerts.sql)
-- Configure email integration first
```

## Notes

- **Cortex Training**: Verify availability in your region
- **Demo safety**: Test with sample data before demos
- **Human-in-the-loop**: Agent proposes, human approves - no autonomous trading
- **Data is synthetic**: All counterparties, prices, and deals are fictional

## Support

For issues or questions about this demo, contact your Snowflake account team.
