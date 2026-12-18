"""
================================================================================
CRACK MARGIN SENTINEL - PHYSICAL DEALS DATA GENERATION
================================================================================
Generates synthetic physical oil deals for crude purchases and product sales.

CRITICAL DEMO SCENARIO:
- March book starts at ~61% of limit (1.22M bbl)
- At 09:40, an unhedged 1M bbl Arab Light cargo is booked (PH-2291)
- This pushes March to 87% of limit, triggering the early warning
- A gasoil sale (PH-2288) partially offsets exposure

The deals are structured to tell the demo story when combined with hedges.

Output: data/output/physical_deals.csv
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

# Reference data
CRUDE_GRADES = [
    ("Arab Light", "DUBAI", "Middle East"),
    ("Arab Medium", "DUBAI", "Middle East"),
    ("Arab Heavy", "DUBAI", "Middle East"),
    ("Murban", "MURBAN", "Middle East"),
    ("Upper Zakum", "DUBAI", "Middle East"),
    ("Oman", "DUBAI", "Middle East"),
    ("Dubai", "DUBAI", "Middle East"),
    ("Basrah Medium", "DUBAI", "Middle East"),
]

PRODUCT_GRADES = [
    ("Gasoil 10ppm", "GASOIL"),
    ("Gasoil 500ppm", "GASOIL"),
    ("Gasoline 92", "GASOLINE"),
    ("Gasoline 95", "GASOLINE"),
    ("Jet A1", "GASOIL"),
]

PORTS = {
    "Middle East": {
        "load": ["Ras Tanura", "Fujairah", "Jebel Ali", "Ruwais", "Mina Al Ahmadi"],
        "discharge": ["Singapore", "Yokohama", "Ningbo", "Mumbai", "Chennai"]
    }
}

COUNTERPARTIES = [
    "ADNOC Trading",
    "Gulf Petro Trading",
    "Vitol",
    "Trafigura",
    "Shell Trading",
    "BP Trading",
    "Total Energies",
    "Gunvor",
    "Aramco Trading",
    "Kuwait Petroleum",
    "Petronas Trading",
]

PRICE_BASES = {
    "CRUDE": ["OSP", "Dubai", "Murban IFAD", "Dated Brent", "Platts Dubai"],
    "PRODUCT": ["Platts gasoil", "Platts gasoline", "MOPS gasoil", "Singapore gasoline"]
}

BOOKS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun"]


def generate_physical_deals():
    """Generate physical deals with planted demo scenario."""

    deals = []
    deal_counter = 2200  # Start from PH-2200

    # Demo date: March 15, 2027 (the day the demo runs)
    demo_date = datetime(2027, 3, 15)
    demo_month = datetime(2027, 3, 1)

    # =========================================================================
    # PLANTED DEMO SCENARIO - CRITICAL DEALS
    # =========================================================================

    # Deal 1: The trigger - Unhedged Arab Light cargo at 09:40 (PH-2291)
    # This is the deal that pushes March to 87% of limit
    deals.append({
        "DEAL_ID": "PH-2291",
        "BOOK_ID": "Mar",
        "COMMODITY_TYPE": "CRUDE",
        "GRADE": "Arab Light",
        "BUY_SELL": "BUY",
        "VOLUME_BBL": 1000000,  # 1M bbl - this is the big unhedged position
        "DELIVERY_MONTH": demo_month.strftime("%Y-%m-01"),
        "INCOTERM": "FOB",
        "LOAD_PORT": "Ras Tanura",
        "DISCHARGE_PORT": None,
        "LAYCAN_START": (demo_date + timedelta(days=5)).strftime("%Y-%m-%d"),
        "LAYCAN_END": (demo_date + timedelta(days=7)).strftime("%Y-%m-%d"),
        "PRICE_BASIS": "OSP",
        "PREMIUM": 0.35,
        "PRICING_PERIOD": "BL month avg",
        "TOLERANCE_PCT": 2.0,
        "COUNTERPARTY": "Aramco Trading",
        "TRADE_TS": demo_date.strftime("%Y-%m-%d") + " 09:40:00",
        "SOURCE": "ETRM"
    })

    # Deal 2: Gasoil sale at 08:55 - helps offset but not enough (PH-2288)
    deals.append({
        "DEAL_ID": "PH-2288",
        "BOOK_ID": "Mar",
        "COMMODITY_TYPE": "PRODUCT",
        "GRADE": "Gasoil 10ppm",
        "BUY_SELL": "SELL",
        "VOLUME_BBL": 480000,  # 480k bbl
        "DELIVERY_MONTH": demo_month.strftime("%Y-%m-01"),
        "INCOTERM": "CIF",
        "LOAD_PORT": "Ruwais",
        "DISCHARGE_PORT": "Singapore",
        "LAYCAN_START": (demo_date + timedelta(days=8)).strftime("%Y-%m-%d"),
        "LAYCAN_END": (demo_date + timedelta(days=10)).strftime("%Y-%m-%d"),
        "PRICE_BASIS": "Platts gasoil",
        "PREMIUM": 1.10,
        "PRICING_PERIOD": "BL month avg",
        "TOLERANCE_PCT": 5.0,
        "COUNTERPARTY": "Shell Trading",
        "TRADE_TS": demo_date.strftime("%Y-%m-%d") + " 08:55:00",
        "SOURCE": "ETRM"
    })

    # Deal 3: Earlier Upper Zakum purchase at 08:10 (PH-2280)
    deals.append({
        "DEAL_ID": "PH-2280",
        "BOOK_ID": "Apr",
        "COMMODITY_TYPE": "CRUDE",
        "GRADE": "Upper Zakum",
        "BUY_SELL": "BUY",
        "VOLUME_BBL": 600000,  # 600k bbl
        "DELIVERY_MONTH": datetime(2027, 4, 1).strftime("%Y-%m-01"),
        "INCOTERM": "FOB",
        "LOAD_PORT": "Jebel Ali",
        "DISCHARGE_PORT": None,
        "LAYCAN_START": datetime(2027, 4, 5).strftime("%Y-%m-%d"),
        "LAYCAN_END": datetime(2027, 4, 7).strftime("%Y-%m-%d"),
        "PRICE_BASIS": "OSP",
        "PREMIUM": -0.10,
        "PRICING_PERIOD": "BL month avg",
        "TOLERANCE_PCT": 2.0,
        "COUNTERPARTY": "ADNOC Trading",
        "TRADE_TS": demo_date.strftime("%Y-%m-%d") + " 08:10:00",
        "SOURCE": "ETRM"
    })

    # =========================================================================
    # HISTORICAL DEALS TO BUILD UP BOOK POSITIONS
    # =========================================================================

    # Generate deals over the past 60 days to build realistic book positions
    # Target: Mar book at ~1.22M bbl BEFORE the 09:40 deal (61% of 2M limit)

    # March book historical deals (net ~1.22M bbl before demo day)
    march_history = [
        # Crude purchases
        ("2027-03-01 10:00:00", "Arab Light", "BUY", 500000, "Aramco Trading"),
        ("2027-03-03 11:30:00", "Murban", "BUY", 300000, "ADNOC Trading"),
        ("2027-03-05 09:15:00", "Upper Zakum", "BUY", 400000, "ADNOC Trading"),
        ("2027-03-08 14:00:00", "Oman", "BUY", 350000, "Shell Trading"),
        ("2027-03-10 10:45:00", "Dubai", "BUY", 250000, "BP Trading"),
        # Product sales (offset some exposure)
        ("2027-03-02 15:00:00", "Gasoil 10ppm", "SELL", 300000, "Vitol"),
        ("2027-03-06 11:00:00", "Gasoline 92", "SELL", 200000, "Trafigura"),
        ("2027-03-09 16:30:00", "Jet A1", "SELL", 180000, "Total Energies"),
    ]

    for ts, grade, side, vol, cpty in march_history:
        deal_counter += 1
        is_crude = grade in [g[0] for g in CRUDE_GRADES]

        deals.append({
            "DEAL_ID": f"PH-{deal_counter}",
            "BOOK_ID": "Mar",
            "COMMODITY_TYPE": "CRUDE" if is_crude else "PRODUCT",
            "GRADE": grade,
            "BUY_SELL": side,
            "VOLUME_BBL": vol,
            "DELIVERY_MONTH": demo_month.strftime("%Y-%m-01"),
            "INCOTERM": "FOB" if side == "BUY" else "CIF",
            "LOAD_PORT": random.choice(PORTS["Middle East"]["load"]),
            "DISCHARGE_PORT": random.choice(PORTS["Middle East"]["discharge"]) if side == "SELL" else None,
            "LAYCAN_START": None,
            "LAYCAN_END": None,
            "PRICE_BASIS": random.choice(PRICE_BASES["CRUDE" if is_crude else "PRODUCT"]),
            "PREMIUM": round(random.uniform(-0.5, 1.5), 2),
            "PRICING_PERIOD": "BL month avg",
            "TOLERANCE_PCT": random.choice([1.0, 2.0, 5.0]),
            "COUNTERPARTY": cpty,
            "TRADE_TS": ts,
            "SOURCE": "ETRM"
        })

    # =========================================================================
    # OTHER BOOK POSITIONS (Jan, Feb, Apr, May, Jun)
    # =========================================================================

    book_positions = {
        "Jan": 0.62,   # 62% of limit = 1.24M bbl net exposure
        "Feb": 1.18,   # Already near limit for variety
        "Apr": 0.96,   # April book
        "May": 0.48,   # Lower exposure
        "Jun": 0.30,   # Minimal exposure
    }

    for book, target_ratio in book_positions.items():
        target_exposure = target_ratio * 2000000  # 2M bbl limit

        # Generate a mix of crude buys and product sells
        book_month = datetime(2027, BOOKS.index(book) + 1, 1)

        # Random deals to build up the book - more deals for variety
        remaining = target_exposure
        days_back = 90  # Go back further for more history

        while remaining > 50000 and days_back > 0:
            deal_counter += 1
            is_crude = random.random() > 0.3  # 70% crude, 30% products
            is_buy = random.random() > 0.4  # 60% buys, 40% sells

            # For crude: buy adds exposure, sell reduces
            # For products: sell adds to crack exposure, buy reduces
            if is_crude:
                if is_buy:
                    vol = min(remaining, random.randint(100, 600) * 1000)
                    remaining -= vol
                else:
                    vol = random.randint(50, 200) * 1000
                    remaining += vol * 0.5  # Crude sell partially offsets

                grade = random.choice(CRUDE_GRADES)[0]
                price_basis = random.choice(PRICE_BASES["CRUDE"])
            else:
                if not is_buy:  # Product sell
                    vol = min(remaining * 0.3, random.randint(100, 400) * 1000)
                    remaining -= vol * 0.5
                else:
                    vol = random.randint(50, 150) * 1000
                    remaining += vol * 0.3

                grade = random.choice(PRODUCT_GRADES)[0]
                price_basis = random.choice(PRICE_BASES["PRODUCT"])

            deal_date = demo_date - timedelta(days=days_back)
            days_back -= random.randint(1, 3)  # More frequent deals

            deals.append({
                "DEAL_ID": f"PH-{deal_counter}",
                "BOOK_ID": book,
                "COMMODITY_TYPE": "CRUDE" if is_crude else "PRODUCT",
                "GRADE": grade,
                "BUY_SELL": "BUY" if is_buy else "SELL",
                "VOLUME_BBL": int(vol),
                "DELIVERY_MONTH": book_month.strftime("%Y-%m-01"),
                "INCOTERM": "FOB" if is_buy else "CIF",
                "LOAD_PORT": random.choice(PORTS["Middle East"]["load"]),
                "DISCHARGE_PORT": random.choice(PORTS["Middle East"]["discharge"]) if not is_buy else None,
                "LAYCAN_START": None,
                "LAYCAN_END": None,
                "PRICE_BASIS": price_basis,
                "PREMIUM": round(random.uniform(-0.5, 1.5), 2),
                "PRICING_PERIOD": random.choice(["BL month avg", "pricing month avg", "5 days around BL"]),
                "TOLERANCE_PCT": random.choice([1.0, 2.0, 5.0]),
                "COUNTERPARTY": random.choice(COUNTERPARTIES),
                "TRADE_TS": deal_date.strftime("%Y-%m-%d") + f" {random.randint(8,17):02d}:{random.randint(0,59):02d}:00",
                "SOURCE": "ETRM"
            })

    # =========================================================================
    # ADDITIONAL HISTORICAL DEALS FOR DATA VOLUME
    # Generate 200+ more deals across all books over past 6 months
    # =========================================================================

    for _ in range(250):
        deal_counter += 1
        book = random.choice(BOOKS)
        book_month = datetime(2027, BOOKS.index(book) + 1, 1)

        is_crude = random.random() > 0.35
        is_buy = random.random() > 0.45

        if is_crude:
            grade = random.choice(CRUDE_GRADES)[0]
            price_basis = random.choice(PRICE_BASES["CRUDE"])
            vol = random.randint(100, 800) * 1000
        else:
            grade = random.choice(PRODUCT_GRADES)[0]
            price_basis = random.choice(PRICE_BASES["PRODUCT"])
            vol = random.randint(50, 500) * 1000

        deal_date = demo_date - timedelta(days=random.randint(30, 180))

        # Generate realistic laycans
        laycan_start = deal_date + timedelta(days=random.randint(10, 45))
        laycan_end = laycan_start + timedelta(days=random.randint(2, 5))

        deals.append({
            "DEAL_ID": f"PH-{deal_counter}",
            "BOOK_ID": book,
            "COMMODITY_TYPE": "CRUDE" if is_crude else "PRODUCT",
            "GRADE": grade,
            "BUY_SELL": "BUY" if is_buy else "SELL",
            "VOLUME_BBL": int(vol),
            "DELIVERY_MONTH": book_month.strftime("%Y-%m-01"),
            "INCOTERM": random.choice(["FOB", "CIF", "CFR", "DES"]),
            "LOAD_PORT": random.choice(PORTS["Middle East"]["load"]),
            "DISCHARGE_PORT": random.choice(PORTS["Middle East"]["discharge"]) if not is_buy else None,
            "LAYCAN_START": laycan_start.strftime("%Y-%m-%d"),
            "LAYCAN_END": laycan_end.strftime("%Y-%m-%d"),
            "PRICE_BASIS": price_basis,
            "PREMIUM": round(random.uniform(-1.0, 2.0), 2),
            "PRICING_PERIOD": random.choice(["BL month avg", "pricing month avg", "5 days around BL", "10 days around BL"]),
            "TOLERANCE_PCT": random.choice([1.0, 2.0, 5.0, 10.0]),
            "COUNTERPARTY": random.choice(COUNTERPARTIES),
            "TRADE_TS": deal_date.strftime("%Y-%m-%d") + f" {random.randint(8,17):02d}:{random.randint(0,59):02d}:00",
            "SOURCE": random.choice(["ETRM", "ETRM", "ETRM", "MANUAL", "BROKER"])
        })

    df = pd.DataFrame(deals)
    df = df.sort_values("TRADE_TS")

    # Save to CSV
    output_path = OUTPUT_DIR / "physical_deals.csv"
    df.to_csv(output_path, index=False)
    print(f"Generated {len(df)} physical deal records -> {output_path}")

    # Print summary by book
    print("\nDeals by book:")
    for book in BOOKS:
        book_deals = df[df["BOOK_ID"] == book]
        crude_buys = book_deals[(book_deals["COMMODITY_TYPE"] == "CRUDE") & (book_deals["BUY_SELL"] == "BUY")]["VOLUME_BBL"].sum()
        crude_sells = book_deals[(book_deals["COMMODITY_TYPE"] == "CRUDE") & (book_deals["BUY_SELL"] == "SELL")]["VOLUME_BBL"].sum()
        prod_buys = book_deals[(book_deals["COMMODITY_TYPE"] == "PRODUCT") & (book_deals["BUY_SELL"] == "BUY")]["VOLUME_BBL"].sum()
        prod_sells = book_deals[(book_deals["COMMODITY_TYPE"] == "PRODUCT") & (book_deals["BUY_SELL"] == "SELL")]["VOLUME_BBL"].sum()
        print(f"  {book}: {len(book_deals)} deals | Crude: +{crude_buys/1e6:.2f}M/-{crude_sells/1e6:.2f}M | Products: +{prod_buys/1e6:.2f}M/-{prod_sells/1e6:.2f}M")

    return df


if __name__ == "__main__":
    df = generate_physical_deals()
    print("\nDemo scenario deals:")
    demo_deals = df[df["DEAL_ID"].isin(["PH-2291", "PH-2288", "PH-2280"])]
    print(demo_deals[["DEAL_ID", "BOOK_ID", "GRADE", "BUY_SELL", "VOLUME_BBL", "TRADE_TS"]].to_string())
