import { screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { renderWithProviders } from "@/test-utils";
import * as api from "@/lib/api";
import { ApiError } from "@/lib/api";
import type { Employee } from "@/lib/types";
import { EmployeesPage } from "./EmployeesPage";

// Mock the network functions but keep the real error classes (ApiError, ValidationError).
vi.mock("@/lib/api", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/lib/api")>()),
  listEmployees: vi.fn(),
  getFilterOptions: vi.fn(),
  deactivateEmployee: vi.fn(),
}));

// The form has its own tests; here a stub lets us check how the page opens, saves and closes it.
vi.mock("./EmployeeForm", () => ({
  EmployeeForm: ({ opened, employee, onSaved }: { opened: boolean; employee?: { id: number; full_name: string }; onSaved: (e: unknown) => void }) =>
    opened ? (
      <div role="dialog" aria-label="Employee form">
        {employee ? `Editing ${employee.full_name}` : "Adding a new employee"}
        <button onClick={() => onSaved({ id: 99 })}>Stub save</button>
      </div>
    ) : null,
}));

const asha: Employee = {
  id: 1, full_name: "Asha Rao", email: "asha@acme.test", job_title: "Software Engineer", department: "Engineering",
  country: "India", currency: "INR", annual_salary: 2400000, annual_salary_usd: 28916, seniority: "mid",
  hire_date: "2022-03-01", active: true,
};

const page = (data: Employee[], total = data.length, next_cursor: string | null = null) => ({
  data, meta: { per_page: 25, total, next_cursor },
});

// Serves a three-page list: no cursor gives page 1, "c1" gives page 2, "c2" gives page 3.
const threePages = () => {
  const person = (id: number) => ({ ...asha, id, full_name: `Person ${id}`, email: `p${id}@acme.test` });
  vi.mocked(api.listEmployees).mockImplementation(async (params) => {
    if (params?.after === "c1") return page([person(2)], 60, "c2");
    if (params?.after === "c2") return page([person(3)], 60, null);
    return page([person(1)], 60, "c1");
  });
};
const lastParams = () => vi.mocked(api.listEmployees).mock.calls.at(-1)?.[0];

beforeEach(() => {
  vi.mocked(api.listEmployees).mockResolvedValue(page([asha]));
  vi.mocked(api.getFilterOptions).mockResolvedValue({
    countries: ["India", "Japan"], departments: ["Engineering", "Sales"], job_titles: ["Software Engineer"],
    seniorities: ["junior", "mid", "senior", "lead", "executive"], currencies: ["INR", "JPY", "USD"],
  });
});

describe("EmployeesPage", () => {
  it("lists employees with salary in local currency and in USD", async () => {
    renderWithProviders(<EmployeesPage />);
    expect(await screen.findByText("Asha Rao")).toBeInTheDocument();
    expect(screen.getByText("asha@acme.test")).toBeInTheDocument();
    expect(screen.getByText("Software Engineer")).toBeInTheDocument();
    expect(screen.getByText("₹2,400,000")).toBeInTheDocument();
    expect(screen.getByText("$28,916")).toBeInTheDocument();
  });

  it("shows a loading message until the first response arrives", async () => {
    vi.mocked(api.listEmployees).mockReturnValue(new Promise(() => {}));
    renderWithProviders(<EmployeesPage />);
    expect(await screen.findByText("Loading employees…")).toBeInTheDocument();
  });

  it("explains when nothing matches instead of showing an empty table", async () => {
    vi.mocked(api.listEmployees).mockResolvedValue(page([]));
    renderWithProviders(<EmployeesPage />);
    expect(await screen.findByText("No employees match your filters.")).toBeInTheDocument();
    expect(screen.queryByRole("table")).not.toBeInTheDocument();
  });

  it("shows the problem and lets the user retry when the API call fails", async () => {
    vi.mocked(api.listEmployees)
      .mockRejectedValueOnce(new ApiError(0, "Could not reach the server. Is the API running?"))
      .mockResolvedValueOnce(page([asha]));
    renderWithProviders(<EmployeesPage />);

    expect(await screen.findByText("Could not reach the server. Is the API running?")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try again" }));
    expect(await screen.findByText("Asha Rao")).toBeInTheDocument();
    expect(screen.queryByText(/Could not reach/)).not.toBeInTheDocument();
  });

  it("searches by name or email after the user pauses typing, not on every keystroke", async () => {
    renderWithProviders(<EmployeesPage />);
    await screen.findByText("Asha Rao");
    vi.mocked(api.listEmployees).mockClear();

    await userEvent.type(screen.getByRole("textbox", { name: "Search" }), "sharma");

    await waitFor(() => expect(api.listEmployees).toHaveBeenLastCalledWith(expect.objectContaining({ q: "sharma" })));
    const queries = vi.mocked(api.listEmployees).mock.calls.map(([params]) => params?.q);
    expect(queries).not.toContain("s"); // intermediate keystrokes were debounced away
  });

  it("filters by country, department, seniority and status using options from the API", async () => {
    renderWithProviders(<EmployeesPage />);
    await screen.findByText("Asha Rao");

    await userEvent.selectOptions(await screen.findByLabelText("Country"), "Japan");
    await waitFor(() => expect(api.listEmployees).toHaveBeenLastCalledWith(expect.objectContaining({ country: "Japan" })));

    await userEvent.selectOptions(screen.getByLabelText("Department"), "Sales");
    await userEvent.selectOptions(screen.getByLabelText("Seniority"), "senior");
    await userEvent.selectOptions(screen.getByLabelText("Status"), "all");
    await waitFor(() =>
      expect(api.listEmployees).toHaveBeenLastCalledWith(
        expect.objectContaining({ country: "Japan", department: "Sales", seniority: "senior", status: "all" }),
      ),
    );
  });

  it("starts on active employees only", async () => {
    renderWithProviders(<EmployeesPage />);
    await screen.findByText("Asha Rao");
    expect(screen.getByLabelText("Status")).toHaveValue("active");
    expect(api.listEmployees).toHaveBeenCalledWith(expect.objectContaining({ status: "active" }));
  });

  describe("paging", () => {
    it("shows the total and moves to the next page using the cursor from the previous response", async () => {
      threePages();
      renderWithProviders(<EmployeesPage />);

      expect(await screen.findByText("60 employees")).toBeInTheDocument();
      expect(await screen.findByText("Person 1")).toBeInTheDocument();
      await userEvent.click(screen.getByRole("button", { name: "Next" }));

      expect(await screen.findByText("Person 2")).toBeInTheDocument();
      expect(lastParams()?.after).toBe("c1");
      expect(screen.getByText("Page 2")).toBeInTheDocument();
    });

    it("Previous goes back one page, and is disabled on the first page", async () => {
      threePages();
      renderWithProviders(<EmployeesPage />);
      await screen.findByText("Person 1");
      expect(screen.getByRole("button", { name: "Previous" })).toBeDisabled();

      await userEvent.click(screen.getByRole("button", { name: "Next" }));
      await screen.findByText("Person 2");
      await userEvent.click(screen.getByRole("button", { name: "Next" }));
      await screen.findByText("Person 3");
      expect(screen.getByRole("button", { name: "Next" })).toBeDisabled(); // no next_cursor on the last page

      await userEvent.click(screen.getByRole("button", { name: "Previous" }));
      expect(await screen.findByText("Person 2")).toBeInTheDocument();
      expect(lastParams()?.after).toBe("c1");

      await userEvent.click(screen.getByRole("button", { name: "Previous" }));
      expect(await screen.findByText("Person 1")).toBeInTheDocument();
      expect(lastParams()?.after).toBeUndefined();
    });

    it("returns to the first page when a filter changes", async () => {
      threePages();
      renderWithProviders(<EmployeesPage />);
      await screen.findByText("Person 1");
      await userEvent.click(screen.getByRole("button", { name: "Next" }));
      await screen.findByText("Person 2");

      await userEvent.selectOptions(await screen.findByLabelText("Country"), "India");

      await waitFor(() => expect(lastParams()).toEqual(expect.objectContaining({ country: "India" })));
      expect(lastParams()?.after).toBeUndefined();
      expect(await screen.findByText("Person 1")).toBeInTheDocument();
    });

    it("hides the pager when everything fits on one page", async () => {
      renderWithProviders(<EmployeesPage />);
      expect(await screen.findByText("1 employee")).toBeInTheDocument();
      expect(screen.queryByRole("button", { name: "Next" })).not.toBeInTheDocument();
      expect(screen.queryByRole("button", { name: "Previous" })).not.toBeInTheDocument();
    });
  });

  describe("sorting", () => {
    it("sorts by a column on click and flips direction on the second click", async () => {
      renderWithProviders(<EmployeesPage />);
      await screen.findByText("Asha Rao");

      await userEvent.click(screen.getByRole("button", { name: "Name" }));
      await waitFor(() => expect(api.listEmployees).toHaveBeenLastCalledWith(expect.objectContaining({ sort: "full_name", dir: "asc" })));

      await userEvent.click(screen.getByRole("button", { name: "Name" }));
      await waitFor(() => expect(api.listEmployees).toHaveBeenLastCalledWith(expect.objectContaining({ sort: "full_name", dir: "desc" })));
      expect(screen.getByRole("columnheader", { name: /Name/ })).toHaveAttribute("aria-sort", "descending");
    });

    it("only offers salary sorting within one country, because currencies are not comparable", async () => {
      renderWithProviders(<EmployeesPage />);
      await screen.findByText("Asha Rao");
      expect(screen.queryByRole("button", { name: "Salary" })).not.toBeInTheDocument();

      await userEvent.selectOptions(await screen.findByLabelText("Country"), "India");
      await userEvent.click(await screen.findByRole("button", { name: "Salary" }));
      await waitFor(() => expect(api.listEmployees).toHaveBeenLastCalledWith(expect.objectContaining({ sort: "annual_salary", country: "India" })));
    });
  });

  it("shows department, country, seniority and flags people who have left", async () => {
    vi.mocked(api.listEmployees).mockResolvedValue(page([asha, { ...asha, id: 2, full_name: "Left Co", email: "l@acme.test", active: false }]));
    renderWithProviders(<EmployeesPage />);
    await screen.findByText("Left Co");
    const table = within(screen.getByRole("table"));
    expect(table.getAllByText("Engineering")).toHaveLength(2);
    expect(table.getAllByText("India")).toHaveLength(2);
    expect(table.getAllByText("mid")).toHaveLength(2);
    expect(table.getByText("Inactive")).toBeInTheDocument();
  });

  describe("adding", () => {
    it("opens the form from the Add employee button and refreshes the list after saving", async () => {
      renderWithProviders(<EmployeesPage />);
      await screen.findByText("Asha Rao");
      expect(screen.queryByRole("dialog")).not.toBeInTheDocument();

      await userEvent.click(screen.getByRole("button", { name: "Add employee" }));
      expect(screen.getByRole("dialog")).toHaveTextContent("Adding a new employee");

      vi.mocked(api.listEmployees).mockClear();
      await userEvent.click(screen.getByRole("button", { name: "Stub save" }));

      await waitFor(() => expect(api.listEmployees).toHaveBeenCalled());
      expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
      expect(await screen.findByText("Employee saved")).toBeInTheDocument();
    });
  });

  describe("editing", () => {
    it("opens the form for the chosen row", async () => {
      renderWithProviders(<EmployeesPage />);
      await screen.findByText("Asha Rao");
      await userEvent.click(screen.getByRole("button", { name: "Edit Asha Rao" }));
      expect(screen.getByRole("dialog")).toHaveTextContent("Editing Asha Rao");
    });
  });

  describe("deactivating", () => {
    it("asks for confirmation, then deactivates and refreshes", async () => {
      vi.mocked(api.deactivateEmployee).mockResolvedValue({ ...asha, active: false });
      renderWithProviders(<EmployeesPage />);
      await screen.findByText("Asha Rao");

      await userEvent.click(screen.getByRole("button", { name: "Deactivate Asha Rao" }));
      const dialog = await screen.findByRole("dialog");
      expect(within(dialog).getByText(/Deactivate Asha Rao\?/)).toBeInTheDocument();
      expect(api.deactivateEmployee).not.toHaveBeenCalled(); // nothing happens until confirmed

      vi.mocked(api.listEmployees).mockClear();
      await userEvent.click(within(dialog).getByRole("button", { name: "Deactivate" }));

      await waitFor(() => expect(api.deactivateEmployee).toHaveBeenCalledWith(1));
      await waitFor(() => expect(api.listEmployees).toHaveBeenCalled());
      expect(await screen.findByText("Asha Rao was deactivated")).toBeInTheDocument();
    });

    it("does nothing when the user cancels", async () => {
      renderWithProviders(<EmployeesPage />);
      await screen.findByText("Asha Rao");
      await userEvent.click(screen.getByRole("button", { name: "Deactivate Asha Rao" }));
      await userEvent.click(within(await screen.findByRole("dialog")).getByRole("button", { name: "Cancel" }));
      expect(api.deactivateEmployee).not.toHaveBeenCalled();
    });

    it("is not offered for people who have already left", async () => {
      vi.mocked(api.listEmployees).mockResolvedValue(page([{ ...asha, active: false }]));
      renderWithProviders(<EmployeesPage />);
      await screen.findByText("Asha Rao");
      expect(screen.queryByRole("button", { name: "Deactivate Asha Rao" })).not.toBeInTheDocument();
    });

    it("reports a failure instead of silently doing nothing", async () => {
      vi.mocked(api.deactivateEmployee).mockRejectedValue(new ApiError(404, "Employee not found"));
      renderWithProviders(<EmployeesPage />);
      await screen.findByText("Asha Rao");
      await userEvent.click(screen.getByRole("button", { name: "Deactivate Asha Rao" }));
      await userEvent.click(within(await screen.findByRole("dialog")).getByRole("button", { name: "Deactivate" }));
      expect(await screen.findByText("Employee not found")).toBeInTheDocument();
    });
  });

  describe("out-of-order responses", () => {
    it("ignores a slow, older response that arrives after a newer one", async () => {
      let resolveSlow!: (value: ReturnType<typeof page>) => void;
      const slow = new Promise<ReturnType<typeof page>>((resolve) => (resolveSlow = resolve));
      const bob = { ...asha, id: 2, full_name: "Bob Newer", email: "bob@acme.test" };
      vi.mocked(api.listEmployees).mockReset();
      vi.mocked(api.listEmployees).mockReturnValueOnce(slow).mockResolvedValue(page([bob]));

      renderWithProviders(<EmployeesPage />); // request 1 is in flight (slow)
      await userEvent.selectOptions(await screen.findByLabelText("Status"), "all"); // request 2 starts and finishes
      expect(await screen.findByText("Bob Newer")).toBeInTheDocument();

      resolveSlow(page([asha])); // the old answer finally arrives
      await waitFor(() => expect(api.listEmployees).toHaveBeenCalledTimes(2));
      await new Promise((resolve) => setTimeout(resolve, 20)); // let any wrongly-applied update render

      expect(screen.getByText("Bob Newer")).toBeInTheDocument();
      expect(screen.queryByText("Asha Rao")).not.toBeInTheDocument();
    });
  });

  describe("salary range", () => {
    it("filters by minimum and maximum salary after the user pauses typing", async () => {
      renderWithProviders(<EmployeesPage />);
      await screen.findByText("Asha Rao");
      vi.mocked(api.listEmployees).mockClear();

      await userEvent.type(screen.getByLabelText("Min salary"), "50000");
      await userEvent.type(screen.getByLabelText("Max salary"), "100000");

      await waitFor(() =>
        expect(api.listEmployees).toHaveBeenLastCalledWith(
          expect.objectContaining({ min_salary: "50000", max_salary: "100000" }),
        ),
      );
      const minimums = vi.mocked(api.listEmployees).mock.calls.map(([params]) => params?.min_salary);
      expect(minimums).not.toContain("5"); // intermediate keystrokes were debounced away
    });

    it("returns to the first page when a salary limit changes", async () => {
      threePages();
      renderWithProviders(<EmployeesPage />);
      await screen.findByText("Person 1");
      await userEvent.click(screen.getByRole("button", { name: "Next" }));
      await screen.findByText("Person 2");

      await userEvent.type(screen.getByLabelText("Min salary"), "1");

      await waitFor(() => expect(lastParams()).toEqual(expect.objectContaining({ min_salary: "1" })));
      expect(lastParams()?.after).toBeUndefined();
    });
  });
});
