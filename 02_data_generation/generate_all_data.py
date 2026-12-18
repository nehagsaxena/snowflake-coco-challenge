"""
================================================================================
CRACK MARGIN SENTINEL - MASTER DATA GENERATION SCRIPT
================================================================================
Runs all data generation scripts in the correct order and validates output.

Usage:
    python generate_all_data.py

Output:
    All CSV files will be created in ../data/output/

================================================================================
"""

import subprocess
import sys
from pathlib import Path

# Get the directory containing this script
SCRIPT_DIR = Path(__file__).parent
OUTPUT_DIR = SCRIPT_DIR.parent / "data" / "output"

# Scripts to run in order
SCRIPTS = [
    "01_commodity_master.py",
    "02_limits.py",
    "03_price_curves.py",
    "04_physical_deals.py",
    "05_hedge_trades.py",
    "06_trade_recaps.py",
]

# Expected output files
EXPECTED_FILES = [
    "commodity_master.csv",
    "limits.csv",
    "price_curves.csv",
    "physical_deals.csv",
    "hedge_trades.csv",
    "trade_recaps.csv",
]


def run_script(script_name):
    """Run a single script and return success status."""
    script_path = SCRIPT_DIR / script_name
    print(f"\n{'='*60}")
    print(f"Running: {script_name}")
    print('='*60)

    try:
        result = subprocess.run(
            [sys.executable, str(script_path)],
            cwd=str(SCRIPT_DIR),
            capture_output=True,
            text=True
        )

        if result.returncode == 0:
            print(result.stdout)
            return True
        else:
            print(f"ERROR: {result.stderr}")
            return False
    except Exception as e:
        print(f"ERROR running {script_name}: {e}")
        return False


def validate_output():
    """Check that all expected files were created."""
    print(f"\n{'='*60}")
    print("Validating output files")
    print('='*60)

    all_valid = True
    for filename in EXPECTED_FILES:
        filepath = OUTPUT_DIR / filename
        if filepath.exists():
            size_kb = filepath.stat().st_size / 1024
            print(f"  OK: {filename} ({size_kb:.1f} KB)")
        else:
            print(f"  MISSING: {filename}")
            all_valid = False

    return all_valid


def main():
    """Run all data generation scripts."""
    print("="*60)
    print("CRACK MARGIN SENTINEL - DATA GENERATION")
    print("="*60)

    # Create output directory
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    # Run each script
    success_count = 0
    for script in SCRIPTS:
        if run_script(script):
            success_count += 1
        else:
            print(f"\nWARNING: {script} failed, continuing with remaining scripts...")

    # Validate output
    print(f"\n\nResults: {success_count}/{len(SCRIPTS)} scripts completed successfully")

    if validate_output():
        print("\n" + "="*60)
        print("SUCCESS: All data files generated!")
        print("="*60)
        print(f"\nOutput directory: {OUTPUT_DIR}")
        print("\nNext steps:")
        print("1. Upload CSV files to Snowflake stage:")
        print("   PUT file://path/to/data/output/*.csv @RAW.DATA_STAGE;")
        print("\n2. Run the data loading script:")
        print("   02_data_generation/load_all_data.sql")
        return 0
    else:
        print("\n" + "="*60)
        print("WARNING: Some output files are missing!")
        print("="*60)
        return 1


if __name__ == "__main__":
    sys.exit(main())
