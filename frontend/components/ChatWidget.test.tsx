import { screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { renderWithProviders } from "@/test-utils";
import * as api from "@/lib/api";
import { ApiError } from "@/lib/api";
import type { ChatAnswer, Employee } from "@/lib/types";
import { ChatWidget } from "./ChatWidget";

vi.mock("@/lib/api", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/lib/api")>()),
  askChat: vi.fn(),
}));

const asha: Employee = {
  id: 1, full_name: "Asha Rao", email: "asha@acme.test", job_title: "Software Engineer", department: "Engineering",
  country: "India", currency: "INR", annual_salary: 2400000, annual_salary_usd: 28916, seniority: "mid",
  hire_date: "2022-03-01", active: true,
};

const answer = (overrides: Partial<ChatAnswer> = {}): ChatAnswer => ({
  understood: true, mode: "keyword", message: null, notice: null, filters: { country: "India" }, ignored: [],
  total: 1, employees: [asha], ...overrides,
});

const open = async () => {
  const user = userEvent.setup();
  renderWithProviders(<ChatWidget />);
  await user.click(screen.getByRole("button", { name: /ask about salaries/i }));
  return user;
};

const ask = async (user: ReturnType<typeof userEvent.setup>, question: string) => {
  await user.type(screen.getByRole("textbox", { name: /your question/i }), question);
  await user.click(screen.getByRole("button", { name: "Send" }));
};

beforeEach(() => {
  vi.mocked(api.askChat).mockResolvedValue(answer());
});

describe("ChatWidget", () => {
  it("shows only a button until it is opened, then a panel with a question box", async () => {
    renderWithProviders(<ChatWidget />);
    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();

    await userEvent.click(screen.getByRole("button", { name: /ask about salaries/i }));

    const panel = screen.getByRole("dialog", { name: /salary assistant/i });
    expect(within(panel).getByRole("textbox", { name: /your question/i })).toBeInTheDocument();
    expect(within(panel).getByText(/try:/i)).toBeInTheDocument();
  });

  it("sends the trimmed question, shows it, and shows the people found with their salaries", async () => {
    const user = await open();

    await ask(user, "  who works in India?  ");

    expect(api.askChat).toHaveBeenCalledWith("who works in India?");
    expect(await screen.findByText("Found 1 person")).toBeInTheDocument();
    expect(screen.getByText("who works in India?")).toBeInTheDocument();
    const row = screen.getByRole("row", { name: /asha rao/i });
    expect(within(row).getByText("Software Engineer")).toBeInTheDocument();
    expect(within(row).getByText("India")).toBeInTheDocument();
    expect(within(row).getByText("₹2,400,000")).toBeInTheDocument();
    expect(screen.queryByText(/showing the first/i)).not.toBeInTheDocument(); // everyone fits, so no "first N of M"
  });

  it("clears the box after sending and disables Send while empty", async () => {
    const user = await open();
    expect(screen.getByRole("button", { name: "Send" })).toBeDisabled();

    await ask(user, "India");

    expect(await screen.findByText("Found 1 person")).toBeInTheDocument();
    expect(screen.getByRole("textbox", { name: /your question/i })).toHaveValue("");
    expect(screen.getByRole("button", { name: "Send" })).toBeDisabled();
  });

  it("explains how the question was understood with one chip per filter", async () => {
    vi.mocked(api.askChat).mockResolvedValue(answer({
      filters: { country: "India", job_title: "Software Engineer", min_salary: 80000, max_salary: 90000, above_role_average: true, status: "inactive" },
    }));
    const user = await open();

    await ask(user, "x");

    const chips = await screen.findByRole("list", { name: /how i understood/i });
    for (const text of ["Country: India", "Job title: Software Engineer", "Salary from 80,000", "Salary up to 90,000", "Paid above role average", "Status: inactive"]) {
      expect(within(chips).getByText(text)).toBeInTheDocument();
    }
  });

  it("says how many people there are in all when only the first few are shown", async () => {
    vi.mocked(api.askChat).mockResolvedValue(answer({ total: 830 }));
    const user = await open();

    await ask(user, "x");

    expect(await screen.findByText("Found 830 people")).toBeInTheDocument();
    expect(screen.getByText(/showing the first 1 of 830/i)).toBeInTheDocument();
  });

  it("shows the words it ignored and the notice when the AI assistant was unavailable", async () => {
    vi.mocked(api.askChat).mockResolvedValue(answer({
      ignored: ["country", "salary_raise"], notice: "The AI assistant is busy right now. I used basic keyword matching instead.",
    }));
    const user = await open();

    await ask(user, "x");

    expect(await screen.findByText(/i ignored: country, salary_raise/i)).toBeInTheDocument();
    expect(screen.getByText(/the ai assistant is busy right now/i)).toBeInTheDocument();
  });

  it("says which method read the question", async () => {
    vi.mocked(api.askChat).mockResolvedValueOnce(answer({ mode: "keyword" })).mockResolvedValueOnce(answer({ mode: "ai" }));
    const user = await open();

    await ask(user, "first");
    expect(await screen.findByText(/read with keyword matching/i)).toBeInTheDocument();

    await ask(user, "second");
    expect(await screen.findByText(/read with ai/i)).toBeInTheDocument();
  });

  it("shows the helpful message, and no table, when the question was not understood", async () => {
    vi.mocked(api.askChat).mockResolvedValue(answer({
      understood: false, message: "I could not find anything to search for.", filters: {}, total: 0, employees: [],
    }));
    const user = await open();

    await ask(user, "what is the weather");

    expect(await screen.findByText("I could not find anything to search for.")).toBeInTheDocument();
    expect(screen.queryByRole("table")).not.toBeInTheDocument();
    expect(screen.queryByText(/found/i)).not.toBeInTheDocument();
  });

  it("says nobody matched when the search is valid but finds no one", async () => {
    vi.mocked(api.askChat).mockResolvedValue(answer({ total: 0, employees: [] }));
    const user = await open();

    await ask(user, "x");

    expect(await screen.findByText("No one matches that.")).toBeInTheDocument();
    expect(screen.queryByRole("table")).not.toBeInTheDocument();
  });

  it("shows a readable error in the chat when the request fails, and lets the user try again", async () => {
    vi.mocked(api.askChat).mockRejectedValueOnce(new ApiError(0, "Could not reach the server. Is the API running?"));
    const user = await open();

    await ask(user, "first");
    expect(await screen.findByRole("alert")).toHaveTextContent("Could not reach the server. Is the API running?");

    await ask(user, "second");
    expect(await screen.findByText("Found 1 person")).toBeInTheDocument();
  });

  it("shows that it is working while waiting, and blocks a second send", async () => {
    let finish: (value: ChatAnswer) => void = () => {};
    vi.mocked(api.askChat).mockReturnValue(new Promise((resolve) => { finish = resolve; }));
    const user = await open();

    await ask(user, "India");

    expect(screen.getByText(/thinking/i)).toBeInTheDocument();
    await user.type(screen.getByRole("textbox", { name: /your question/i }), "more");
    expect(screen.getByRole("button", { name: "Send" })).toBeDisabled();
    await user.keyboard("{Enter}"); // Enter must not get around the disabled button
    expect(api.askChat).toHaveBeenCalledTimes(1);

    finish(answer());
    expect(await screen.findByText("Found 1 person")).toBeInTheDocument();
    expect(screen.queryByText(/thinking/i)).not.toBeInTheDocument();
  });

  it("closing the panel hides it, and opening it again keeps the conversation", async () => {
    const user = await open();
    await ask(user, "who works in India?");
    expect(await screen.findByText("Found 1 person")).toBeInTheDocument();

    await user.click(screen.getByRole("button", { name: /close/i }));
    expect(screen.queryByRole("dialog")).not.toBeInTheDocument();

    await user.click(screen.getByRole("button", { name: /ask about salaries/i }));
    expect(screen.getByText("who works in India?")).toBeInTheDocument();
    expect(screen.getByText("Found 1 person")).toBeInTheDocument();
  });

  it("submitting with Enter works like pressing Send", async () => {
    const user = await open();

    await user.type(screen.getByRole("textbox", { name: /your question/i }), "India{Enter}");

    expect(api.askChat).toHaveBeenCalledWith("India");
    expect(await screen.findByText("Found 1 person")).toBeInTheDocument();
  });
});
