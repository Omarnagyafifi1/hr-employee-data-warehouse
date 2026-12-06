# HR Employee Data Warehouse

A practice data warehouse project for analyzing employee attrition, workforce distribution, compensation by country, and promotion patterns. The repository contains a SQL Server star-schema DDL, source-data profiling, mock source files, a data dictionary, and model diagrams.

## Business need

HR and leadership teams need a consistent annual view of the workforce to understand where employees work, how compensation varies across countries, where and when people leave, and how promotion events relate to later outcomes. Today, these questions are difficult to answer consistently when employee, payroll, and organizational attributes are spread across source files and change over time.

The warehouse is intended to provide a conformed, analysis-ready employee history that supports:

- Analyzing the causes of employee attrition by year, country, department, job level, employment type, work mode, and (when collected) standardized termination reason.
- Comparing workforce size and employee distribution across countries and organizational groups.
- Comparing average monthly gross salary by country, job level, and year using a common reporting currency.
- Tracking annual hires, terminations, headcount, and workforce composition.
- Studying how promotion events relate to salary changes, retention, performance, and career progression.

These outputs support workforce planning, retention initiatives, compensation reviews, and promotion-policy evaluation. Promotion comparisons are descriptive unless a suitable causal study design and confounder controls are added.

## Scope and grain

**Fact grain: one row per employee per calendar year (Employee × Year).** The composite primary key is `(employee_key, year)` in `dbo.fact_employee_year`.

Each row is intended to capture that employee's annual employment context and measures for the year, including the applicable department, job, employment arrangement, location, salary, bonus, training, leave, rating, and hire/termination indicators.

For consistent reporting, define the annual snapshot rules before loading facts:

- Include an employee-year when the employee was employed for any part of that calendar year.
- Set `headcount = 1` only when the employee is active on the agreed snapshot date (recommended: December 31); otherwise set it to `0`.
- Set `is_hired_this_year = 1` when the hire date falls in the year.
- Set `is_terminated_this_year = 1` when the termination date falls in the year.
- Store `salary` as monthly gross salary in USD. Store `bonus_amount` as annual bonus in USD, calculated as `salary × 12 × bonus_pct / 100` when that is the agreed compensation rule.

The DDL defines the row key and measures, but the source data does not currently provide a complete annual snapshot history. See [Historical-data requirements and limitations](#historical-data-requirements-and-limitations) before interpreting yearly comparisons.

## Analytics and KPI definitions

| Business question | Suggested measure / definition | Important interpretation |
| --- | --- | --- |
| How many employees are in each country? | Sum `headcount`, grouped by year and country | Use the agreed annual snapshot date; country must be historically valid for the fact year. |
| Where is the workforce distributed? | Headcount and share of total by country, region, department, job level, employment type, or work mode | State whether the distribution is year-end or employees active at any time during the year. |
| Where is attrition concentrated? | Sum `is_terminated_this_year` by year and workforce attributes | Count terminations in the year, not current terminated status. |
| What is the annual attrition rate? | Terminations during the year ÷ average opening and closing headcount | Document the denominator convention; handle zero average headcount as undefined. |
| What is average salary by country? | Average employee-level `salary` by year and country | `salary` is monthly gross USD, not local-currency pay or annual compensation. Use one eligible employee-year per person in the selected year. |
| Are promotions followed by salary changes or retention differences? | Compare promotion-year and pre/post-promotion employee-year outcomes | Requires historically accurate salary and role snapshots and reliable promotion event dates; association alone does not establish causation. |

`headcount`, hire flags, and termination flags are additive across employee-year rows when grouped at the correct year. Salary, bonus percentage, experience, and performance rating are non-additive: use appropriate averages or distributions, not sums. Do not sum headcount across multiple years to report a point-in-time workforce total.

## Dimensional model

The physical model is defined in [`creating_physical_model.sql`](creating_physical_model.sql).

![Logical star schema](modeling%20diagram/logical_model_star_schema_v2.png)

| Table | Role |
| --- | --- |
| `dbo.fact_employee_year` | Annual employee facts and measures at Employee × Year grain. |
| `dbo.dim_date` | Calendar year attributes (`year`, `decade`, current-year flag). |
| `dbo.dim_employee` | Employee identifiers and descriptive attributes, including hire, termination, and most recent promotion dates. The current DDL stores one latest row per employee. |
| `dbo.dim_employment` | Employment type and work mode combination. |
| `dbo.dim_department` | Department code and name. |
| `dbo.dim_job` | Job title and job level. |
| `dbo.dim_location` | City, country, country code, region, and local currency. |

The fact references the date, employee, employment, department, job, and location dimensions. Surrogate keys are used for the dimensions except `dim_date`, which uses year as its key. The DDL adds primary keys, foreign keys, uniqueness rules, and selected domain checks.

## Source files

The supplied source data is explicitly described as a **mock dataset for ETL and data-modeling practice**. It is not a production HR or payroll feed.

| File | Purpose |
| --- | --- |
| [`data/MOCK_DATA.txt`](data/MOCK_DATA.txt) | Delimited text source file (CSV-formatted) used by the profiling notebook. |
| [`data/MOCK_DATA.xlsx`](data/MOCK_DATA.xlsx) | Spreadsheet version of the mock employee source. |
| [`data/dataset.xml`](data/dataset.xml) | XML version of the mock employee source. |
| [`data/dataset.xsd`](data/dataset.xsd) | XML schema and source-field documentation. |
| [`data/data_dictionary_.xlsx`](data/data_dictionary_.xlsx) | Workbook containing the source data dictionary, DQ answer key, and suggested model notes. |
| [`data_profiling.ipynb`](data_profiling.ipynb) | Notebook profiling source structure, duplicates, missing values, inconsistent formats, and data-quality issues. |

### Known source characteristics

The profiling notebook reports **10,198 rows, 35 columns, and 10,000 distinct employee IDs** in the text file. The source includes exact duplicate rows and later CDC-style updates for some employee IDs. The data dictionary recommends deduplicating exact repeats and using `updated_at` to identify updates; simply retaining the latest version is appropriate only when current-state reporting is sufficient.

Other source quirks documented in the XSD/data dictionary include:

- `age` actually contains a birth date; date formats vary between source files.
- `salary` is text with a dollar sign and represents monthly gross salary in USD.
- `countyr` is a misspelled country-name field and should be conformed to `country` during ingestion.
- Country currency is descriptive metadata; it does not change the USD basis of `salary`.
- Gender representations, casing, and whitespace vary across files; some department codes and job titles also contain text noise.
- Some records contain malformed email/phone values, orphan manager references, date inconsistencies, conflicting active/status flags, and extreme experience/training values.
- Empty termination, promotion, manager, and performance-rating fields can be legitimate nulls depending on the business meaning. Do not blanket-impute them.

The notebook is a profiling aid, not an ETL pipeline. It does not load or transform the SQL Server warehouse.

## Data-quality and loading approach

Recommended processing sequence for a future ETL implementation:

1. Land each source unchanged and retain source name, load timestamp, and source row identifier.
2. Parse the text, XLSX, and XML representations into consistent types; rename `age` to `birth_date` and `countyr` to `country`.
3. Remove exact duplicate records while keeping an auditable record of discarded duplicates.
4. Use `updated_at` as the CDC ordering field. Preserve prior versions or change events when historical analysis is required; do not overwrite the only copy of a prior state.
5. Standardize dates, currency text, codes, casing, whitespace, gender values, and reference data before dimension/fact loading.
6. Apply cross-field and domain checks, including hire/termination ordering, status/active consistency, valid rating ranges, and manager referential integrity.
7. Keep valid nulls distinct from missing or invalid values. Quarantine or flag rejected records and populate `dq_issue` where applicable.
8. Load dimensions before facts, resolve unknown members consistently, and enforce the declared foreign keys.
9. Reconcile source counts, distinct employees, annual employee coverage, and KPI totals after each load.

## Historical-data requirements and limitations

The requested annual grain and promotion analysis require historical states. The supplied mock source contains current employee records and a limited set of CDC-style updates; it does not establish a complete annual history for every employee's salary, country, department, job, employment arrangement, or performance rating.

The source files also do not contain an explicit termination-reason field. They can support descriptive attrition patterns using the available employee attributes, but direct analysis of why employees leave requires adding a standardized exit-reason field (and its collection and quality rules) to the source and warehouse.

The current DDL also defines `dim_employee` as a single latest row per employee (`UNIQUE(employee_id)`). Consequently:

- A current-state source row cannot by itself establish accurate historical annual salary or organizational attributes.
- A single `last_promotion_date` records only the most recent promotion, not a complete promotion-event history.
- The source rating is described as the last review and has no review-year history, so it cannot support a year-over-year rating trend.
- Applying the current employee state to every year would create misleading historical comparisons.

Before publishing historical KPIs, obtain effective-dated snapshots or complete change events from HRIS/payroll. Retain salary, country, department, job, employment status, and other changing attributes as of each fact year. A production version should consider a full promotion-event fact (or a complete promotion history) and an SCD Type 2 employee dimension with effective dates and a current-row indicator. Validate whether the existing fact and dimension design captures all required historical state before treating the DDL as production-ready.

The SQL comment estimates roughly 96,000 fact rows, but the repository contains no ETL/load script that generates those rows. This is a design estimate, not a verified loaded row count.

## Run the project

### 1. Profile the mock source

Use Python with Jupyter and pandas installed, start Jupyter from the repository root, then open `data_profiling.ipynb`:

```bash
python -m pip install pandas jupyter
jupyter notebook data_profiling.ipynb
```

### 2. Create the SQL Server tables

Create or select a SQL Server database, connect to it, then execute [`creating_physical_model.sql`](creating_physical_model.sql) in SQL Server Management Studio or with `sqlcmd`:

```bash
sqlcmd -S <server> -d <database> -E -i "creating_physical_model.sql"
```

The script creates the tables in the connected database. It does not create the database, insert seed data, transform source rows, or implement an ETL process. It uses SQL Server `GO` batch separators and should be run with a SQL Server-compatible client. Re-running it against a database where these objects already exist will fail because the script does not drop or alter existing tables.

## Repository layout

```text
.
├── README.md
├── creating_physical_model.sql
├── data_profiling.ipynb
├── data/
│   ├── MOCK_DATA.txt
│   ├── MOCK_DATA.xlsx
│   ├── data_dictionary_.xlsx
│   ├── dataset.xml
│   └── dataset.xsd
└── modeling diagram/
    ├── Conceptual Model.drawio.png
    ├── logical_model_star_schema_v2.png
    └── Screenshot 2026-12-06 045515.png
```

## Suggested next steps

- Implement staging and ETL with CDC/effective-date preservation.
- Define and validate the official year-end headcount and attrition-rate conventions with HR stakeholders.
- Add a complete promotion event history and time-aware salary/role snapshots.
- Add repeatable data-quality checks and load reconciliation.
- Connect a BI layer and build annual attrition, country workforce, compensation, and promotion-analysis views.
