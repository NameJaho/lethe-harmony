import { createHash, timingSafeEqual } from "node:crypto";

export function tokenMatches(candidate: string | null | undefined, secret: string): boolean {
  if (!candidate) return false;
  const digest = (value: string) => createHash("sha256").update(value).digest();
  return timingSafeEqual(digest(candidate), digest(secret));
}

export function bearerToken(header: string | undefined): string | undefined {
  return header?.match(/^Bearer ([^\s]+)$/i)?.[1];
}
