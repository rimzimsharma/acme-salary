export type Seniority = "junior" | "mid" | "senior" | "lead" | "executive";

export interface Employee {
  id: number;
  full_name: string;
  email: string;
  job_title: string;
  department: string;
  country: string;
  currency: string;
  annual_salary: number;
  annual_salary_usd: number;
  seniority: Seniority;
  hire_date: string;
  active: boolean;
}

export type EmployeeInput = Omit<Employee, "id" | "active" | "annual_salary_usd">;

export interface PageMeta {
  per_page: number;
  total: number;
  /** Pass as `after` to get the next page; null on the last page. */
  next_cursor: string | null;
}

export interface EmployeeSearchParams {
  q?: string;
  status?: "active" | "inactive" | "all";
  country?: string;
  department?: string;
  job_title?: string;
  seniority?: string;
  min_salary?: string;
  max_salary?: string;
  sort?: string;
  dir?: "asc" | "desc";
  /** Cursor from the previous page's `meta.next_cursor`. */
  after?: string;
  per_page?: number;
}

export interface FilterOptions {
  countries: string[];
  departments: string[];
  job_titles: string[];
  seniorities: Seniority[];
  currencies: string[];
}

export interface PayFigures {
  min: number | null;
  median: number | null;
  avg: number | null;
  max: number | null;
}

export interface Summary {
  headcount: number;
  inactive_count: number;
  countries: number;
  total_payroll_usd: number;
  usd: PayFigures;
}

export type BreakdownDimension = "country" | "department" | "job_title" | "seniority";

export interface BreakdownGroup {
  key: string;
  headcount: number;
  usd: PayFigures & { total: number };
  local: (PayFigures & { currency: string }) | null;
}

export interface Outlier {
  id: number;
  full_name: string;
  job_title: string;
  country: string;
  seniority: Seniority;
  currency: string;
  annual_salary: number;
  salary_usd: number;
  peer_median_usd: number;
  direction: "above" | "below";
  deviation_pct: number;
}

/** The chat endpoint's answer. `mode` says whether Claude ("ai") or the built-in keyword rules ("keyword") read the question. */
export interface ChatAnswer {
  understood: boolean;
  mode: "ai" | "keyword";
  /** Shown when the question was not understood. */
  message: string | null;
  /** Shown when the AI assistant was unavailable and the keyword rules were used instead. */
  notice: string | null;
  /** The search the question was turned into, so the user can see how it was understood. */
  filters: Partial<Record<string, string | number | boolean>>;
  /** Words in the question that could not be used. */
  ignored: string[];
  /** All matches; `employees` holds only the first few. */
  total: number;
  employees: Employee[];
}
