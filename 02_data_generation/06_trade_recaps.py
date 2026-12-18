"""
================================================================================
CRACK MARGIN SENTINEL - TRADE RECAPS DATA GENERATION
================================================================================
Generates 300 labeled trade recaps for LLM fine-tuning.

Each recap is a free-text message in trader shorthand with its corresponding
structured JSON output. This creates the training data for the RECAP_EXTRACTOR model.

Format:
- 240 recaps for training
- 60 recaps for evaluation
- Mix of complete and incomplete recaps
- Various grades, counterparties, ports, and pricing terms
- Realistic trader jargon: laycan, tol, OSP, BL month avg, etc.

Output: data/output/trade_recaps.csv
================================================================================
"""

import pandas as pd
import numpy as np
import json
from datetime import datetime, timedelta
from pathlib import Path
import random

# Output directory
OUTPUT_DIR = Path(__file__).parent.parent / "data" / "output"
OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

# Set random seed for reproducibility
np.random.seed(42)
random.seed(42)

# Reference data for generating recaps
CRUDE_GRADES = [
    "Arab Light", "Arab Medium", "Arab Heavy", "Arab Extra Light",
    "Murban", "Upper Zakum", "Das", "Oman", "Dubai", "Basrah Medium"
]

PRODUCT_GRADES = [
    "Gasoil 10ppm", "Gasoil 500ppm", "Gasoline 92", "Gasoline 95", "Jet A1"
]

PORTS = [
    "Ras Tanura", "Fujairah", "Jebel Ali", "Ruwais", "Mina Al Ahmadi",
    "Singapore", "Yokohama", "Ningbo", "Mumbai", "Chennai", "Chittagong"
]

COUNTERPARTIES = [
    "ADNOC Trading", "Gulf Petro Trading", "Vitol", "Trafigura",
    "Shell Trading", "BP Trading", "Total Energies", "Gunvor",
    "Aramco Trading", "Kuwait Petroleum", "Petronas Trading",
    "Glencore", "Mercuria", "Litasco", "PetroChina"
]

PRICE_BASES_CRUDE = ["OSP", "Dubai", "Murban IFAD", "Dated Brent", "Platts Dubai"]
PRICE_BASES_PRODUCT = ["Platts gasoil", "Platts gasoline", "MOPS gasoil", "Singapore gasoline"]

PRICING_PERIODS = [
    "BL month avg", "pricing month avg", "5 days around BL",
    "10 days around BL", "Mar avg", "Apr avg", "May avg"
]

MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]


def generate_recap_text(deal_info, style="complete"):
    """Generate a realistic trade recap text from deal info."""

    templates = []

    # Template 1: Standard format
    if deal_info["buy_sell"] == "BUY":
        templates.append(
            f"Done: we bought {format_volume(deal_info['volume_bbl'])} {deal_info['grade']}, "
            f"{deal_info['incoterm']} {deal_info['port']}, "
            f"{deal_info['laycan']} laycan, "
            f"{deal_info['price_basis']} {format_premium(deal_info['premium'])}, "
            f"pricing {deal_info['pricing_period']}, "
            f"{deal_info['tolerance_pct']}% tol. "
            f"Cpty {deal_info['counterparty']}."
        )
    else:
        templates.append(
            f"Confirming we sold {format_volume(deal_info['volume_bbl'])} {deal_info['grade']}, "
            f"{deal_info['incoterm']} {deal_info['port']}, "
            f"{deal_info['laycan']} laycan, "
            f"{deal_info['price_basis']} {format_premium(deal_info['premium'])}, "
            f"pricing {deal_info['pricing_period']}, "
            f"{deal_info['tolerance_pct']}% tol."
        )

    # Template 2: Abbreviated format
    templates.append(
        f"{'Bought' if deal_info['buy_sell'] == 'BUY' else 'Sold'} {format_volume(deal_info['volume_bbl'])} "
        f"{deal_info['grade']} {deal_info['incoterm']} {deal_info['port']}, "
        f"{deal_info['laycan']} laycan, {deal_info['price_basis']} {format_premium(deal_info['premium'])}, "
        f"{deal_info['pricing_period']}, {deal_info['tolerance_pct']}% tol, {deal_info['counterparty']}"
    )

    # Template 3: Email-style
    templates.append(
        f"Hi team, please confirm:\n"
        f"Side: {'Purchase' if deal_info['buy_sell'] == 'BUY' else 'Sale'}\n"
        f"Grade: {deal_info['grade']}\n"
        f"Volume: {format_volume(deal_info['volume_bbl'])}\n"
        f"Terms: {deal_info['incoterm']} {deal_info['port']}\n"
        f"Laycan: {deal_info['laycan']}\n"
        f"Price: {deal_info['price_basis']} {format_premium(deal_info['premium'])}\n"
        f"Pricing: {deal_info['pricing_period']}\n"
        f"Tolerance: {deal_info['tolerance_pct']}%\n"
        f"Counterparty: {deal_info['counterparty']}"
    )

    # Template 4: Shorthand
    templates.append(
        f"{'B' if deal_info['buy_sell'] == 'BUY' else 'S'} {format_volume(deal_info['volume_bbl'])} "
        f"{deal_info['grade']} {deal_info['incoterm']} {deal_info['port']} "
        f"{deal_info['laycan']} {deal_info['price_basis']}{format_premium(deal_info['premium'])} "
        f"{deal_info['pricing_period']} {deal_info['tolerance_pct']}%tol cpty {deal_info['counterparty']}"
    )

    if style == "complete":
        return random.choice(templates)
    elif style == "incomplete":
        # Remove some fields for incomplete recaps
        text = random.choice(templates[:2])
        # Remove random parts
        removals = [
            (f", {deal_info['tolerance_pct']}% tol", ""),
            (f"pricing {deal_info['pricing_period']}, ", ""),
            (f"Cpty {deal_info['counterparty']}.", ""),
            (f", {deal_info['counterparty']}", ""),
            (f"{deal_info['laycan']} laycan, ", ""),
        ]
        for old, new in random.sample(removals, k=random.randint(1, 3)):
            text = text.replace(old, new)
        return text
    else:
        return templates[0]


def format_volume(bbl):
    """Format volume in trader shorthand."""
    if bbl >= 1000000:
        return f"{bbl/1000000:.1f}M bbl".replace(".0M", "M")
    elif bbl >= 1000:
        return f"{int(bbl/1000)} kb"
    else:
        return f"{int(bbl)} bbl"


def format_premium(premium):
    """Format premium with sign."""
    if premium >= 0:
        return f"+ {premium:.2f}".replace(".00", "")
    else:
        return f"- {abs(premium):.2f}".replace(".00", "")


def generate_deal_info():
    """Generate random deal information."""

    is_crude = random.random() > 0.3  # 70% crude

    if is_crude:
        grade = random.choice(CRUDE_GRADES)
        price_basis = random.choice(PRICE_BASES_CRUDE)
    else:
        grade = random.choice(PRODUCT_GRADES)
        price_basis = random.choice(PRICE_BASES_PRODUCT)

    # Generate laycan
    month = random.choice(MONTHS[:6])  # First half of year
    day1 = random.randint(1, 25)
    day2 = day1 + random.randint(2, 5)
    laycan = f"{month} {day1}-{day2}"

    # Delivery month (same as laycan month for simplicity)
    month_num = MONTHS.index(month) + 1
    delivery_month = f"2027-{month_num:02d}-01"

    return {
        "grade": grade,
        "commodity_type": "CRUDE" if is_crude else "PRODUCT",
        "buy_sell": random.choice(["BUY", "SELL"]),
        "volume_bbl": random.choice([250000, 300000, 400000, 500000, 600000, 750000, 1000000]),
        "incoterm": random.choice(["FOB", "CIF", "CFR", "DES"]),
        "port": random.choice(PORTS),
        "laycan": laycan,
        "delivery_month": delivery_month,
        "price_basis": price_basis,
        "premium": round(random.uniform(-0.5, 1.5), 2),
        "pricing_period": random.choice(PRICING_PERIODS),
        "tolerance_pct": random.choice([1, 2, 5]),
        "counterparty": random.choice(COUNTERPARTIES),
    }


def generate_trade_recaps(n_total=1000, n_train=800):
    """Generate n trade recaps with labels for fine-tuning.

    Generates 1000 recaps:
    - 800 for training
    - 200 for evaluation

    This larger dataset enables better fine-tuning performance.
    """

    recaps = []
    recap_counter = 1000

    # Additional senders for variety
    senders = [
        "John.Smith", "Sarah.Johnson", "Mike.Chen", "Lisa.Wang", "Ahmed.Hassan",
        "Chen.Wei", "Mohammed.Ali", "David.Kim", "Emma.Wilson", "James.Taylor",
        "Maria.Garcia", "Robert.Brown", "Jennifer.Lee", "William.Davis", "Linda.Martinez",
        "Michael.Anderson", "Susan.Thomas", "Joseph.Jackson", "Nancy.White", "Charles.Harris"
    ]

    domains = ["trading.example.com", "refinery.example.com", "commercial.example.com", "supply.example.com"]

    for i in range(n_total):
        recap_counter += 1

        # Generate deal info
        deal_info = generate_deal_info()

        # Determine if complete or incomplete (15% incomplete for more realistic training)
        is_complete = random.random() > 0.15
        style = "complete" if is_complete else "incomplete"

        # Generate recap text
        raw_text = generate_recap_text(deal_info, style)

        # Create labelled JSON (ground truth)
        if is_complete:
            labelled_json = {
                "grade": deal_info["grade"],
                "commodity_type": deal_info["commodity_type"],
                "buy_sell": deal_info["buy_sell"],
                "volume_bbl": deal_info["volume_bbl"],
                "incoterm": deal_info["incoterm"],
                "port": deal_info["port"],
                "laycan": deal_info["laycan"],
                "delivery_month": deal_info["delivery_month"],
                "price_basis": deal_info["price_basis"],
                "premium": deal_info["premium"],
                "pricing_period": deal_info["pricing_period"],
                "tolerance_pct": deal_info["tolerance_pct"],
                "counterparty": deal_info["counterparty"],
            }
        else:
            # Incomplete recap - some fields missing
            labelled_json = {
                "grade": deal_info["grade"],
                "commodity_type": deal_info["commodity_type"],
                "buy_sell": deal_info["buy_sell"],
                "volume_bbl": deal_info["volume_bbl"] if "kb" in raw_text or "M bbl" in raw_text else None,
                "incoterm": deal_info["incoterm"] if deal_info["incoterm"] in raw_text else None,
                "port": deal_info["port"] if deal_info["port"] in raw_text else None,
                "laycan": deal_info["laycan"] if "laycan" in raw_text.lower() else None,
                "delivery_month": deal_info["delivery_month"] if deal_info["laycan"] in raw_text else None,
                "price_basis": deal_info["price_basis"],
                "premium": deal_info["premium"],
                "pricing_period": deal_info["pricing_period"] if deal_info["pricing_period"] in raw_text else None,
                "tolerance_pct": deal_info["tolerance_pct"] if "tol" in raw_text.lower() else None,
                "counterparty": deal_info["counterparty"] if deal_info["counterparty"] in raw_text else None,
            }
            # Remove None values
            labelled_json = {k: v for k, v in labelled_json.items() if v is not None}

        # Determine split (80% train, 20% eval)
        split = "train" if i < n_train else "eval"

        # Generate timestamp with more variety
        days_ago = random.randint(1, 180)  # Go back 6 months
        hours = random.randint(6, 20)
        minutes = random.randint(0, 59)
        received_ts = datetime(2027, 3, 15) - timedelta(days=days_ago)
        received_ts = received_ts.replace(hour=hours, minute=minutes)

        recaps.append({
            "RECAP_ID": f"RC-{recap_counter}",
            "RAW_TEXT": raw_text,
            "RECEIVED_TS": received_ts.strftime("%Y-%m-%d %H:%M:%S"),
            "SENDER": f"{random.choice(senders)}@{random.choice(domains)}",
            "STATUS": "LABELLED",
            "LABELLED_JSON": json.dumps(labelled_json),
            "EXTRACTED_JSON": None,
            "DEAL_ID": None,
            "PROCESSED_TS": None,
            "SPLIT": split,
        })

    df = pd.DataFrame(recaps)

    # Save to CSV
    output_path = OUTPUT_DIR / "trade_recaps.csv"
    df.to_csv(output_path, index=False)
    print(f"Generated {len(df)} trade recap records -> {output_path}")
    print(f"  Training: {len(df[df['SPLIT'] == 'train'])} recaps")
    print(f"  Evaluation: {len(df[df['SPLIT'] == 'eval'])} recaps")

    return df


# Also generate sample recaps for the demo UI
def generate_demo_samples():
    """Generate the 3 sample recaps shown in the UI."""

    samples = [
        {
            "name": "Crude purchase (complete)",
            "text": "Done: we bought 250 kb Murban, FOB Fujairah, Mar 18-20 laycan, Murban IFAD + 0.85, pricing Mar avg, 1% tol. Cpty ADNOC Trading.",
            "expected": {
                "grade": "Murban",
                "commodity_type": "CRUDE",
                "buy_sell": "BUY",
                "volume_bbl": 250000,
                "incoterm": "FOB",
                "port": "Fujairah",
                "laycan": "Mar 18-20",
                "delivery_month": "2027-03-01",
                "price_basis": "Murban IFAD",
                "premium": 0.85,
                "pricing_period": "Mar avg",
                "tolerance_pct": 1,
                "counterparty": "ADNOC Trading"
            }
        },
        {
            "name": "Gasoil sale (complete)",
            "text": "Confirming we sold 300 kb gasoil 10ppm, CIF Jebel Ali, Mar 22-24 laycan, Platts gasoil + 1.25, pricing BL month avg, 5% tol.",
            "expected": {
                "grade": "Gasoil 10ppm",
                "commodity_type": "PRODUCT",
                "buy_sell": "SELL",
                "volume_bbl": 300000,
                "incoterm": "CIF",
                "port": "Jebel Ali",
                "laycan": "Mar 22-24",
                "delivery_month": "2027-03-01",
                "price_basis": "Platts gasoil",
                "premium": 1.25,
                "pricing_period": "BL month avg",
                "tolerance_pct": 5,
                "counterparty": None
            }
        },
        {
            "name": "Incomplete recap",
            "text": "Done Arab Medium FOB Ras Tanura, OSP - 0.20, pricing BL month avg Dubai. Vol and laycan tbc.",
            "expected": {
                "grade": "Arab Medium",
                "commodity_type": "CRUDE",
                "buy_sell": "BUY",
                "volume_bbl": None,
                "incoterm": "FOB",
                "port": "Ras Tanura",
                "laycan": None,
                "delivery_month": None,
                "price_basis": "OSP",
                "premium": -0.20,
                "pricing_period": "BL month avg Dubai",
                "tolerance_pct": None,
                "counterparty": None
            }
        }
    ]

    return samples


if __name__ == "__main__":
    df = generate_trade_recaps()

    print("\nSample recaps:")
    for i, row in df.head(5).iterrows():
        print(f"\n--- {row['RECAP_ID']} ({row['SPLIT']}) ---")
        print(f"Text: {row['RAW_TEXT'][:100]}...")
        print(f"Label: {row['LABELLED_JSON'][:100]}...")

    print("\n\nDemo sample recaps:")
    for sample in generate_demo_samples():
        print(f"\n{sample['name']}:")
        print(f"  {sample['text']}")
