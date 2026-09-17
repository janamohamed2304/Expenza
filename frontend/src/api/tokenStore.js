// Deliberately not persisted (no localStorage/sessionStorage): a short-lived
// access token only needs to live as long as the tab is open. The refresh
// token (httpOnly cookie, invisible to this code) is what survives reloads.
let accessToken = null;

export function getAccessToken() {
  return accessToken;
}

export function setAccessToken(token) {
  accessToken = token;
}

export function clearAccessToken() {
  accessToken = null;
}