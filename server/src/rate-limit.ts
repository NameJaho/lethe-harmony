interface Window {
  count: number;
  resetAt: number;
}

export class RateLimiter {
  private readonly windows = new Map<string, Window>();

  constructor(private readonly maximum: number, private readonly durationMs: number) {}

  take(key: string, now: number): number {
    let window = this.windows.get(key);
    if (!window || window.resetAt <= now) {
      window = { count: 0, resetAt: now + this.durationMs };
      this.windows.set(key, window);
    }
    if (window.count >= this.maximum) return Math.ceil((window.resetAt - now) / 1000);
    window.count++;
    return 0;
  }

  cleanup(now: number): void {
    for (const [key, window] of this.windows) {
      if (window.resetAt <= now) this.windows.delete(key);
    }
  }
}
