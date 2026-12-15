# Keep the FROM line that `astro dev init` generated for you (it pins the current
# Astro Runtime for Airflow 3); only the RUN block below is specific to this project.
FROM astrocrpublic.azurecr.io/runtime:3.1-latest

# dbt gets its own virtual environment so its dependencies never clash with Airflow's.
RUN python -m venv /usr/local/airflow/dbt_venv && \
    /usr/local/airflow/dbt_venv/bin/pip install --no-cache-dir "dbt-snowflake>=1.11,<1.12"
