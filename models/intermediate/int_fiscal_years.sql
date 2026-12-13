-- Fiscal year calendar: which years are in scope and which are complete.
-- "Current" FY is derived from the latest data_as_of in the actuals feed,
-- not from the server clock, so reruns of old snapshots stay correct.

with as_of as (
    select max(data_as_of) as data_as_of from {{ ref('stg_actuals') }}
),

current_fy as (
    select cast({{ fiscal_year_of('data_as_of') }} as integer) as current_fiscal_year, data_as_of
    from as_of
),

years as (
    select distinct fiscal_year from {{ ref('int_chartfield_lines') }}
)

select
    y.fiscal_year,
    c.current_fiscal_year,
    y.fiscal_year <  c.current_fiscal_year                 as is_complete,
    y.fiscal_year =  c.current_fiscal_year                 as is_current,
    c.data_as_of                                           as actuals_as_of
from years y
cross join current_fy c
where y.fiscal_year between c.current_fiscal_year - {{ var('fiscal_years_to_keep') }} + 1
                        and c.current_fiscal_year
