import React from "react";
import { type ExpenseEvent } from "../types";

function actorName(event: ExpenseEvent): string {
  return event.actor === "system" ? "System" : event.actor.name;
}

function describe(event: ExpenseEvent): string {
  const who = actorName(event);
  switch (event.action) {
    case "submit":
      return `${who} submitted this expense`;
    case "auto_approve":
      return `${who} auto-approved this expense (within the category limit)`;
    case "approve":
      return `${who} approved this expense`;
    case "reject":
      return `${who} rejected this expense`;
    case "reopen":
      return `${who} reopened this expense as a draft`;
    case "reimburse":
      return `${who} marked this expense as reimbursed`;
    case "delete":
      return `${who} deleted this draft`;
    default:
      return `${who} moved this expense from ${event.from_state ?? "—"} to ${event.to_state}`;
  }
}

export default function HistoryTimeline({ history }: { history: ExpenseEvent[] }) {
  if (history.length === 0) {
    return <p className="empty-state">No history yet.</p>;
  }

  return (
    <ol className="timeline">
      {history.map((event) => (
        <li key={event.id} className="timeline-item">
          <div className="timeline-marker" />
          <div className="timeline-body">
            <p className="timeline-desc">{describe(event)}</p>
            {event.comment && <p className="timeline-comment">“{event.comment}”</p>}
            <p className="timeline-time">{new Date(event.created_at).toLocaleString()}</p>
          </div>
        </li>
      ))}
    </ol>
  );
}
