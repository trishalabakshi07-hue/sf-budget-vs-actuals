-- Staging must never drop rows: row counts match raw exactly.
select 'budget' as dataset, r.n as raw_rows, s.n as staged_rows
from (select count(*) as n from {{ source('raw', 'budget') }}) r
cross join (select count(*) as n from {{ ref('stg_budget') }}) s
where r.n <> s.n
union all
select 'actuals', r.n, s.n
from (select count(*) as n from {{ source('raw', 'spending_and_revenue') }}) r
cross join (select count(*) as n from {{ ref('stg_actuals') }}) s
where r.n <> s.n
