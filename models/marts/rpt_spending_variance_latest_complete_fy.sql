-- Answers: "Which departments are the most over or under their SPENDING budget
-- in the most recent complete fiscal year?"
-- Scope: annual operating only. Multi-year project/grant budgets, transfers
-- between funds, and spending outside the annual budget (trust funds, related
-- agencies) would otherwise dominate the ranking with variances that are not overruns.
-- Ranked both by dollars and by percent, because a $5M overrun at Public Health
-- and a $5M overrun at the Controller's Office mean very different things.

with latest as (
    select max(fiscal_year) as fiscal_year
    from {{ ref('int_fiscal_years') }}
    where is_complete
)

select
    d.fiscal_year,
    d.department_code,
    d.department_name,
    d.budget_amount,
    d.actual_amount,
    d.variance_amount,
    d.pct_of_budget_used,
    case when d.variance_amount > 0 then 'Over budget' else 'Under or on budget' end as status,
    rank() over (order by d.variance_amount desc)                   as rank_most_over_dollars,
    rank() over (order by d.variance_amount asc)                    as rank_most_under_dollars,
    rank() over (order by d.pct_of_budget_used desc nulls last)     as rank_most_over_pct
from {{ ref('mart_department_budget_vs_actuals') }} d
inner join latest using (fiscal_year)
where d.revenue_or_spending = 'Spending'
  and d.budget_scope = 'Annual operating'   -- like-for-like: annual appropriation vs that year's spend
  and d.budget_amount > 0
