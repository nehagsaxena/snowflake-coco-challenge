"""
================================================================================
CRACK MARGIN SENTINEL - PRICE CURVES DATA GENERATION
================================================================================
Generates 180 days of historical price curves for oil benchmarks.
Includes Brent, Dubai, Gasoline, Gasoil, Murban, and WTI with realistic movements.

The data includes:
- Daily closing prices for each benchmark
- Multiple tenor months (front month + 11 forward months)
- Intraday snapshots (4 per day for recent 30 days)
- Realistic contango/backwardation structures
- Price volatility matching real market behavior

Output: data/output/price_curves.csv (~15,000+ records)
================================================================================
"""

import pandas as pd
import numpy as np
from datetime import datetime, timedelta
from pathlib import Path

# Output directory
OUTPUT_DIR = Path(__file__).parent.parent / "data" / "output"
OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

# Set random seed for reproducibility
np.random.seed(42)

def generate_price_curves():
    """Generate realistic oil price curves for 180 days with intraday data."""

    # Benchmarks with their base prices and characteristics
    benchmarks = {
        "BRENT": {
            "base_price": 82.00,
            "daily_vol": 0.015,
            "contango_slope": 0.15,
            "source": "ICE"
        },
        "DUBAI": {
            "base_price": 78.50,
            "daily_vol": 0.016,
            "contango_slope": 0.12,
            "source": "PLATTS"
        },
        "WTI": {
            "base_price": 76.00,
            "daily_vol": 0.018,
            "contango_slope": 0.18,
            "source": "NYMEX"
        },
        "MURBAN": {
            "base_price": 80.00,
            "daily_vol": 0.014,
            "contango_slope": 0.10,
            "source": "ICE"
        },
        "GASOLINE": {
            "base_price": 95.00,
            "daily_vol": 0.022,
            "contango_slope": -0.20,
            "source": "PLATTS"
        },
        "GASOIL": {
            "base_price": 100.00,
            "daily_vol": 0.018,
            "contango_slope": 0.08,
            "source": "PLATTS"
        },
        "JET": {
            "base_price": 105.00,
            "daily_vol": 0.019,
            "contango_slope": 0.05,
            "source": "PLATTS"
        },
        "NAPHTHA": {
            "base_price": 70.00,
            "daily_vol": 0.025,
            "contango_slope": -0.10,
            "source": "PLATTS"
        }
    }

    # Date range: 180 days ending on demo date
    end_date = datetime(2027, 3, 15)
    start_date = end_date - timedelta(days=180)

    # Generate trading days (exclude weekends)
    all_dates = []
    current = start_date
    while current <= end_date:
        if current.weekday() < 5:
            all_dates.append(current)
        current += timedelta(days=1)

    # Tenor months (front month + 11 forward months for a full year)
    base_month = datetime(2027, 1, 1)
    tenor_months = [base_month + pd.DateOffset(months=i) for i in range(12)]

    all_prices = []

    for benchmark, config in benchmarks.items():
        base = config["base_price"]
        vol = config["daily_vol"]
        slope = config["contango_slope"]
        source = config["source"]

        # Generate correlated random walks for price evolution
        returns = np.random.normal(0, vol, len(all_dates))

        # Add trend component (slight upward bias for crude, mixed for products)
        if benchmark in ["BRENT", "DUBAI", "WTI", "MURBAN"]:
            trend = 0.0002  # Slight upward
        else:
            trend = -0.0001  # Products slightly down

        prices_base = [base]
        for i, ret in enumerate(returns[:-1]):
            mean_rev = -0.03 * (prices_base[-1] - base) / base
            new_price = prices_base[-1] * (1 + ret + mean_rev + trend)
            prices_base.append(max(new_price, base * 0.7))  # Floor at 70% of base

        prices_base = np.array(prices_base)

        # Set demo day scenario: Dubai up $1.20, products up less
        if benchmark == "DUBAI":
            prices_base[-1] = prices_base[-2] + 1.20
        elif benchmark == "BRENT":
            prices_base[-1] = prices_base[-2] + 1.05
        elif benchmark == "WTI":
            prices_base[-1] = prices_base[-2] + 0.95
        elif benchmark == "MURBAN":
            prices_base[-1] = prices_base[-2] + 1.10
        elif benchmark == "GASOLINE":
            prices_base[-1] = prices_base[-2] + 0.30
        elif benchmark == "GASOIL":
            prices_base[-1] = prices_base[-2] + 0.40
        elif benchmark == "JET":
            prices_base[-1] = prices_base[-2] + 0.35
        elif benchmark == "NAPHTHA":
            prices_base[-1] = prices_base[-2] + 0.25

        for date_idx, curve_date in enumerate(all_dates):
            spot_price = prices_base[date_idx]

            # Determine if we should add intraday data (last 30 days)
            days_from_end = (end_date - curve_date).days
            if days_from_end <= 30:
                timestamps = [
                    curve_date.strftime("%Y-%m-%d") + " 09:00:00",
                    curve_date.strftime("%Y-%m-%d") + " 12:00:00",
                    curve_date.strftime("%Y-%m-%d") + " 15:00:00",
                    curve_date.strftime("%Y-%m-%d") + " 16:30:00",
                ]
            else:
                timestamps = [curve_date.strftime("%Y-%m-%d") + " 16:30:00"]

            for ts_idx, timestamp in enumerate(timestamps):
                # Add intraday noise
                intraday_noise = np.random.normal(0, 0.002) * spot_price if len(timestamps) > 1 else 0
                ts_price = spot_price + intraday_noise * (ts_idx - 1.5)

                for tenor_idx, tenor in enumerate(tenor_months):
                    months_forward = tenor_idx
                    forward_premium = slope * months_forward
                    curve_noise = np.random.normal(0, 0.03) * months_forward

                    price = round(ts_price + forward_premium + curve_noise, 4)

                    # Calculate daily change (simplified)
                    price_change = round(np.random.normal(0, vol * spot_price), 4) if date_idx > 0 else 0

                    all_prices.append({
                        "CURVE_ID": f"{benchmark}-{tenor.strftime('%Y%m')}-{curve_date.strftime('%Y%m%d')}-{ts_idx}",
                        "BENCHMARK": benchmark,
                        "TENOR_MONTH": tenor.strftime("%Y-%m-01"),
                        "PRICE": price,
                        "PRICE_CHANGE": price_change,
                        "CURVE_TS": timestamp,
                        "SOURCE": source
                    })

    df = pd.DataFrame(all_prices)

    # Save to CSV
    output_path = OUTPUT_DIR / "price_curves.csv"
    df.to_csv(output_path, index=False)
    print(f"Generated {len(df)} price curve records -> {output_path}")

    # Print summary
    print("\nPrice summary for latest date:")
    latest = df[df["CURVE_TS"] == df["CURVE_TS"].max()]
    for bm in benchmarks.keys():
        bm_prices = latest[latest["BENCHMARK"] == bm].sort_values("TENOR_MONTH")
        if len(bm_prices) > 0:
            front = bm_prices.iloc[0]
            print(f"  {bm}: ${front['PRICE']:.2f} (change: {front['PRICE_CHANGE']:+.2f})")

    return df

if __name__ == "__main__":
    df = generate_price_curves()
    print("\nSample data (first 20 rows):")
    print(df.head(20).to_string())
