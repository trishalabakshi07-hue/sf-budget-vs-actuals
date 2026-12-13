"""Load raw CSV extracts into the RAW schema, all columns as text.

Local stand-in for the Snowflake load. In Snowflake this is:

    create stage raw.datasf_stage;
    put file://data/raw/*.csv @raw.datasf_stage;
    copy into raw.budget from @raw.datasf_stage/budget.csv
        file_format = (type = csv parse_header = true field_optionally_enclosed_by = '"')
        match_by_column_name = case_insensitive;

Everything lands as VARCHAR on purpose: typing happens in staging, where it
is tested, not in the loader, where a bad value would fail silently.
"""
import sys
from pathlib import Path

import duckdb

ROOT = Path(__file__).resolve().parents[1]
DB = ROOT / "sf_bva.duckdb"
FILES = {"budget": "budget.csv", "spending_and_revenue": "spending_and_revenue.csv"}

con = duckdb.connect(str(DB))
con.execute("create schema if not exists raw")
for table, fname in FILES.items():
    path = ROOT / "data" / "raw" / fname
    if not path.exists():
        sys.exit(f"missing {path}")
    con.execute(f"""
        create or replace table raw.{table} as
        select *, current_timestamp as _loaded_at
        from read_csv('{path}', header = true, all_varchar = true)
    """)
    print(table, con.execute(f"select count(*) from raw.{table}").fetchone()[0], "rows")
con.close()
