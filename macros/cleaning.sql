{#
  Small cleaning helpers shared by both staging models, so budget and actuals
  are cleaned by exactly the same rules.
#}

{# Trim, upper-case, and turn blanks into an explicit 'UNASSIGNED' code.
   Keeping a visible bucket (instead of NULL) means no dollars silently drop
   out of joins or roll-ups, which the tie-out tests rely on. #}
{% macro clean_code(col) -%}
    coalesce(nullif(upper(trim({{ col }})), ''), 'UNASSIGNED')
{%- endmacro %}

{% macro clean_name(col) -%}
    coalesce(nullif(trim({{ col }}), ''), 'Unassigned')
{%- endmacro %}

{# Money arrives as text; strip thousands separators and cast exactly. #}
{% macro clean_amount(col) -%}
    cast(nullif(replace(trim({{ col }}), ',', ''), '') as decimal(18, 2))
{%- endmacro %}

{# San Francisco FY runs Jul 1 - Jun 30 and is named for the year it ends. #}
{% macro fiscal_year_of(date_expr) -%}
    (extract(year from {{ date_expr }}) + case when extract(month from {{ date_expr }}) >= 7 then 1 else 0 end)
{%- endmacro %}
