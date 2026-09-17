import { useEffect, useRef, useState, useCallback } from 'react';
import { Link } from 'react-router-dom';
import { getNotifications, getUnreadCount, markAsRead, markAllAsRead } from '../api/notifications';
import type { Notification } from '../types';

const POLL_INTERVAL_MS = 30_000;

export default function NotificationBell() {
  const [open, setOpen] = useState(false);
  const [notifications, setNotifications] = useState<Notification[]>([]);
  const [unreadCount, setUnreadCount] = useState(0);
  const [loading, setLoading] = useState(false);
  const containerRef = useRef<HTMLDivElement>(null);

  const refreshUnreadCount = useCallback(async () => {
    try {
      setUnreadCount(await getUnreadCount());
    } catch {
      // silent — a failed poll shouldn't disrupt the UI
    }
  }, []);

  const loadNotifications = useCallback(async () => {
    setLoading(true);
    try {
      const res = await getNotifications();
      setNotifications(res.notifications);
      setUnreadCount(res.unread_count);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    refreshUnreadCount();
    const interval = setInterval(refreshUnreadCount, POLL_INTERVAL_MS);
    return () => clearInterval(interval);
  }, [refreshUnreadCount]);

  useEffect(() => {
    function handleClickOutside(e: MouseEvent) {
      if (containerRef.current && !containerRef.current.contains(e.target as Node)) {
        setOpen(false);
      }
    }
    document.addEventListener('mousedown', handleClickOutside);
    return () => document.removeEventListener('mousedown', handleClickOutside);
  }, []);

  const toggleOpen = () => {
    const next = !open;
    setOpen(next);
    if (next) loadNotifications();
  };

  const handleMarkAsRead = async (n: Notification) => {
    if (n.read) return;
    setNotifications((prev) => prev.map((x) => (x.id === n.id ? { ...x, read: true } : x)));
    setUnreadCount((c) => Math.max(0, c - 1));
    try {
      await markAsRead(n.id);
    } catch {
      loadNotifications(); // reconcile with server on failure
    }
  };

  const handleMarkAllAsRead = async () => {
    setNotifications((prev) => prev.map((n) => ({ ...n, read: true })));
    setUnreadCount(0);
    try {
      await markAllAsRead();
    } catch {
      loadNotifications();
    }
  };

  return (
    <div className="notification-bell" ref={containerRef}>
      <button onClick={toggleOpen} className="notification-bell__trigger" aria-label="Notifications">
        🔔
        {unreadCount > 0 && <span className="notification-bell__badge">{unreadCount}</span>}
      </button>

      {open && (
        <div className="notification-bell__dropdown">
          <div className="notification-bell__header">
            <strong>Notifications</strong>
            {unreadCount > 0 && (
              <button onClick={handleMarkAllAsRead} className="link-button">
                Mark all as read
              </button>
            )}
          </div>

          {loading && <p className="notification-bell__empty">Loading…</p>}
          {!loading && notifications.length === 0 && (
            <p className="notification-bell__empty">No notifications yet.</p>
          )}

          <ul className="notification-bell__list">
            {notifications.map((n) => (
              <li key={n.id} className={n.read ? '' : 'notification-bell__item--unread'}>
                <Link
                  to={`/expenses/${n.expense_id}`}
                  onClick={() => {
                    handleMarkAsRead(n);
                    setOpen(false);
                  }}
                >
                  <p className="notification-bell__message">{n.message}</p>
                  <span className="notification-bell__time">
                    {new Date(n.created_at).toLocaleString()}
                  </span>
                </Link>
              </li>
            ))}
          </ul>
        </div>
      )}
    </div>
  );
}