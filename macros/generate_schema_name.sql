{#
  Schema naming per target:
  * snowflake (production) and duckdb (local / CI): clean names STAGING, INTERMEDIATE, MARTS.
  * any other target, e.g. dev: prefixed with the developer's schema, e.g. DEV_TRISHA_MARTS,
    so a developer's build can never overwrite the production models.
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- elif target.name in ['snowflake', 'duckdb'] -%}
        {{ custom_schema_name | trim }}
    {%- else -%}
        {{ target.schema }}_{{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
