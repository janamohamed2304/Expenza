import  client  from './client';
import type { Notification, NotificationsResponse } from '../types';

export const getNotifications = async (
  page = 1,
  perPage = 20
): Promise<NotificationsResponse> => {
  const { data } = await client.get<NotificationsResponse>('/notifications', {
    params: { page, per_page: perPage },
  });
  return data;
};

export const getUnreadCount = async (): Promise<number> => {
  const { data } = await client.get<{ unread_count: number }>('/notifications/unread_count');
  return data.unread_count;
};

export const markAsRead = async (id: number): Promise<Notification> => {
  const { data } = await client.patch<Notification>(`/notifications/${id}/mark_as_read`);
  return data;
};

export const markAllAsRead = async (): Promise<void> => {
  await client.patch('/notifications/mark_all_as_read');
};