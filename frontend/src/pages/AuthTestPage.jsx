import { useState } from "react";
import client from "../api/client";
import { getAccessToken, setAccessToken, clearAccessToken } from "../api/tokenStore";

const DEMO_USERS = [
  "admin@expenseflow.test",
  "manager@expenseflow.test",
  "employee@expenseflow.test",
  "inactive@expenseflow.test",
];

export default function AuthTestPage() {
  const [email, setEmail] = useState(DEMO_USERS[2]);
  const [password, setPassword] = useState("Password123!");
  const [me, setMe] = useState(null);
  const [tokenPreview, setTokenPreview] = useState(getAccessToken()?.slice(0, 24) || "");
  const [log, setLog] = useState([]);

  const pushLog = (label, res, err) => {
    setLog((prev) => [
      {
        label,
        status: err ? err.response?.status ?? "network error" : res.status,
        body: err ? err.response?.data ?? { error: err.message } : res.data,
        at: new Date().toLocaleTimeString(),
      },
      ...prev,
    ]);
  };

  const login = async () => {
    try {
      const res = await client.post("/auth/login", { email, password });
      setAccessToken(res.data.access_token);
      setTokenPreview(res.data.access_token.slice(0, 24));
      setMe(res.data.user);
      pushLog("POST /auth/login", res);
    } catch (err) {
      pushLog("POST /auth/login", null, err);
    }
  };

  const manualRefresh = async () => {
    try {
      const res = await client.post("/auth/refresh");
      setAccessToken(res.data.access_token);
      setTokenPreview(res.data.access_token.slice(0, 24));
      pushLog("POST /auth/refresh", res);
    } catch (err) {
      pushLog("POST /auth/refresh", null, err);
    }
  };

  const logout = async () => {
    try {
      const res = await client.delete("/auth/logout");
      pushLog("DELETE /auth/logout", res);
    } catch (err) {
      pushLog("DELETE /auth/logout", null, err);
    } finally {
      clearAccessToken();
      setTokenPreview("");
      setMe(null);
    }
  };

  const callMe = async () => {
    try {
      const res = await client.get("/me");
      setMe(res.data);
      pushLog("GET /me", res);
    } catch (err) {
      pushLog("GET /me", null, err);
    }
  };

  const callSmoke = async (path) => {
    try {
      const res = await client.get(`/smoke_test/${path}`);
      pushLog(`GET /smoke_test/${path}`, res);
    } catch (err) {
      pushLog(`GET /smoke_test/${path}`, null, err);
    }
  };

  return (
    <div style={{ maxWidth: 760, margin: "2rem auto", fontFamily: "sans-serif" }}>
      <h1>ExpenseFlow — Auth & Authorization Test</h1>

      <section style={{ marginBottom: "1.5rem" }}>
        <h2>1. Login</h2>
        <div style={{ display: "flex", gap: "0.5rem", marginBottom: "0.5rem" }}>
          <select value={email} onChange={(e) => setEmail(e.target.value)}>
            {DEMO_USERS.map((u) => (
              <option key={u} value={u}>{u}</option>
            ))}
          </select>
          <input
            type="password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            placeholder="password"
          />
          <button onClick={login}>Login</button>
          <button onClick={manualRefresh} disabled={!tokenPreview}>Force refresh</button>
          <button onClick={logout} disabled={!tokenPreview}>Logout</button>
        </div>
        <small>
          Access token (in memory only): {tokenPreview ? `${tokenPreview}...` : "(none)"}
          <br />
          Refresh token: httpOnly cookie — not visible to this page, by design.
        </small>
      </section>

      <section style={{ marginBottom: "1.5rem" }}>
        <h2>2. Current user</h2>
            <button onClick={callMe}>GET /me</button>
        <pre style={{ background: "#f4f4f4", padding: "0.75rem" }}>
          {me ? JSON.stringify(me, null, 2) : "(not fetched)"}
        </pre>
      </section>

      <section style={{ marginBottom: "1.5rem" }}>
        <h2>3. Authorization checks</h2>
        <div style={{ display: "flex", gap: "0.5rem" }}>
          <button onClick={() => callSmoke("anyone")} disabled={!tokenPreview}>Any signed-in user</button>
          <button onClick={() => callSmoke("manager_or_admin")} disabled={!tokenPreview}>Manager or admin only</button>
          <button onClick={() => callSmoke("admin_only")} disabled={!tokenPreview}>Admin only</button>
        </div>
        <p style={{ fontSize: "0.85rem", color: "#555" }}>
          Log in as different demo users to see 200 vs 403 vs 401. Try "Force refresh" to
          confirm rotation works, then reload the page and click "GET /me" — the access token
          is gone (in-memory only) but the request auto-refreshes via the cookie and succeeds anyway.
        </p>
      </section>

      <section>
        <h2>4. Request log</h2>
        <div style={{ maxHeight: 340, overflowY: "auto" }}>
          {log.map((entry, i) => (
            <div
              key={i}
              style={{
                border: "1px solid #ddd",
                borderLeft: `4px solid ${entry.status >= 400 ? "#c0392b" : "#27ae60"}`,
                padding: "0.5rem",
                marginBottom: "0.5rem",
              }}
            >
              <strong>{entry.at} — {entry.label} → {entry.status}</strong>
              <pre style={{ margin: 0 }}>{JSON.stringify(entry.body, null, 2)}</pre>
            </div>
          ))}
        </div>
      </section>
    </div>
  );
}