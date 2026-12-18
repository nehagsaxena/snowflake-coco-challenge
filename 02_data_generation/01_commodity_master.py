"""
================================================================================
CRACK MARGIN SENTINEL - COMMODITY MASTER DATA GENERATION
================================================================================
Generates reference data for crude oil grades and refined products.
Includes benchmarks, density, sulfur content, and yield factors for crack spread.

Output: data/output/commodity_master.csv
================================================================================
"""

import pandas as pd
from pathlib import Path

# Output directory
OUTPUT_DIR = Path(__file__).parent.parent / "data" / "output"
OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

def generate_commodity_master():
    """Generate commodity master data for crude grades and products."""

    commodities = [
        # Middle East Crude Grades
        {
            "GRADE": "Arab Light",
            "COMMODITY_TYPE": "CRUDE",
            "BENCHMARK": "DUBAI",
            "DENSITY_API": 33.4,
            "SULFUR_PCT": 1.77,
            "YIELD_GASOLINE": 0.46,
            "YIELD_DISTILLATE": 0.28,
            "REGION": "Middle East"
        },
        {
            "GRADE": "Arab Medium",
            "COMMODITY_TYPE": "CRUDE",
            "BENCHMARK": "DUBAI",
            "DENSITY_API": 30.0,
            "SULFUR_PCT": 2.45,
            "YIELD_GASOLINE": 0.42,
            "YIELD_DISTILLATE": 0.30,
            "REGION": "Middle East"
        },
        {
            "GRADE": "Arab Heavy",
            "COMMODITY_TYPE": "CRUDE",
            "BENCHMARK": "DUBAI",
            "DENSITY_API": 27.4,
            "SULFUR_PCT": 2.80,
            "YIELD_GASOLINE": 0.38,
            "YIELD_DISTILLATE": 0.32,
            "REGION": "Middle East"
        },
        {
            "GRADE": "Arab Extra Light",
            "COMMODITY_TYPE": "CRUDE",
            "BENCHMARK": "DUBAI",
            "DENSITY_API": 38.5,
            "SULFUR_PCT": 1.15,
            "YIELD_GASOLINE": 0.52,
            "YIELD_DISTILLATE": 0.24,
            "REGION": "Middle East"
        },
        # UAE Crude Grades
        {
            "GRADE": "Murban",
            "COMMODITY_TYPE": "CRUDE",
            "BENCHMARK": "MURBAN",
            "DENSITY_API": 40.5,
            "SULFUR_PCT": 0.78,
            "YIELD_GASOLINE": 0.54,
            "YIELD_DISTILLATE": 0.22,
            "REGION": "Middle East"
        },
        {
            "GRADE": "Upper Zakum",
            "COMMODITY_TYPE": "CRUDE",
            "BENCHMARK": "DUBAI",
            "DENSITY_API": 33.1,
            "SULFUR_PCT": 1.82,
            "YIELD_GASOLINE": 0.45,
            "YIELD_DISTILLATE": 0.28,
            "REGION": "Middle East"
        },
        {
            "GRADE": "Das",
            "COMMODITY_TYPE": "CRUDE",
            "BENCHMARK": "DUBAI",
            "DENSITY_API": 38.3,
            "SULFUR_PCT": 1.14,
            "YIELD_GASOLINE": 0.51,
            "YIELD_DISTILLATE": 0.24,
            "REGION": "Middle East"
        },
        # Oman and Other
        {
            "GRADE": "Oman",
            "COMMODITY_TYPE": "CRUDE",
            "BENCHMARK": "DUBAI",
            "DENSITY_API": 33.6,
            "SULFUR_PCT": 0.94,
            "YIELD_GASOLINE": 0.47,
            "YIELD_DISTILLATE": 0.27,
            "REGION": "Middle East"
        },
        {
            "GRADE": "Dubai",
            "COMMODITY_TYPE": "CRUDE",
            "BENCHMARK": "DUBAI",
            "DENSITY_API": 31.0,
            "SULFUR_PCT": 2.00,
            "YIELD_GASOLINE": 0.44,
            "YIELD_DISTILLATE": 0.29,
            "REGION": "Middle East"
        },
        {
            "GRADE": "Basrah Medium",
            "COMMODITY_TYPE": "CRUDE",
            "BENCHMARK": "DUBAI",
            "DENSITY_API": 30.5,
            "SULFUR_PCT": 2.60,
            "YIELD_GASOLINE": 0.41,
            "YIELD_DISTILLATE": 0.31,
            "REGION": "Middle East"
        },
        # International Benchmarks
        {
            "GRADE": "Brent",
            "COMMODITY_TYPE": "CRUDE",
            "BENCHMARK": "BRENT",
            "DENSITY_API": 38.3,
            "SULFUR_PCT": 0.37,
            "YIELD_GASOLINE": 0.52,
            "YIELD_DISTILLATE": 0.24,
            "REGION": "North Sea"
        },
        {
            "GRADE": "WTI",
            "COMMODITY_TYPE": "CRUDE",
            "BENCHMARK": "WTI",
            "DENSITY_API": 39.6,
            "SULFUR_PCT": 0.24,
            "YIELD_GASOLINE": 0.53,
            "YIELD_DISTILLATE": 0.23,
            "REGION": "North America"
        },
        # Refined Products
        {
            "GRADE": "Gasoil 10ppm",
            "COMMODITY_TYPE": "PRODUCT",
            "BENCHMARK": "GASOIL",
            "DENSITY_API": 36.0,
            "SULFUR_PCT": 0.001,
            "YIELD_GASOLINE": 0.0,
            "YIELD_DISTILLATE": 1.0,
            "REGION": "Global"
        },
        {
            "GRADE": "Gasoil 500ppm",
            "COMMODITY_TYPE": "PRODUCT",
            "BENCHMARK": "GASOIL",
            "DENSITY_API": 35.5,
            "SULFUR_PCT": 0.05,
            "YIELD_GASOLINE": 0.0,
            "YIELD_DISTILLATE": 1.0,
            "REGION": "Global"
        },
        {
            "GRADE": "Gasoline 92",
            "COMMODITY_TYPE": "PRODUCT",
            "BENCHMARK": "GASOLINE",
            "DENSITY_API": 58.0,
            "SULFUR_PCT": 0.005,
            "YIELD_GASOLINE": 1.0,
            "YIELD_DISTILLATE": 0.0,
            "REGION": "Global"
        },
        {
            "GRADE": "Gasoline 95",
            "COMMODITY_TYPE": "PRODUCT",
            "BENCHMARK": "GASOLINE",
            "DENSITY_API": 57.0,
            "SULFUR_PCT": 0.005,
            "YIELD_GASOLINE": 1.0,
            "YIELD_DISTILLATE": 0.0,
            "REGION": "Global"
        },
        {
            "GRADE": "Jet A1",
            "COMMODITY_TYPE": "PRODUCT",
            "BENCHMARK": "GASOIL",
            "DENSITY_API": 42.0,
            "SULFUR_PCT": 0.10,
            "YIELD_GASOLINE": 0.0,
            "YIELD_DISTILLATE": 1.0,
            "REGION": "Global"
        },
    ]

    df = pd.DataFrame(commodities)
    df["ACTIVE"] = True

    # Save to CSV
    output_path = OUTPUT_DIR / "commodity_master.csv"
    df.to_csv(output_path, index=False)
    print(f"Generated {len(df)} commodity records -> {output_path}")

    return df

if __name__ == "__main__":
    df = generate_commodity_master()
    print("\nSample data:")
    print(df.head(10).to_string())
