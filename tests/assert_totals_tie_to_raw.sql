-- TIE-OUT: budget and actual totals in the final models must equal the raw
-- source totals, per fiscal year and revenue/spending, for every in-scope year.
-- Raw amounts are summed straight from the RAW tables (independent of the
-- staging logic), so a bug in cleaning, joins or dimensions shows up here.
-- Returns rows only when something does not tie.

with fy as (
    select fiscal_year from {{ ref('int_fiscal_years') }}
),

raw_budget as (
    select cast(trim(fiscal_year) as integer) as fiscal_year,
           lower(trim(revenue_or_spending))   as side,
           sum(cast(replace(trim(budget), ',', '') as decimal(18, 2))) as raw_budget
    from {{ source('raw', 'budget') }}
    group by 1, 2
),

raw_actual as (
    select cast(trim(fiscal_year) as integer) as fiscal_year,
           lower(trim(revenue_or_spending))   as side,
           sum(cast(replace(trim(amount), ',', '') as decimal(18, 2))) as raw_actual
    from {{ source('raw', 'spending_and_revenue') }}
    group by 1, 2
),

raw_totals as (
    select coalesce(b.fiscal_year, a.fiscal_year) as fiscal_year,
           coalesce(b.side, a.side)               as side,
           coalesce(b.raw_budget, 0)              as raw_budget,
           coalesce(a.raw_actual, 0)              as raw_actual
    from raw_budget b
    full outer join raw_actual a on a.fiscal_year = b.fiscal_year and a.side = b.side
    where coalesce(b.fiscal_year, a.fiscal_year) in (select fiscal_year from fy)
),

fact_totals as (
    select fiscal_year, lower(revenue_or_spending) as side,
           sum(budget_amount) as model_budget, sum(actual_amount) as model_actual
    from {{ ref('fct_budget_vs_actuals') }}
    group by 1, 2
),

mart_totals as (
    select fiscal_year, lower(revenue_or_spending) as side,
           sum(budget_amount) as mart_budget, sum(actual_amount) as mart_actual
    from {{ ref('mart_department_budget_vs_actuals') }}
    group by 1, 2
)

select r.*, f.model_budget, f.model_actual, m.mart_budget, m.mart_actual
from raw_totals r
left join fact_totals f on f.fiscal_year = r.fiscal_year and f.side = r.side
left join mart_totals m on m.fiscal_year = r.fiscal_year and m.side = r.side
where abs(r.raw_budget - coalesce(f.model_budget, 0)) > {{ var('tie_out_tolerance') }}
   or abs(r.raw_actual - coalesce(f.model_actual, 0)) > {{ var('tie_out_tolerance') }}
   or abs(r.raw_budget - coalesce(m.mart_budget, 0))  > {{ var('tie_out_tolerance') }}
   or abs(r.raw_actual - coalesce(m.mart_actual, 0))  > {{ var('tie_out_tolerance') }}
