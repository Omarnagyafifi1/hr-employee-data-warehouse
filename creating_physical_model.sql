CREATE TABLE dbo.dim_date (
    [year]           SMALLINT  NOT NULL,           -- natural key, never changes
    decade           CHAR(5)   NOT NULL,           -- e.g. '2020s'
    is_current_year  BIT       NOT NULL DEFAULT 0,
    CONSTRAINT PK_dim_date PRIMARY KEY CLUSTERED ([year])
);
GO

/* ---------- 2) dim_employee (one row per employee, latest version) ---------- */
CREATE TABLE dbo.dim_employee (
    employee_key         INT IDENTITY(1,1) NOT NULL,   -- surrogate key
    employee_id          INT           NOT NULL,       -- business key (source id)
    employee_code        CHAR(10)      NOT NULL,       -- EMP-000001
    first_name           NVARCHAR(100) NOT NULL,
    last_name            NVARCHAR(100) NOT NULL,
    email                NVARCHAR(255) NOT NULL,       -- bad formats flagged in dq_issue
    phone                NVARCHAR(30)  NOT NULL DEFAULT 'Unknown',
    gender               VARCHAR(7)    NOT NULL DEFAULT 'Unknown',
    birth_date           DATE          NOT NULL,       -- from source column "age"
    education_level      VARCHAR(20)   NOT NULL DEFAULT 'Unknown',
    hire_date            DATE          NOT NULL,
    termination_date     DATE          NULL,           -- NULL = still employed (legit null)
    last_promotion_date  DATE          NULL,           -- NULL = never promoted (legit null)
    hire_year            SMALLINT      NOT NULL,
    termination_year     SMALLINT      NULL,
    employment_status    VARCHAR(10)   NOT NULL,       -- current status
    is_active            BIT           NOT NULL,       -- derived from employment_status
    record_source        VARCHAR(20)   NOT NULL,
    dq_issue             VARCHAR(100)  NULL,           -- NULL = row passed all checks
    CONSTRAINT PK_dim_employee PRIMARY KEY CLUSTERED (employee_key),
    CONSTRAINT UQ_dim_employee_id   UNIQUE (employee_id),
    CONSTRAINT UQ_dim_employee_code UNIQUE (employee_code),
    CONSTRAINT CK_dim_employee_gender CHECK (gender IN ('M','F','Unknown')),
    CONSTRAINT CK_dim_employee_edu CHECK (education_level IN
        ('High School','Diploma','Bachelor','Master','PhD','Unknown')),
    CONSTRAINT CK_dim_employee_status CHECK (employment_status IN
        ('Active','On Leave','Terminated')),
    CONSTRAINT CK_dim_employee_source CHECK (record_source IN
        ('HRIS','PAYROLL','LEGACY_ERP'))
);
GO

/* ---------- 3) dim_employment (junk dimension, 16 rows: 4 types x 4 work modes incl. Unknown) ---------- */
CREATE TABLE dbo.dim_employment (
    employment_key   INT IDENTITY(1,1) NOT NULL,
    employment_type  VARCHAR(12) NOT NULL,
    work_mode        VARCHAR(10) NOT NULL DEFAULT 'Unknown',
    CONSTRAINT PK_dim_employment PRIMARY KEY CLUSTERED (employment_key),
    CONSTRAINT UQ_dim_employment UNIQUE (employment_type, work_mode),
    CONSTRAINT CK_dim_employment_type CHECK (employment_type IN
        ('Full-Time','Part-Time','Contract','Internship')),
    CONSTRAINT CK_dim_employment_mode CHECK (work_mode IN
        ('Onsite','Hybrid','Remote','Unknown'))
);
GO

/* ---------- 4) dim_department (12 rows) ---------- */
CREATE TABLE dbo.dim_department (
    department_key   INT IDENTITY(1,1) NOT NULL,
    department_code  CHAR(3)     NOT NULL,           -- business key, UPPER + TRIM
    department_name  VARCHAR(50) NOT NULL,
    CONSTRAINT PK_dim_department PRIMARY KEY CLUSTERED (department_key),
    CONSTRAINT UQ_dim_department_code UNIQUE (department_code)
);
GO

/* ---------- 5) dim_job (about 97 rows) ---------- */
CREATE TABLE dbo.dim_job (
    job_key    INT IDENTITY(1,1) NOT NULL,
    job_title  VARCHAR(100) NOT NULL,
    job_level  VARCHAR(10)  NOT NULL,
    CONSTRAINT PK_dim_job PRIMARY KEY CLUSTERED (job_key),
    CONSTRAINT UQ_dim_job_title UNIQUE (job_title),
    CONSTRAINT CK_dim_job_level CHECK (job_level IN
        ('Intern','Junior','Mid','Senior','Lead','Manager','Director','Executive'))
);
GO

/* ---------- 6) dim_location (flat: city > country > region) ---------- */
CREATE TABLE dbo.dim_location (
    location_key    INT IDENTITY(1,1) NOT NULL,
    city            NVARCHAR(100) NOT NULL DEFAULT 'Unknown',   -- accents kept (UTF-16)
    country         NVARCHAR(100) NOT NULL,                     -- source column "countyr"
    country_code    CHAR(2)       NOT NULL,                     -- ISO 3166-1 alpha-2
    region          VARCHAR(20)   NOT NULL,
    local_currency  CHAR(3)       NOT NULL,                     -- ISO 4217
    CONSTRAINT PK_dim_location PRIMARY KEY CLUSTERED (location_key),
    CONSTRAINT UQ_dim_location UNIQUE (city, country),          -- same city name can exist in 2 countries
    CONSTRAINT CK_dim_location_region CHECK (region IN
        ('Africa','Asia','Europe','North America','South America','Oceania','Antarctica'))
);
GO

/* ---------- 7) fact_employee_year (about 96,000 rows) ---------- */
CREATE TABLE dbo.fact_employee_year (
    /* keys */
    employee_key        INT      NOT NULL,
    [year]              SMALLINT NOT NULL,
    employment_key      INT      NOT NULL,
    department_key      INT      NOT NULL,
    job_key             INT      NOT NULL,
    location_key        INT      NOT NULL,

    /* additive measures */
    salary              DECIMAL(10,2) NOT NULL,         -- monthly gross, USD
    bonus_amount        DECIMAL(12,2) NOT NULL,         -- annual = salary * 12 * bonus_pct / 100
    training_hours      SMALLINT      NOT NULL,
    leave_days_taken    TINYINT       NOT NULL,
    headcount           TINYINT       NOT NULL DEFAULT 1,
    is_hired_this_year       TINYINT  NOT NULL DEFAULT 0,   -- TINYINT (not BIT) so SUM() works
    is_terminated_this_year  TINYINT  NOT NULL DEFAULT 0,

    /* non-additive measures (use AVG only) */
    bonus_pct           DECIMAL(5,2)  NOT NULL,         -- negatives are flagged, not rejected
    performance_rating  TINYINT       NULL,             -- NULL = tenure < 180 days (legit null)
    years_experience    TINYINT       NOT NULL,

    CONSTRAINT PK_fact_employee_year PRIMARY KEY CLUSTERED (employee_key, [year]),
    CONSTRAINT FK_fact_employee   FOREIGN KEY (employee_key)   REFERENCES dbo.dim_employee   (employee_key),
    CONSTRAINT FK_fact_date       FOREIGN KEY ([year])         REFERENCES dbo.dim_date       ([year]),
    CONSTRAINT FK_fact_employment FOREIGN KEY (employment_key) REFERENCES dbo.dim_employment (employment_key),
    CONSTRAINT FK_fact_department FOREIGN KEY (department_key) REFERENCES dbo.dim_department (department_key),
    CONSTRAINT FK_fact_job        FOREIGN KEY (job_key)        REFERENCES dbo.dim_job        (job_key),
    CONSTRAINT FK_fact_location   FOREIGN KEY (location_key)   REFERENCES dbo.dim_location   (location_key),
    CONSTRAINT CK_fact_rating CHECK (performance_rating BETWEEN 1 AND 5),
    CONSTRAINT CK_fact_flags  CHECK (is_hired_this_year IN (0,1) AND is_terminated_this_year IN (0,1))
);