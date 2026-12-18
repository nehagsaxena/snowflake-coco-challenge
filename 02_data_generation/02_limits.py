"""
================================================================================
CRACK MARGIN SENTINEL - LIMITS DATA GENERATION
================================================================================
Generates risk limits for each trading book.
Includes exposure limits, MTM loss limits, and early warning thresholds.

Output: data/output/limits.csv
================================================================================
"""

import pandas as pd
from datetime import date
from pathlib import Path

# Output directory
OUTPUT_DIR = Path(__file__).parent.parent / "data" / "output"
OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

def generate_limits():
    """Generate risk limits for each trading book."""

    # Books: Jan through Jun represent delivery month books
    books = ["Jan", "Feb", "Mar", "Apr", "May", "Jun"]

    limits = []

    for i, book in enumerate(books):
        # Exposure limit (in barrels) - 2M bbl per book
        limits.append({
            "LIMIT_ID": f"LIM-EXP-{book.upper()}",
            "BOOK_ID": book,
            "LIMIT_TYPE": "EXPOSURE",
            "THRESHOLD_VALUE": 2000000,  # 2M barrels
            "THRESHOLD_UNIT": "BBL",
            "EARLY_WARNING_PCT": 85.0,
            "OWNER": "Head of Trading",
            "EFFECTIVE_DATE": date(2027, 1, 1),
            "EXPIRY_DATE": date(2027, 12, 31),
            "ACTIVE": True
        })

        # MTM Loss limit (in USD) - $5M per book
        limits.append({
            "LIMIT_ID": f"LIM-MTM-{book.upper()}",
            "BOOK_ID": book,
            "LIMIT_TYPE": "MTM_LOSS",
            "THRESHOLD_VALUE": 5000000,  # $5M
            "THRESHOLD_UNIT": "USD",
            "EARLY_WARNING_PCT": 80.0,
            "OWNER": "Chief Risk Officer",
            "EFFECTIVE_DATE": date(2027, 1, 1),
            "EXPIRY_DATE": date(2027, 12, 31),
            "ACTIVE": True
        })

        # Daily VaR limit (in USD) - $2M per book
        limits.append({
            "LIMIT_ID": f"LIM-VAR-{book.upper()}",
            "BOOK_ID": book,
            "LIMIT_TYPE": "VAR",
            "THRESHOLD_VALUE": 2000000,  # $2M
            "THRESHOLD_UNIT": "USD",
            "EARLY_WARNING_PCT": 90.0,
            "OWNER": "Chief Risk Officer",
            "EFFECTIVE_DATE": date(2027, 1, 1),
            "EXPIRY_DATE": date(2027, 12, 31),
            "ACTIVE": True
        })

    # Global limits
    limits.append({
        "LIMIT_ID": "LIM-EXP-GLOBAL",
        "BOOK_ID": "ALL",
        "LIMIT_TYPE": "EXPOSURE",
        "THRESHOLD_VALUE": 10000000,  # 10M barrels across all books
        "THRESHOLD_UNIT": "BBL",
        "EARLY_WARNING_PCT": 85.0,
        "OWNER": "CEO",
        "EFFECTIVE_DATE": date(2027, 1, 1),
        "EXPIRY_DATE": date(2027, 12, 31),
        "ACTIVE": True
    })

    limits.append({
        "LIMIT_ID": "LIM-MTM-GLOBAL",
        "BOOK_ID": "ALL",
        "LIMIT_TYPE": "MTM_LOSS",
        "THRESHOLD_VALUE": 20000000,  # $20M across all books
        "THRESHOLD_UNIT": "USD",
        "EARLY_WARNING_PCT": 80.0,
        "OWNER": "CEO",
        "EFFECTIVE_DATE": date(2027, 1, 1),
        "EXPIRY_DATE": date(2027, 12, 31),
        "ACTIVE": True
    })

    # Counterparty credit limits
    counterparties = [
        ("ADNOC Trading", 3000000),
        ("Gulf Petro Trading", 1000000),  # Lower limit for demo
        ("Vitol", 5000000),
        ("Trafigura", 5000000),
        ("Shell Trading", 8000000),
        ("BP Trading", 8000000),
        ("Total Energies", 6000000),
        ("Gunvor", 4000000),
    ]

    for cpty, limit_val in counterparties:
        limits.append({
            "LIMIT_ID": f"LIM-CREDIT-{cpty.upper().replace(' ', '-')[:15]}",
            "BOOK_ID": cpty[:20],  # Use counterparty as "book" for credit limits
            "LIMIT_TYPE": "CREDIT_EXPOSURE",
            "THRESHOLD_VALUE": limit_val,
            "THRESHOLD_UNIT": "BBL",
            "EARLY_WARNING_PCT": 80.0,
            "OWNER": "Credit Risk Manager",
            "EFFECTIVE_DATE": date(2027, 1, 1),
            "EXPIRY_DATE": date(2027, 12, 31),
            "ACTIVE": True
        })

    df = pd.DataFrame(limits)

    # Save to CSV
    output_path = OUTPUT_DIR / "limits.csv"
    df.to_csv(output_path, index=False)
    print(f"Generated {len(df)} limit records -> {output_path}")

    return df

if __name__ == "__main__":
    df = generate_limits()
    print("\nSample data:")
    print(df.to_string())
