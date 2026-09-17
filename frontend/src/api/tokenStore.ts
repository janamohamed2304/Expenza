// Deliberately not persisted (no localStorage/sessionStorage): a short-lived
// access token only needs to live as long as the tab is open. The refresh
// token (httpOnly cookie, invisible to this code) is what survives reloads.
let accessToken: string | null = null;

export function getAccessToken(): string | null {
  return accessToken;
}

export function setAccessToken(token: string | null): void {
  accessToken = token;
}

export function clearAccessToken(): void {
  accessToken = null;
}
