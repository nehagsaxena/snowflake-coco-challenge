"""
================================================================================
CRACK MARGIN SENTINEL - HEDGE TRADES DATA GENERATION
================================================================================
Generates synthetic hedge trades (futures, swaps) that offset physical positions.

The hedges are designed to:
- Provide partial hedging for most books
- Leave March book significantly under-hedged (key demo scenario)
- Create a realistic hedge ratio around 60-75% for most books
- Include variety of instruments: Dubai futures, Brent futures, Gasoil swaps

Output: data/output/hedge_trades.csv
================================================================================
"""

import pandas as pd
import numpy as np
from datetime import datetime, timedelta
from pathlib import Path
import random

# Output directory
OUTPUT_DIR = Path(__file__).parent.parent / "data" / "output"
OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

# Set random seed for reproducibility
np.random.seed(42)
random.seed(42)

BENCHMARKS = ["DUBAI", "BRENT", "GASOIL", "GASOLINE"]
INSTRUMENTS = ["FUTURE", "SWAP"]
EXCHANGES = ["ICE", "CME", "NYMEX", "SGX"]
BROKERS = [
    "Marex",
    "INTL FCStone",
    "Jefferies",
    "StoneX",
    "ED&F Man",
    "Societe Generale",
    "BNP Paribas",
    "Macquarie",
]

BOOKS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun"]


def generate_hedge_trades():
    """Generate hedge trades to partially offset physical exposure."""

    trades = []
    trade_counter = 1000  # Start from HT-1000

    demo_date = datetime(2027, 3, 15)

    # Target hedge volumes for each book
    # March is deliberately under-hedged to create the demo scenario
    # After the 09:40 deal, March has ~1.74M bbl exposure but only ~2.04M hedged historically
    # This creates the 87% limit utilization scenario

    hedge_targets = {
        "Jan": {
            "total_physical": 1240000,  # 1.24M bbl physical exposure
            "hedge_ratio": 0.85,  # 85% hedged
        },
        "Feb": {
            "total_physical": 2360000,  # High exposure
            "hedge_ratio": 0.70,  # 70% hedged
        },
        "Mar": {
            # Before demo: 1.22M exposure, after PH-2291: 2.22M, after PH-2288: 1.74M
            # The key is that hedges should bring net to ~87% of 2M limit
            "total_physical": 2740000,  # Total physical before hedges
            "hedge_ratio": 0.74,  # Creates ~1.74M net exposure (87% of 2M)
            "hedged_volume": 2040000,  # Specific: 2.04M hedged
        },
        "Apr": {
            "total_physical": 1920000,
            "hedge_ratio": 0.75,
        },
        "May": {
            "total_physical": 960000,
            "hedge_ratio": 0.80,
        },
        "Jun": {
            "total_physical": 600000,
            "hedge_ratio": 0.75,
        },
    }

    for book, config in hedge_targets.items():
        book_month = datetime(2027, BOOKS.index(book) + 1, 1)

        # Calculate target hedge volume
        if "hedged_volume" in config:
            target_hedge = config["hedged_volume"]
        else:
            target_hedge = int(config["total_physical"] * config["hedge_ratio"])

        remaining = target_hedge
        days_back = 45

        while remaining > 50000 and days_back > 0:
            trade_counter += 1

            # Determine trade size
            trade_size = min(remaining, random.randint(100, 500) * 1000)
            remaining -= trade_size

            # Randomly choose benchmark and instrument
            benchmark = random.choices(
                BENCHMARKS,
                weights=[0.35, 0.25, 0.25, 0.15],  # Dubai most common
                k=1
            )[0]

            instrument = random.choice(INSTRUMENTS)

            # Crude hedges: SELL futures/swaps to offset BUY physical
            # Product hedges: BUY futures/swaps to offset SELL physical
            if benchmark in ["DUBAI", "BRENT"]:
                side = "SELL"  # Selling crude futures to hedge crude purchases
            else:
                side = "BUY"  # Buying product futures to hedge product sales

            # Generate trade timestamp
            trade_date = demo_date - timedelta(days=days_back)
            days_back -= random.randint(1, 7)

            # Generate realistic price based on benchmark
            base_prices = {
                "DUBAI": 78.50,
                "BRENT": 82.00,
                "GASOIL": 100.00,
                "GASOLINE": 95.00,
            }
            trade_price = base_prices[benchmark] + random.uniform(-3, 3)

            trades.append({
                "TRADE_ID": f"HT-{trade_counter}",
                "BOOK_ID": book,
                "INSTRUMENT_TYPE": instrument,
                "BENCHMARK": benchmark,
                "TENOR_MONTH": book_month.strftime("%Y-%m-01"),
                "BUY_SELL": side,
                "VOLUME_BBL": int(trade_size),
                "TRADE_PRICE": round(trade_price, 4),
                "TRADE_TS": trade_date.strftime("%Y-%m-%d") + f" {random.randint(8,17):02d}:{random.randint(0,59):02d}:00",
                "BROKER": random.choice(BROKERS),
                "EXCHANGE": random.choice(EXCHANGES),
                "CLEARING_STATUS": "CLEARED",
                "SOURCE": "BROKER"
            })

    # Add some additional hedges for variety
    # Cross-month spreads, calendar spreads, etc.

    spread_trades = [
        # Dubai/Brent spread
        ("HT-1500", "Mar", "SWAP", "BRENT", "SELL", 200000, 82.50, "2027-03-10 14:30:00"),
        ("HT-1501", "Mar", "SWAP", "DUBAI", "BUY", 200000, 78.80, "2027-03-10 14:30:00"),
        # Calendar spread Mar/Apr
        ("HT-1510", "Mar", "FUTURE", "DUBAI", "SELL", 150000, 78.60, "2027-03-08 10:15:00"),
        ("HT-1511", "Apr", "FUTURE", "DUBAI", "BUY", 150000, 78.75, "2027-03-08 10:15:00"),
    ]

    for tid, book, inst, bm, side, vol, price, ts in spread_trades:
        book_month = datetime(2027, BOOKS.index(book) + 1, 1)
        trades.append({
            "TRADE_ID": tid,
            "BOOK_ID": book,
            "INSTRUMENT_TYPE": inst,
            "BENCHMARK": bm,
            "TENOR_MONTH": book_month.strftime("%Y-%m-01"),
            "BUY_SELL": side,
            "VOLUME_BBL": vol,
            "TRADE_PRICE": price,
            "TRADE_TS": ts,
            "BROKER": random.choice(BROKERS),
            "EXCHANGE": "ICE",
            "CLEARING_STATUS": "CLEARED",
            "SOURCE": "BROKER"
        })

    # =========================================================================
    # ADDITIONAL HISTORICAL HEDGE TRADES FOR DATA VOLUME
    # Generate 400+ more trades over past 6 months
    # =========================================================================

    for i in range(450):
        trade_counter += 1

        book = random.choice(BOOKS)
        book_month = datetime(2027, BOOKS.index(book) + 1, 1)

        benchmark = random.choices(
            BENCHMARKS,
            weights=[0.30, 0.25, 0.25, 0.20],
            k=1
        )[0]

        instrument = random.choices(
            INSTRUMENTS,
            weights=[0.6, 0.4],
            k=1
        )[0]

        # Determine side based on benchmark
        if benchmark in ["DUBAI", "BRENT"]:
            side = random.choice(["SELL", "SELL", "BUY"])  # More sells for crude hedges
        else:
            side = random.choice(["BUY", "BUY", "SELL"])  # More buys for product hedges

        trade_size = random.randint(50, 400) * 1000
        trade_date = demo_date - timedelta(days=random.randint(1, 180))

        # Generate realistic price
        base_prices = {
            "DUBAI": 78.50,
            "BRENT": 82.00,
            "GASOIL": 100.00,
            "GASOLINE": 95.00,
        }
        trade_price = base_prices[benchmark] + random.uniform(-5, 5)

        trades.append({
            "TRADE_ID": f"HT-{trade_counter}",
            "BOOK_ID": book,
            "INSTRUMENT_TYPE": instrument,
            "BENCHMARK": benchmark,
            "TENOR_MONTH": book_month.strftime("%Y-%m-01"),
            "BUY_SELL": side,
            "VOLUME_BBL": trade_size,
            "TRADE_PRICE": round(trade_price, 4),
            "TRADE_TS": trade_date.strftime("%Y-%m-%d") + f" {random.randint(8,17):02d}:{random.randint(0,59):02d}:00",
            "BROKER": random.choice(BROKERS),
            "EXCHANGE": random.choice(EXCHANGES),
            "CLEARING_STATUS": random.choice(["CLEARED", "CLEARED", "CLEARED", "PENDING"]),
            "SOURCE": random.choice(["BROKER", "BROKER", "DIRECT", "VOICE"])
        })

    df = pd.DataFrame(trades)
    df = df.sort_values("TRADE_TS")

    # Save to CSV
    output_path = OUTPUT_DIR / "hedge_trades.csv"
    df.to_csv(output_path, index=False)
    print(f"Generated {len(df)} hedge trade records -> {output_path}")

    # Print summary by book
    print("\nHedge trades by book:")
    for book in BOOKS:
        book_trades = df[df["BOOK_ID"] == book]
        sells = book_trades[book_trades["BUY_SELL"] == "SELL"]["VOLUME_BBL"].sum()
        buys = book_trades[book_trades["BUY_SELL"] == "BUY"]["VOLUME_BBL"].sum()
        print(f"  {book}: {len(book_trades)} trades | SELL: {sells/1e6:.2f}M | BUY: {buys/1e6:.2f}M | Net: {(sells-buys)/1e6:.2f}M")

    return df


if __name__ == "__main__":
    df = generate_hedge_trades()
    print("\nSample trades:")
    print(df.head(15).to_string())
