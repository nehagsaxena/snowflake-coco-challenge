# Crack Margin Sentinel - Project Checkpoint

**Last Updated:** 2024-12-14 14:40 UTC
**Status:** Phase 1 Complete - Data Generation Done

---

## Progress Summary

### ✅ COMPLETED

#### Phase 1: Project Setup & Data Generation
| Task | Status | Files |
|------|--------|-------|
| Project structure created | ✅ Done | 9 folders created |
| Database setup SQL | ✅ Done | `01_setup/01_database_setup.sql` |
| Commodity master data | ✅ Done | 17 records |
| Limits data | ✅ Done | 28 records |
| Price curves data | ✅ Done | 18,432 records |
| Physical deals data | ✅ Done | 304 records |
| Hedge trades data | ✅ Done | 480 records |
| Trade recaps data | ✅ Done | 1,000 records (800 train / 200 eval) |

#### Phase 2: Transformations (Scripts Ready)
| Task | Status | Files |
|------|--------|-------|
| Supporting views | ✅ Script Ready | `03_transformations/01_supporting_tables.sql` |
| Dynamic Tables | ✅ Script Ready | `03_transformations/02_dynamic_tables.sql` |

#### Phase 3: Stored Procedures (Scripts Ready)
| Task | Status | Files |
|------|--------|-------|
| PROCESS_RECAP | ✅ Script Ready | `05_procedures/01_process_recap.sql` |
| CONFIRM_RECAP_DEAL | ✅ Script Ready | `05_procedures/02_confirm_recap_deal.sql` |
| STRESS_TEST_CRACK | ✅ Script Ready | `05_procedures/03_stress_test_crack.sql` |
| PROPOSE_HEDGE | ✅ Script Ready | `05_procedures/04_propose_hedge.sql` |

#### Phase 4: Cortex Components (Scripts Ready)
| Task | Status | Files |
|------|--------|-------|
| Semantic Model YAML | ✅ Script Ready | `06_cortex/01_semantic_model.yaml` |
| Cortex Search setup | ✅ Script Ready | `06_cortex/02_cortex_search_setup.sql` |
| Cortex Agent config | ✅ Script Ready | `06_cortex/03_cortex_agent_setup.sql` |

#### Phase 5: Streamlit App (Script Ready)
| Task | Status | Files |
|------|--------|-------|
| Main app | ✅ Script Ready | `07_streamlit/main.py` |

#### Phase 6: Automation (Scripts Ready)
| Task | Status | Files |
|------|--------|-------|
| Tasks | ✅ Script Ready | `08_automation/01_tasks.sql` |
| Alerts | ✅ Script Ready | `08_automation/02_alerts.sql` |

---

### 🔄 IN PROGRESS - User Action Required

#### Snowflake Deployment
| Task | Status | Action Required |
|------|--------|-----------------|
| Run database setup | ⏳ Pending | Execute `01_setup/01_database_setup.sql` |
| Upload CSV files to stage | ⏳ Pending | `PUT file://.../*.csv @RAW.DATA_STAGE` |
| Load data into tables | ⏳ Pending | Execute `02_data_generation/load_all_data.sql` |
| Create transformations | ⏳ Pending | Execute `03_transformations/*.sql` |
| Create procedures | ⏳ Pending | Execute `05_procedures/*.sql` |
| Setup Cortex | ⏳ Pending | Execute `06_cortex/*.sql` |
| Deploy Streamlit | ⏳ Pending | Create Streamlit app in Snowsight |
| Setup automation | ⏳ Pending | Execute `08_automation/*.sql` |

---

### ⏸️ NOT STARTED

#### Phase 7: ML Models
| Task | Status | Notes |
|------|--------|-------|
| CRACK_MTM_MODEL | ⏸️ Not Started | Python model for MTM calculation |
| CRACK_FORECAST_MODEL | ⏸️ Not Started | XGBoost regression |
| BREACH_RISK_MODEL | ⏸️ Not Started | XGBoost classifier |
| RECAP_EXTRACTOR fine-tuning | ⏸️ Not Started | Cortex Training |

#### Phase 8: Testing & Demo Prep
| Task | Status | Notes |
|------|--------|-------|
| Data quality tests | ⏸️ Not Started | |
| End-to-end flow test | ⏸️ Not Started | |
| Demo rehearsal | ⏸️ Not Started | |

---

## Generated Data Files

Location: `crack_margin_sentinel/data/output/`

| File | Records | Size | Description |
|------|---------|------|-------------|
| commodity_master.csv | 17 | 1.1 KB | Oil grades reference |
| limits.csv | 28 | 2.7 KB | Risk limits |
| price_curves.csv | 18,432 | 1.5 MB | 180 days price history |
| physical_deals.csv | 304 | 50 KB | Physical trades |
| hedge_trades.csv | 480 | 50 KB | Paper hedges |
| trade_recaps.csv | 1,000 | 552 KB | LLM training data |

**Total: ~20,261 records**

---

## Demo Scenario Verification

The planted demo scenario is preserved:
- **PH-2291**: 1M bbl Arab Light purchased at 09:40 (unhedged)
- **PH-2288**: 480k bbl Gasoil 10ppm sold at 08:55 (partial offset)
- **Result**: March book should show ~87% utilization after data load

---

## Execution Order for Snowflake

```
1. 01_setup/01_database_setup.sql
2. Upload CSVs: PUT file://data/output/*.csv @RAW.DATA_STAGE
3. 02_data_generation/load_all_data.sql
4. 03_transformations/01_supporting_tables.sql
5. 03_transformations/02_dynamic_tables.sql
6. 05_procedures/01_process_recap.sql
7. 05_procedures/02_confirm_recap_deal.sql
8. 05_procedures/03_stress_test_crack.sql
9. 05_procedures/04_propose_hedge.sql
10. 06_cortex/02_cortex_search_setup.sql
11. 06_cortex/03_cortex_agent_setup.sql
12. Deploy 07_streamlit/main.py as Streamlit app
13. 08_automation/01_tasks.sql
14. 08_automation/02_alerts.sql
```

---

## Notes

- Target environment: AWS ap-southeast-1
- Verify Cortex Training availability in your region
- Dynamic Tables use 1-minute lag for demo responsiveness
- All procedures are created but not yet tested in Snowflake
