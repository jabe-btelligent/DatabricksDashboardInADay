-- Use the folder's schema as-is (bronze, silver, gold). dbt's default would combine it with the
-- schema of the profile (gold_silver, ...).
{% macro generate_schema_name(custom_schema_name, node) -%}
    {{ (custom_schema_name or target.schema) | trim }}
{%- endmacro %}
