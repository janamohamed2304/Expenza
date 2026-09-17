import React from "react";
import { NavLink, useNavigate } from "react-router-dom";
import { useAuth } from "../context/AuthContext";
import NotificationBell from "./NotificationBell";

export default function Navbar() {
  const { user, logout } = useAuth();
  const navigate = useNavigate();

  if (!user) return null;

  const handleLogout = async () => {
    await logout();
    navigate("/login", { replace: true });
  };

  return (
    <header className="navbar">
      <div className="navbar-brand">ExpenseFlow</div>
      <nav className="navbar-links">
        <NavLink to="/expenses" className={({ isActive }) => (isActive ? "active" : "")}>
          My expenses
        </NavLink>
        <NavLink to="/expenses/new" className={({ isActive }) => (isActive ? "active" : "")}>
          New expense
        </NavLink>
        {(user.role === "manager" || user.role === "admin") && (
          <NavLink to="/review-queue" className={({ isActive }) => (isActive ? "active" : "")}>
            Review queue
          </NavLink>
        )}
        {user.role === "admin" && (
          <NavLink to="/admin" className={({ isActive }) => (isActive ? "active" : "")}>
            Admin
          </NavLink>
        )}
      </nav>
      <div className="navbar-user">
        <span className="navbar-user-name">
          {user.name} <span className="role-tag">{user.role}</span>
        </span>
        <NotificationBell />
        <button className="btn btn-ghost" onClick={handleLogout}>
          Log out
        </button>
      </div>
    </header>
  );
}
