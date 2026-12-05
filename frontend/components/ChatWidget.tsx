"use client";

import { ActionIcon, Alert, Badge, Button, Group, Loader, Paper, ScrollArea, Stack, Table, Text, TextInput } from "@mantine/core";
import { useEffect, useRef, useState } from "react";
import { askChat } from "@/lib/api";
import { formatMoney } from "@/lib/format";
import type { ChatAnswer } from "@/lib/types";

const EXAMPLE = "Show me employees in India earning above the average salary for their role";

type Entry = {
  id: number;
  question: string;
  state: { status: "pending" } | { status: "done"; answer: ChatAnswer } | { status: "failed"; message: string };
};

/** One readable chip per filter, so the user can see how their question was understood. */
function describeFilter(key: string, value: string | number | boolean): string {
  if (key === "above_role_average") return "Paid above role average";
  if (key === "min_salary") return `Salary from ${Number(value).toLocaleString("en-US")}`;
  if (key === "max_salary") return `Salary up to ${Number(value).toLocaleString("en-US")}`;
  const label = key.replace(/_/g, " ");
  return `${label.charAt(0).toUpperCase()}${label.slice(1)}: ${value}`;
}

function AnswerView({ answer }: { answer: ChatAnswer }) {
  if (!answer.understood) return <Text size="sm">{answer.message}</Text>;

  const filters = Object.entries(answer.filters);
  return (
    <Stack gap="xs">
      <Text size="sm" fw={600}>{`Found ${answer.total} ${answer.total === 1 ? "person" : "people"}`}</Text>
      <Group component="ul" aria-label="How I understood your question" gap={6} p={0} m={0} style={{ listStyle: "none" }}>
        {filters.map(([key, value]) => (
          <Badge component="li" key={key} variant="light" tt="none">{describeFilter(key, value as string | number | boolean)}</Badge>
        ))}
      </Group>
      {answer.ignored.length > 0 && <Text size="xs" c="dimmed">{`I ignored: ${answer.ignored.join(", ")}`}</Text>}
      {answer.notice && <Text size="xs" c="orange.8">{answer.notice}</Text>}
      {answer.employees.length === 0 ? (
        <Text size="sm">No one matches that.</Text>
      ) : (
        <Table fz="xs" withRowBorders>
          <Table.Thead>
            <Table.Tr>
              <Table.Th>Name</Table.Th>
              <Table.Th>Job title</Table.Th>
              <Table.Th>Country</Table.Th>
              <Table.Th>Salary</Table.Th>
            </Table.Tr>
          </Table.Thead>
          <Table.Tbody>
            {answer.employees.map((employee) => (
              <Table.Tr key={employee.id}>
                <Table.Td>{employee.full_name}</Table.Td>
                <Table.Td>{employee.job_title}</Table.Td>
                <Table.Td>{employee.country}</Table.Td>
                <Table.Td>{formatMoney(employee.annual_salary, employee.currency)}</Table.Td>
              </Table.Tr>
            ))}
          </Table.Tbody>
        </Table>
      )}
      {answer.total > answer.employees.length && answer.employees.length > 0 && (
        <Text size="xs" c="dimmed">{`Showing the first ${answer.employees.length} of ${answer.total}`}</Text>
      )}
      <Text size="xs" c="dimmed">{answer.mode === "ai" ? "Read with AI" : "Read with keyword matching"}</Text>
    </Stack>
  );
}

/** A floating assistant: ask a question in plain English and see who matches. Available on every page. */
export function ChatWidget() {
  const [opened, setOpened] = useState(false);
  const [text, setText] = useState("");
  const [entries, setEntries] = useState<Entry[]>([]);
  const nextId = useRef(1);
  const bottom = useRef<HTMLDivElement>(null);
  const waiting = entries.some((entry) => entry.state.status === "pending");

  useEffect(() => {
    bottom.current?.scrollIntoView?.({ block: "end" });
  }, [entries, opened]);

  const update = (id: number, state: Entry["state"]) =>
    setEntries((current) => current.map((entry) => (entry.id === id ? { ...entry, state } : entry)));

  async function send() {
    const question = text.trim();
    if (!question || waiting) return;

    const id = nextId.current++;
    setEntries((current) => [...current, { id, question, state: { status: "pending" } }]);
    setText("");
    try {
      update(id, { status: "done", answer: await askChat(question) });
    } catch (error) {
      update(id, { status: "failed", message: error instanceof Error ? error.message : "Something went wrong." });
    }
  }

  if (!opened) {
    return (
      <Button
        onClick={() => setOpened(true)}
        radius="xl"
        size="md"
        style={{ position: "fixed", bottom: 16, right: 16, zIndex: 200 }}
      >
        Ask about salaries
      </Button>
    );
  }

  return (
    <Paper
      role="dialog"
      aria-label="Salary assistant"
      shadow="xl"
      withBorder
      radius="md"
      style={{
        position: "fixed", bottom: 16, right: 16, zIndex: 200, width: "min(440px, calc(100vw - 32px))",
        maxHeight: "80vh", display: "flex", flexDirection: "column",
      }}
    >
      <Group justify="space-between" p="sm" style={{ borderBottom: "1px solid var(--mantine-color-gray-3)" }}>
        <Text fw={600}>Salary assistant</Text>
        <ActionIcon variant="subtle" color="gray" aria-label="Close assistant" onClick={() => setOpened(false)}>
          ×
        </ActionIcon>
      </Group>

      <ScrollArea style={{ flex: 1 }} p="sm" type="auto" offsetScrollbars>
        <Stack gap="md">
          {entries.length === 0 && <Text size="sm" c="dimmed">{`Try: "${EXAMPLE}"`}</Text>}
          {entries.map((entry) => (
            <Stack key={entry.id} gap={6}>
              <Text size="sm" ta="right" style={{ alignSelf: "flex-end", background: "var(--mantine-color-blue-light)", borderRadius: 8, padding: "4px 10px" }}>
                {entry.question}
              </Text>
              {entry.state.status === "pending" && (
                <Group gap="xs"><Loader size="xs" /><Text size="sm" c="dimmed">Thinking…</Text></Group>
              )}
              {entry.state.status === "failed" && <Alert color="red" role="alert">{entry.state.message}</Alert>}
              {entry.state.status === "done" && <AnswerView answer={entry.state.answer} />}
            </Stack>
          ))}
          <div ref={bottom} />
        </Stack>
      </ScrollArea>

      <form
        onSubmit={(event) => { event.preventDefault(); void send(); }}
        style={{ borderTop: "1px solid var(--mantine-color-gray-3)", padding: 12 }}
      >
        <Group gap="xs" wrap="nowrap">
          <TextInput
            aria-label="Your question"
            placeholder="Ask in plain English"
            value={text}
            onChange={(event) => setText(event.currentTarget.value)}
            style={{ flex: 1 }}
          />
          <Button type="submit" disabled={!text.trim() || waiting}>Send</Button>
        </Group>
      </form>
    </Paper>
  );
}
