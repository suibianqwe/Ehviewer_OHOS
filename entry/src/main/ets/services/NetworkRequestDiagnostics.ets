import { DiagnosticLogFile } from './DiagnosticLogFile';
import { ehSettingsStore } from './EhSettingsStore';

const MAX_PENDING_EVENTS: number = 128;
const FLUSH_INTERVAL_MS: number = 1000;
const processStart: string = Date.now().toString(36);
let sequence: number = 0;

class NetworkRequestDiagnostics {
  private file: DiagnosticLogFile = new DiagnosticLogFile('ehviewer_network_requests.log', 128 * 1024);
  private directory: string = '';
  private events: string[] = [];
  private dropped: number = 0;
  private timer: number = -1;
  private writing: Promise<void> | undefined = undefined;

  initialize(directory: string): void {
    this.directory = directory;
  }

  enabled(): boolean {
    return this.directory.length > 0 && ehSettingsStore.getValue('save_crash_log', 'Off') === 'On';
  }

  record(line: string): void {
    if (!this.enabled()) return;
    if (this.events.length === MAX_PENDING_EVENTS) {
      this.events.shift();
      this.dropped++;
    }
    this.events.push(new Date().toISOString() + ' ' + line);
    this.schedule();
  }

  async read(directory: string): Promise<string> {
    await this.writing;
    await this.flush();
    return await this.file.read(directory);
  }

  async clear(directory: string): Promise<void> {
    this.reset();
    await this.file.clear(directory);
  }

  private schedule(): void {
    if (this.timer >= 0 || this.writing !== undefined || this.events.length === 0) return;
    this.timer = setTimeout(() => {
      this.timer = -1;
      void this.flush();
    }, FLUSH_INTERVAL_MS);
  }

  private reset(): void {
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    this.events = [];
    this.dropped = 0;
  }

  private async flush(): Promise<void> {
    if (!this.enabled()) {
      this.reset();
      return;
    }
    if (this.writing !== undefined || this.events.length === 0) return;
    const dropped = this.dropped > 0 ? '[Earlier events dropped: ' + this.dropped.toString() + ']\n' : '';
    const batch = dropped + this.events.join('\n') + '\n';
    this.reset();
    this.writing = this.file.append(this.directory, batch);
    try {
      await this.writing;
    } finally {
      this.writing = undefined;
      this.schedule();
    }
  }
}

export const networkRequestDiagnostics: NetworkRequestDiagnostics = new NetworkRequestDiagnostics();

// Callers supply stage names and counters only. Request URLs, headers and
// exception messages are deliberately absent from these breadcrumbs.
export class NetworkRequestTrace {
  private id: string = processStart + '-' + (++sequence).toString(36);
  private startedAt: number = Date.now();
  private transport: string;

  constructor(transport: string) {
    this.transport = transport;
  }

  record(stage: string, details: string = ''): void {
    if (!networkRequestDiagnostics.enabled()) return;
    networkRequestDiagnostics.record('id=' + this.id + ' transport=' + this.transport + ' stage=' + stage +
      ' elapsedMs=' + Math.max(0, Date.now() - this.startedAt).toString() + details);
  }
}
