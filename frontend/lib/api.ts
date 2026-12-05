import { buildQuery } from "./query";
import type {
  BreakdownDimension, BreakdownGroup, ChatAnswer, Employee, EmployeeInput, EmployeeSearchParams, FilterOptions, Outlier,
  PageMeta, Summary,
} from "./types";

const BASE_URL = process.env.NEXT_PUBLIC_API_URL ?? "http://localhost:3001";

export class ApiError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
    this.name = "ApiError";
  }
}

/** The API rejected the data (HTTP 422); `errors` maps each field to its messages. */
export class ValidationError extends ApiError {
  constructor(readonly errors: Record<string, string[]>) {
    super(422, "Some fields need attention");
    this.name = "ValidationError";
  }
}

async function request<T>(path: string, init: { method?: string; body?: unknown } = {}): Promise<T> {
  const headers: Record<string, string> = { Accept: "application/json" };
  if (init.body !== undefined) headers["Content-Type"] = "application/json";

  let response: Response;
  try {
    response = await fetch(`${BASE_URL}${path}`, {
      method: init.method ?? "GET",
      headers,
      body: init.body === undefined ? undefined : JSON.stringify(init.body),
    });
  } catch {
    throw new ApiError(0, "Could not reach the server. Is the API running?");
  }
  const body = await response.json().catch(() => ({}));
  if (response.status === 422 && body.errors) throw new ValidationError(body.errors);
  if (!response.ok) throw new ApiError(response.status, body.error ?? `Request failed (${response.status})`);
  return body;
}

export function listEmployees(params: EmployeeSearchParams = {}) {
  return request<{ data: Employee[]; meta: PageMeta }>(`/api/v1/employees${buildQuery({ ...params })}`);
}

export async function createEmployee(input: EmployeeInput): Promise<Employee> {
  return (await request<{ data: Employee }>("/api/v1/employees", { method: "POST", body: { employee: input } })).data;
}

export async function updateEmployee(id: number, changes: Partial<EmployeeInput>): Promise<Employee> {
  return (await request<{ data: Employee }>(`/api/v1/employees/${id}`, { method: "PATCH", body: { employee: changes } })).data;
}

/** Soft delete: the employee is kept but flagged inactive. */
export async function deactivateEmployee(id: number): Promise<Employee> {
  return (await request<{ data: Employee }>(`/api/v1/employees/${id}`, { method: "DELETE" })).data;
}

export function getFilterOptions() {
  return request<FilterOptions>("/api/v1/employees/filter_options");
}

export function getSummary() {
  return request<Summary>("/api/v1/insights/summary");
}

export async function getBreakdown(
  by: BreakdownDimension,
  filters: Partial<Record<BreakdownDimension, string>> = {},
): Promise<BreakdownGroup[]> {
  return (await request<{ groups: BreakdownGroup[] }>(`/api/v1/insights/breakdown${buildQuery({ by, ...filters })}`)).groups;
}

export async function getOutliers(limit?: number): Promise<Outlier[]> {
  return (await request<{ outliers: Outlier[] }>(`/api/v1/insights/outliers${buildQuery({ limit })}`)).outliers;
}

export async function askChat(question: string): Promise<ChatAnswer> {
  return (await request<{ data: ChatAnswer }>("/api/v1/chat", { method: "POST", body: { question } })).data;
}
