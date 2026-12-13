"""Generate SAMPLE raw extracts shaped like the two DataSF datasets.

The real files (Budget xdgd-c79v, Spending and Revenue bpnb-jwfb) should be
downloaded as CSV and dropped into data/raw/ with the same file names. This
script only exists so the project runs end to end without network access.

The sample deliberately includes the messiness the staging layer must handle:
  * fiscal_year stored as text, sometimes with whitespace
  * codes with stray whitespace / lower case
  * blank codes and names
  * a department renamed between fiscal years (same code, new name)
  * an incomplete current fiscal year in actuals
"""
import csv
import random
from pathlib import Path

random.seed(42)
OUT = Path(__file__).resolve().parents[1] / "data" / "raw"
OUT.mkdir(parents=True, exist_ok=True)

FYS = [2022, 2023, 2024, 2025, 2026, 2027]   # FY2027 = Jul 2026 - Jun 2027 (in progress)
CURRENT_FY = 2027
AS_OF = "2026-12-05T00:00:00"

ORG = [  # org_group_code, org_group, dept_code, dept, [(program_code, program)]
    ("01", "Public Protection", "POL", "Police", [("PAA", "Patrol"), ("PAB", "Investigations")]),
    ("01", "Public Protection", "FIR", "Fire Department", [("FAA", "Operations"), ("FAB", "Prevention")]),
    ("02", "Public Works, Transportation & Commerce", "DPW", "Public Works", [("WAA", "Street Cleaning"), ("WAB", "Building Repair")]),
    ("02", "Public Works, Transportation & Commerce", "MTA", "Municipal Transportation Agency", [("MAA", "Transit Service"), ("MAB", "Parking & Traffic")]),
    ("03", "Human Welfare & Neighborhood Development", "HSA", "Human Services Agency", [("HAA", "Family & Children"), ("HAB", "Aging & Adult")]),
    ("04", "Community Health", "DPH", "Public Health", [("DAA", "Hospital Services"), ("DAB", "Population Health")]),
    ("05", "Culture & Recreation", "REC", "Recreation & Park", [("RAA", "Park Maintenance"), ("RAB", "Recreation Programs")]),
    ("06", "General Administration & Finance", "CON", "Controller", [("CAA", "Accounting"), ("CAB", "City Services Auditor")]),
]
RENAMED = {"HSA": {2022: "Human Services", 2023: "Human Services"}}  # renamed in FY2024

SPEND_ACCTS = [  # character_code, character, object_code, object, sub_object_code, sub_object, share
    ("501", "Salaries", "5010", "Permanent Salaries", "501010", "Perm Salaries-Misc-Regular", 0.45),
    ("513", "Mandatory Fringe Benefits", "5130", "Retirement", "513010", "Retire City Misc", 0.18),
    ("520", "Non Personnel Services", "5210", "Professional & Specialized Svcs", "521010", "Other Prof Svcs", 0.20),
    ("540", "Materials & Supplies", "5400", "Materials & Supplies", "540000", "Materials & Supplies-Budget", 0.07),
    ("060", "Capital Outlay", "0600", "Capital Projects", "060010", "Facilities Maintenance", 0.10),
]
REV_ACCTS = [
    ("460", "Charges for Services", "4600", "General Government Svc Charges", "460110", "Svc Charges-Other", 0.6),
    ("445", "Intergovernmental Rev-State", "4450", "State-Health/Welfare Sharing", "445210", "Health/Mental Health Realign", 0.4),
]
FUNDS = [  # fund_type_code, fund_type, fund_code, fund, fund_category_code, fund_category, share
    ("GF", "General Fund", "10000", "General Fund", "1", "Operating", 0.7),
    ("SR", "Special Revenue Funds", "11000", "SR Grants", "2", "Grants", 0.2),
    ("CP", "Capital Project Funds", "15000", "CP General Capital", "3", "Capital", 0.1),
]
DEPT_SIZE = {"POL": 700, "FIR": 500, "DPW": 350, "MTA": 1400, "HSA": 1100, "DPH": 2900, "REC": 230, "CON": 80}
DEPT_BEHAVIOR = {"POL": 1.06, "FIR": 1.03, "DPW": 0.93, "MTA": 0.97, "HSA": 0.88, "DPH": 1.01, "REC": 0.95, "CON": 0.99}

COLS_COMMON = [
    "fiscal_year", "revenue_or_spending", "related_govt_units",
    "organization_group_code", "organization_group", "department_code", "department",
    "program_code", "program", "character_code", "character", "object_code", "object",
    "sub_object_code", "sub_object", "fund_type_code", "fund_type", "fund_code", "fund",
    "fund_category_code", "fund_category",
]


def messy_code(code):
    r = random.random()
    if r < 0.05:
        return f" {code} "
    if r < 0.08:
        return code.lower()
    return code


def rows():
    budget, actual = [], []
    for fy in FYS:
        growth = 1.04 ** (fy - 2022)
        for og_code, og, d_code, d_name, programs in ORG:
            name = RENAMED.get(d_code, {}).get(fy, d_name)
            for p_code, p_name in programs:
                for rs, accts in (("Spending", SPEND_ACCTS), ("Revenue", REV_ACCTS)):
                    for ch_c, ch, ob_c, ob, so_c, so, a_share in accts:
                        for ft_c, ft, f_c, f, fc_c, fc, f_share in FUNDS:
                            base = DEPT_SIZE[d_code] * 1e6 / len(programs) * a_share * f_share * growth
                            if rs == "Revenue":
                                base *= 0.35
                            bud = round(base * random.uniform(0.97, 1.03), 2)
                            ratio = DEPT_BEHAVIOR[d_code] if rs == "Spending" else random.uniform(0.9, 1.1)
                            act = bud * ratio * random.uniform(0.97, 1.03)
                            if fy == CURRENT_FY:
                                act *= 5 / 12            # only ~5 months closed
                            common = {
                                "fiscal_year": f"{fy}" if random.random() > 0.05 else f" {fy} ",
                                "revenue_or_spending": rs,
                                "related_govt_units": "No",
                                "organization_group_code": og_code, "organization_group": og,
                                "department_code": messy_code(d_code), "department": name,
                                "program_code": messy_code(p_code), "program": p_name,
                                "character_code": ch_c, "character": ch,
                                "object_code": ob_c, "object": ob,
                                "sub_object_code": so_c, "sub_object": so,
                                "fund_type_code": ft_c, "fund_type": ft,
                                "fund_code": f_c, "fund": f,
                                "fund_category_code": fc_c, "fund_category": fc,
                            }
                            budget.append({**common, "budget": f"{bud:.2f}", "data_as_of": AS_OF, "data_loaded_at": AS_OF})
                            # actuals arrive as several journal-level rows per chartfield
                            n = random.randint(2, 4)
                            parts = [random.random() for _ in range(n)]
                            for p in parts:
                                actual.append({**common, "amount": f"{act * p / sum(parts):.2f}",
                                               "data_as_of": AS_OF, "data_loaded_at": AS_OF})
    # dirty rows: blank program code / name, unbudgeted actual, reversal
    actual.append({**actual[0], "program_code": "", "program": "", "amount": "1250.00"})
    actual.append({**actual[5], "amount": "-3400.00"})
    return budget, actual


def write(path, cols, data):
    with open(path, "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=cols)
        w.writeheader()
        w.writerows(data)


if __name__ == "__main__":
    b, a = rows()
    write(OUT / "budget.csv", COLS_COMMON + ["budget", "data_as_of", "data_loaded_at"], b)
    write(OUT / "spending_and_revenue.csv", COLS_COMMON + ["amount", "data_as_of", "data_loaded_at"], a)
    print(f"budget rows={len(b)}  actual rows={len(a)}  -> {OUT}")
