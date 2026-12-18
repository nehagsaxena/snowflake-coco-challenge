# Crack Margin Sentinel - Change Log

A running log of all changes, decisions, and notes during development.

---

## 2024-12-14

### Session 2: Bug Fixes

#### BOOK_EXPOSURE Dynamic Table Fix
**Issue:** BOOK_EXPOSURE returned no rows.

**Root Cause:** The `crack` CTE filtered V_CRACK_SPREAD with:
```sql
WHERE TENOR_MONTH = DATE_TRUNC('MONTH', CURRENT_DATE())
```
Current date evaluates to 2026-12-01, but price data only has tenors from 2027-01-01 to 2027-12-01. The CROSS JOIN with empty result wiped out all rows.

**Fix Applied:**
1. Modified `crack` CTE to find the nearest available tenor month:
   - First tries: MIN(TENOR_MONTH) >= current date
   - Fallback: MAX(TENOR_MONTH) if no future tenors exist
2. Changed CROSS JOIN to LEFT JOIN for safety
3. Added COALESCE for CRACK_SPREAD_321 to handle NULL gracefully

**File:** `03_transformations/02_dynamic_tables.sql` (lines 201-266)

---

### Session 1: Initial Build

#### 14:00 - Project Initialization
- Created project structure with 9 main folders
- Target: AWS ap-southeast-1 region
- Frontend: Streamlit (primary), potential Container Services later
- ML: Snowpark ML with XGBoost

#### 14:10 - Database Setup
- Created `01_database_setup.sql`
- 5 schemas: RAW, CURATED, ANALYTICS, ML, AGENT
- 7 base tables defined
- Stages for data and policy docs

#### 14:20 - Data Generation Scripts Created
- `01_commodity_master.py` - 17 oil grades
- `02_limits.py` - Risk limits by book
- `03_price_curves.py` - Price history
- `04_physical_deals.py` - Physical trades with demo scenario
- `05_hedge_trades.py` - Futures/swaps
- `06_trade_recaps.py` - LLM training data

#### 14:30 - Data Volume Expansion
**User Request:** Increase data volume for demo impressiveness

**Changes Made:**
- `price_curves.py`:
  - Extended from 60 to 180 days
  - Added 3 more benchmarks (WTI, Jet, Naphtha)
  - Added intraday snapshots (4 per day for recent 30 days)
  - Result: 18,432 records (up from ~1,200)

- `physical_deals.py`:
  - Extended history from 30 to 90 days
  - Added 250 extra historical deals
  - Result: 304 records (up from ~60)

- `hedge_trades.py`:
  - Added 450 extra historical trades
  - Result: 480 records (up from ~80)

- `trade_recaps.py`:
  - Increased from 300 to 1,000 recaps
  - 800 train / 200 eval split
  - Added more sender variety
  - Result: 1,000 records

#### 14:37 - Data Generation Complete
All CSV files generated successfully:
```
commodity_master.csv:    17 records (1.1 KB)
limits.csv:              28 records (2.7 KB)
price_curves.csv:    18,432 records (1.5 MB)
physical_deals.csv:     304 records (50 KB)
hedge_trades.csv:       480 records (50 KB)
trade_recaps.csv:     1,000 records (552 KB)
```

#### 14:40 - Checkpoint Created
- User requested checkpoint before Snowflake deployment
- Created CHECKPOINT.md and CHANGELOG.md

---

## Pending Items / TODOs

### For Next Session
- [ ] Verify data loaded correctly in Snowflake
- [ ] Test Dynamic Tables refresh
- [ ] Test stored procedures
- [ ] Validate demo scenario (March at 87%)

### Known Issues / Considerations
1. **Cortex Training**: Verify availability in ap-southeast-1
2. **Semantic Model**: May need adjustments based on actual table structure
3. **Agent Tools**: PROCESS_RECAP uses mistral-large2; may need to switch based on region availability

### Future Enhancements
- [ ] Add ML model training scripts (04_models/)
- [ ] Add unit tests (09_testing/)
- [ ] Create demo reset script
- [ ] Add backup recordings for demo safety

---

## Decision Log

| Date | Decision | Rationale |
|------|----------|-----------|
| 2024-12-14 | Use Streamlit over HTML | Native Snowflake integration, easier deployment |
| 2024-12-14 | 180 days price history | More realistic for ML model training |
| 2024-12-14 | 1000 recaps for training | Better fine-tuning performance |
| 2024-12-14 | 1-minute Dynamic Table lag | Demo responsiveness over production efficiency |

---

## Quick Reference

### Warehouse
```sql
WAREHOUSE = COMPUTE_WH  -- Adjust as needed
```

### Key Demo Data Points
- **PH-2291**: 1M bbl Arab Light, March book, 09:40
- **PH-2288**: 480k bbl Gasoil, March book, 08:55
- **March target**: 87% of 2M bbl limit

### File Locations
```
Project: D:\Arsalan\Coco Challenge\crack_margin_sentinel\
Data:    D:\Arsalan\Coco Challenge\crack_margin_sentinel\data\output\
```

---

## Session Notes

### Questions for User
- [ ] Confirm warehouse name in Snowflake
- [ ] Confirm any specific counterparty names to use/avoid
- [ ] Any specific price ranges to target for demo?

### Blockers
- None currently

---

*Add new entries at the top of each section*
