# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A dbt project for exploring dbt features against Google BigQuery, using the `dbt-bigquery`
adapter. Python tooling is managed with **uv**; dbt resources live in the standard dbt layout.

- dbt project name: **`bq_explore`** (the name `dbt_bigquery` is reserved by the BigQuery adapter
  and cannot be used as the project name, even though the repo/folder is called `dbt_bigquery`).
- dbt profile name: **`dbt_bigquery`** (defined in `profiles.yml`).

## Environment & commands

Python deps are managed by uv (`pyproject.toml` / `uv.lock`) — always use `uv`, never pip/venv.
dbt is invoked through uv. The repo-local `profiles.yml` is used by exporting `DBT_PROFILES_DIR=.`,
and BigQuery connection details come from env vars (`DBT_BIGQUERY_PROJECT`, `DBT_BIGQUERY_DATASET`,
`DBT_BIGQUERY_LOCATION`).

```bash
# One-time auth for the oauth method in profiles.yml
gcloud auth application-default login

# Install/refresh Python deps (dbt)
uv sync

# All dbt commands need the profile dir + a target BigQuery project/dataset:
export DBT_PROFILES_DIR=.
export DBT_BIGQUERY_PROJECT=<your-gcp-project>
export DBT_BIGQUERY_DATASET=dbt_dev

uv run dbt deps          # install dbt packages from packages.yml -> dbt_packages/
uv run dbt parse         # validate project/graph WITHOUT a warehouse connection
uv run dbt build         # run models + run tests (the main dev loop)
uv run dbt run           # run models only
uv run dbt test          # run tests only
uv run dbt list --resource-type model   # inspect the resolved graph

# Target a subset with --select (run/build/test/list all accept it):
uv run dbt build --select stg_customers          # one model
uv run dbt build --select stg_customers+          # model + everything downstream
uv run dbt build --select staging                 # everything in the staging/ folder
uv run dbt test  --select stg_orders              # tests attached to one model
```

`dbt parse` and `dbt list` work offline; `seed`/`run`/`build`/`test` need real BigQuery credentials
and a reachable dataset. First-time setup loads the CSVs: `uv run dbt seed`, then `uv run dbt build`.

## Architecture

The data source is **seed CSVs** in `seeds/` (jaffle_shop sample: `raw_customers`, `raw_orders`,
`raw_payments`), loaded into BigQuery with `dbt seed`. Column types are pinned in `dbt_project.yml`.
Models are layered (defaults configured per-folder in `dbt_project.yml`):

- **`models/staging/`** — one `stg_<entity>` model per raw table, light renaming/typing only,
  materialized as **views**. They `ref()` the seeds. `stg_orders` sets `event_time='ordered_at'`
  so downstream microbatch models can window it. Docs/tests live in `_staging.yml`.
- **`models/marts/`** — business-facing models, materialized as **tables**. Docs/tests in `_marts.yml`.

Lineage flows seeds → staging → marts; marts `ref()` staging models, never the seeds directly.
`packages.yml` pins `dbt_utils`; run `dbt deps` after changing it.

## Featured dbt capabilities (the point of this repo)

These are deliberately included to learn/showcase modern dbt — keep them working and idiomatic:

- **Microbatch incremental** — `models/marts/fct_orders.sql` uses
  `incremental_strategy='microbatch'` with `event_time`, `begin`, `batch_size='day'`, and BigQuery
  `partition_by` (day). dbt runs one batch per day and replaces partitions. Backfill a window with
  `--event-time-start` / `--event-time-end`.
- **Model contracts + versions** — `dim_customers` in `_marts.yml` has `contract.enforced: true`
  (column names + `data_type`s verified at build). It is versioned: `v1`
  (`dim_customers_v1.sql`, excludes `lifetime_amount_usd`) and `v2` (`dim_customers_v2.sql`, latest).
  Reference a specific version with `ref('dim_customers', v=2)`.
- **Unit tests** — `_marts.yml` `unit_tests:` mocks inputs and asserts the v1 rollup logic. Run with
  `uv run dbt test --select test_dim_customers_v1_order_rollup` (executes against the warehouse).

## Conventions worth keeping

- Generic test arguments must be nested under `arguments:` (dbt 1.11+), e.g. the `relationships`
  and `accepted_values` tests in `_staging.yml`. The older flat form is deprecated.
- Contracts require an explicit BigQuery `data_type` on every column of the contracted model;
  `not_null` is enforced, while `primary_key`/`foreign_key` constraints are informational on BigQuery.
- Never commit real credentials. `profiles.yml` uses `method: oauth` (local ADC) and env vars.
