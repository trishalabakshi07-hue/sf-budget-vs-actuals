-- Variance and percent-used are computed consistently on every row.
select *
from {{ ref('fct_budget_vs_actuals') }}
where abs(variance_amount - (actual_amount - budget_amount)) > 0.001
   or (budget_amount <> 0 and abs(pct_of_budget_used - actual_amount / budget_amount) > 0.000001)
   or (budget_amount = 0 and pct_of_budget_used is not null)
