-- ============================================================================
-- Attendence Mark — Complete Supabase PostgreSQL Schema & Storage Bucket Setup
-- ============================================================================
-- Run this script once in your Supabase Dashboard:
--   SQL Editor -> New query -> Paste entire file -> Run
--
-- Project: https://mnwglrukhxqttxrdftav.supabase.co
-- Storage Bucket: attendence-mark-files
--   Folders stored inside bucket:
--     - company-logos/
--     - profile-photos/
--     - salary-slips/
--     - backups/
-- ============================================================================

-- 1. Organization & Payroll Policy Settings (Singleton row id = 1)
CREATE TABLE IF NOT EXISTS public.company_settings (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  company_name TEXT NOT NULL DEFAULT 'Attendence Mark',
  company_address TEXT NOT NULL DEFAULT '',
  logo_path TEXT,
  weekly_off_days TEXT NOT NULL DEFAULT '[7]',
  paid_leaves_per_month INTEGER NOT NULL DEFAULT 4 CHECK (paid_leaves_per_month BETWEEN 0 AND 31),
  payable_days_mode TEXT NOT NULL DEFAULT 'calendar_days',
  absent_deduction_mode TEXT NOT NULL DEFAULT 'deduct_directly',
  pf_deduction_basis TEXT NOT NULL DEFAULT 'total_salary',
  default_pt_amount DOUBLE PRECISION NOT NULL DEFAULT 200.0 CHECK (default_pt_amount >= 0),
  pf_enabled INTEGER NOT NULL DEFAULT 1 CHECK (pf_enabled IN (0, 1)),
  pf_rate_percent DOUBLE PRECISION NOT NULL DEFAULT 12.0 CHECK (pf_rate_percent >= 0),
  pf_wage_cap DOUBLE PRECISION NOT NULL DEFAULT 15000.0 CHECK (pf_wage_cap >= 0),
  pf_cap_enabled INTEGER NOT NULL DEFAULT 1 CHECK (pf_cap_enabled IN (0, 1)),
  bonus_enabled INTEGER NOT NULL DEFAULT 0 CHECK (bonus_enabled IN (0, 1)),
  default_bonus_amount DOUBLE PRECISION NOT NULL DEFAULT 0.0 CHECK (default_bonus_amount >= 0),
  fixed_office_timing_enabled INTEGER NOT NULL DEFAULT 0 CHECK (fixed_office_timing_enabled IN (0, 1)),
  office_start_minutes INTEGER,
  out_reminder_hours INTEGER NOT NULL DEFAULT 10,
  sync_endpoint TEXT NOT NULL DEFAULT '',
  supabase_url TEXT NOT NULL DEFAULT 'https://mnwglrukhxqttxrdftav.supabase.co',
  supabase_anon_key TEXT NOT NULL DEFAULT 'sb_publishable_pmAA3PQ1vEXE3vJAeshIWw_mlVtDtDr',
  supabase_bucket TEXT NOT NULL DEFAULT 'attendence-mark-files',
  last_synced_at TEXT,
  updated_at TEXT NOT NULL DEFAULT to_char(timezone('UTC', now()), 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
);

-- 2. Employees & Admins (Zero dummy records seeded)
CREATE TABLE IF NOT EXISTS public.employees (
  id TEXT PRIMARY KEY,
  employee_code TEXT NOT NULL UNIQUE,
  full_name TEXT NOT NULL,
  email TEXT NOT NULL DEFAULT '',
  phone TEXT NOT NULL DEFAULT '',
  address TEXT NOT NULL DEFAULT '',
  department TEXT NOT NULL,
  designation TEXT NOT NULL,
  role TEXT NOT NULL CHECK (role IN ('admin', 'employee')),
  password_hash TEXT NOT NULL,
  password_salt TEXT NOT NULL,
  recovery_pin_hash TEXT NOT NULL,
  photo_path TEXT,
  joined_date TEXT NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'synced'
);

-- 3. Attendance Punch Sessions (Supports multiple IN/OUT sessions per day)
CREATE TABLE IF NOT EXISTS public.attendance_sessions (
  id TEXT PRIMARY KEY,
  employee_id TEXT NOT NULL REFERENCES public.employees (id) ON DELETE CASCADE,
  work_date TEXT NOT NULL,
  in_time TEXT NOT NULL,
  out_time TEXT,
  duration_seconds INTEGER NOT NULL DEFAULT 0 CHECK (duration_seconds >= 0),
  is_manual_correction INTEGER NOT NULL DEFAULT 0 CHECK (is_manual_correction IN (0, 1)),
  notes TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'synced'
);

-- Database-level guard preventing duplicate open IN punches per employee
CREATE UNIQUE INDEX IF NOT EXISTS idx_attendance_one_open
  ON public.attendance_sessions (employee_id)
  WHERE out_time IS NULL;

CREATE INDEX IF NOT EXISTS idx_attendance_emp_date
  ON public.attendance_sessions (employee_id, work_date);

-- 4. Attendance Day Overrides (Absent/Present manual status edits)
CREATE TABLE IF NOT EXISTS public.attendance_day_overrides (
  id TEXT PRIMARY KEY,
  employee_id TEXT NOT NULL REFERENCES public.employees (id) ON DELETE CASCADE,
  work_date TEXT NOT NULL,
  override_status TEXT NOT NULL,
  reason TEXT NOT NULL,
  updated_by TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'synced',
  UNIQUE (employee_id, work_date)
);

CREATE INDEX IF NOT EXISTS idx_day_overrides_emp
  ON public.attendance_day_overrides (employee_id);

-- 5. Leave Requests
CREATE TABLE IF NOT EXISTS public.leave_requests (
  id TEXT PRIMARY KEY,
  employee_id TEXT NOT NULL REFERENCES public.employees (id) ON DELETE CASCADE,
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  total_days INTEGER NOT NULL,
  paid_days INTEGER NOT NULL,
  unpaid_days INTEGER NOT NULL,
  reason TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('pending', 'approved', 'rejected')),
  reviewed_by TEXT,
  reviewed_at TEXT,
  review_note TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'synced'
);

CREATE INDEX IF NOT EXISTS idx_leave_requests_emp
  ON public.leave_requests (employee_id, status);

-- 6. Editable Salary Structures per Employee
CREATE TABLE IF NOT EXISTS public.salary_structures (
  id TEXT PRIMARY KEY,
  employee_id TEXT NOT NULL UNIQUE REFERENCES public.employees (id) ON DELETE CASCADE,
  basic_salary DOUBLE PRECISION NOT NULL,
  hra DOUBLE PRECISION NOT NULL,
  other_allowances DOUBLE PRECISION NOT NULL,
  pt_amount DOUBLE PRECISION NOT NULL DEFAULT 200.0,
  pf_enabled INTEGER NOT NULL DEFAULT 1 CHECK (pf_enabled IN (0, 1)),
  pf_rate_percent DOUBLE PRECISION NOT NULL DEFAULT 12.0,
  pf_wage_cap DOUBLE PRECISION NOT NULL DEFAULT 15000.0,
  pf_cap_enabled INTEGER NOT NULL DEFAULT 1 CHECK (pf_cap_enabled IN (0, 1)),
  pf_custom_amount DOUBLE PRECISION,
  bonus_enabled INTEGER NOT NULL DEFAULT 0 CHECK (bonus_enabled IN (0, 1)),
  bonus_amount DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  updated_at TEXT NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'synced'
);

-- 7. Dynamic Custom Salary Components
CREATE TABLE IF NOT EXISTS public.salary_components (
  id TEXT PRIMARY KEY,
  employee_id TEXT NOT NULL REFERENCES public.employees (id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  type TEXT NOT NULL CHECK (type IN ('earning', 'deduction')),
  calc_mode TEXT NOT NULL CHECK (calc_mode IN ('fixed', 'percent_of_basic', 'percent_of_gross')),
  amount_or_percent DOUBLE PRECISION NOT NULL,
  is_enabled INTEGER NOT NULL DEFAULT 1 CHECK (is_enabled IN (0, 1)),
  sort_order INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'synced'
);

CREATE INDEX IF NOT EXISTS idx_salary_components_emp
  ON public.salary_components (employee_id, sort_order);

-- 8. Generated Monthly Salary Slips
CREATE TABLE IF NOT EXISTS public.salary_slips (
  id TEXT PRIMARY KEY,
  employee_id TEXT NOT NULL REFERENCES public.employees (id) ON DELETE CASCADE,
  year INTEGER NOT NULL,
  month INTEGER NOT NULL CHECK (month BETWEEN 1 AND 12),
  basic_salary DOUBLE PRECISION NOT NULL,
  hra DOUBLE PRECISION NOT NULL,
  other_allowances DOUBLE PRECISION NOT NULL,
  custom_earnings_json TEXT NOT NULL DEFAULT '[]',
  custom_earnings_total DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  bonus_amount DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  gross_salary DOUBLE PRECISION NOT NULL,
  total_working_days INTEGER NOT NULL,
  payable_days INTEGER NOT NULL,
  present_days INTEGER NOT NULL,
  paid_leave_days INTEGER NOT NULL,
  unpaid_leave_days INTEGER NOT NULL,
  absent_days INTEGER NOT NULL DEFAULT 0,
  total_working_seconds INTEGER NOT NULL,
  pt_deduction DOUBLE PRECISION NOT NULL,
  pf_deduction DOUBLE PRECISION NOT NULL,
  unpaid_leave_deduction DOUBLE PRECISION NOT NULL,
  absent_deduction DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  other_deductions_json TEXT NOT NULL DEFAULT '[]',
  other_deductions_total DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  total_deductions DOUBLE PRECISION NOT NULL,
  net_salary DOUBLE PRECISION NOT NULL,
  generated_at TEXT NOT NULL,
  is_finalized INTEGER NOT NULL DEFAULT 1 CHECK (is_finalized IN (0, 1)),
  sync_status TEXT NOT NULL DEFAULT 'synced',
  UNIQUE (employee_id, year, month)
);

CREATE INDEX IF NOT EXISTS idx_salary_slips_emp_period
  ON public.salary_slips (employee_id, year, month);

-- 9. Holidays
CREATE TABLE IF NOT EXISTS public.holidays (
  id TEXT PRIMARY KEY,
  holiday_date TEXT NOT NULL UNIQUE,
  title TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  updated_at TEXT NOT NULL,
  sync_status TEXT NOT NULL DEFAULT 'synced'
);

-- 10. Audit Logs
CREATE TABLE IF NOT EXISTS public.audit_logs (
  id TEXT PRIMARY KEY,
  actor_id TEXT NOT NULL,
  actor_name TEXT NOT NULL,
  action_type TEXT NOT NULL,
  target_table TEXT NOT NULL,
  target_id TEXT NOT NULL,
  summary TEXT NOT NULL,
  old_value_json TEXT,
  new_value_json TEXT,
  reason TEXT,
  created_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_audit_logs_created
  ON public.audit_logs (created_at DESC);

-- Idempotent column upgrades if upgrading an existing Supabase schema
ALTER TABLE public.company_settings
  ADD COLUMN IF NOT EXISTS pf_deduction_basis TEXT NOT NULL DEFAULT 'total_salary';
ALTER TABLE public.salary_structures
  ADD COLUMN IF NOT EXISTS pf_custom_amount DOUBLE PRECISION;

-- Seed default singleton company settings (no dummy employees)
INSERT INTO public.company_settings (id, company_name)
VALUES (1, 'Attendence Mark')
ON CONFLICT (id) DO NOTHING;

-- ============================================================================
-- Row Level Security (RLS) & API Grants
-- ============================================================================
-- NOTE: Attendence Mark uses custom Employee ID + password login rather than
-- Supabase Auth JWT sessions, so the mobile client connects using the project's
-- publishable key (`anon` role). If you later migrate login to Supabase Auth
-- with email/password, tighten these policies using `(select auth.uid())`.
-- ============================================================================

GRANT USAGE ON SCHEMA public TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO anon, authenticated;

ALTER TABLE public.company_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employees ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_day_overrides ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leave_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.salary_structures ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.salary_components ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.salary_slips ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.holidays ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE
  tbl TEXT;
  tbls TEXT[] := ARRAY[
    'company_settings',
    'employees',
    'attendance_sessions',
    'attendance_day_overrides',
    'leave_requests',
    'salary_structures',
    'salary_components',
    'salary_slips',
    'holidays',
    'audit_logs'
  ];
BEGIN
  FOREACH tbl IN ARRAY tbls LOOP
    EXECUTE format('DROP POLICY IF EXISTS "allow_app_client_select" ON public.%I;', tbl);
    EXECUTE format('DROP POLICY IF EXISTS "allow_app_client_insert" ON public.%I;', tbl);
    EXECUTE format('DROP POLICY IF EXISTS "allow_app_client_update" ON public.%I;', tbl);
    EXECUTE format('DROP POLICY IF EXISTS "allow_app_client_delete" ON public.%I;', tbl);

    EXECUTE format(
      'CREATE POLICY "allow_app_client_select" ON public.%I FOR SELECT TO anon, authenticated USING (true);',
      tbl
    );
    EXECUTE format(
      'CREATE POLICY "allow_app_client_insert" ON public.%I FOR INSERT TO anon, authenticated WITH CHECK (true);',
      tbl
    );
    EXECUTE format(
      'CREATE POLICY "allow_app_client_update" ON public.%I FOR UPDATE TO anon, authenticated USING (true) WITH CHECK (true);',
      tbl
    );
    EXECUTE format(
      'CREATE POLICY "allow_app_client_delete" ON public.%I FOR DELETE TO anon, authenticated USING (true);',
      tbl
    );
  END LOOP;
END $$;

-- ============================================================================
-- Storage Bucket Setup ('attendence-mark-files')
-- ============================================================================
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'attendence-mark-files',
  'attendence-mark-files',
  false,
  10485760,
  ARRAY[
    'image/png',
    'image/jpeg',
    'image/webp',
    'application/pdf',
    'application/json'
  ]
)
ON CONFLICT (id) DO UPDATE SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- Separate SELECT, INSERT, UPDATE, DELETE policies are required on storage.objects
-- so upsert (`x-upsert: true`), listing, downloads, and cleanup work properly.
DROP POLICY IF EXISTS "attendence_mark_bucket_select" ON storage.objects;
DROP POLICY IF EXISTS "attendence_mark_bucket_insert" ON storage.objects;
DROP POLICY IF EXISTS "attendence_mark_bucket_update" ON storage.objects;
DROP POLICY IF EXISTS "attendence_mark_bucket_delete" ON storage.objects;

CREATE POLICY "attendence_mark_bucket_select"
  ON storage.objects FOR SELECT
  TO anon, authenticated
  USING (bucket_id = 'attendence-mark-files');

CREATE POLICY "attendence_mark_bucket_insert"
  ON storage.objects FOR INSERT
  TO anon, authenticated
  WITH CHECK (bucket_id = 'attendence-mark-files');

CREATE POLICY "attendence_mark_bucket_update"
  ON storage.objects FOR UPDATE
  TO anon, authenticated
  USING (bucket_id = 'attendence-mark-files')
  WITH CHECK (bucket_id = 'attendence-mark-files');

CREATE POLICY "attendence_mark_bucket_delete"
  ON storage.objects FOR DELETE
  TO anon, authenticated
  USING (bucket_id = 'attendence-mark-files');
