import {
  http,
} from '@kit.NetworkKit';
import { NetworkRequestTrace, networkRequestDiagnostics } from './NetworkRequestDiagnostics';

const ACTIVE_HTTP_REQUESTS: http.HttpRequest[] = [];
const RETIRED_HTTP_REQUESTS: http.HttpRequest[] = [];
const IDLE_HTTP_REQUESTS: http.HttpRequest[] = [];
const VOLATILE_HTTP_REQUESTS: http.HttpRequest[] = [];
const HTTP_REQUEST_TRACES: Map<http.HttpRequest, NetworkRequestTrace> = new Map();
const HTTP_REQUEST_CLEANUP_QUIET_MS: number = 30000;
const HTTP_REQUEST_CLEANUP_STEP_MS: number = 500;
const MAX_IDLE_HTTP_REQUESTS: number = 6;
const IDLE_HTTP_REQUEST_TTL_MS: number = 120000;
let cleanupTimer: number = -1;
let activityGeneration: number = 0;
let lastActivityAt: number = 0;

export function acquireHttpRequest(source: string = 'app'): http.HttpRequest {
  const request = http.createHttp();
  activityGeneration++;
  lastActivityAt = Date.now();
  removeRequest(RETIRED_HTTP_REQUESTS, request);
  removeRequest(VOLATILE_HTTP_REQUESTS, request);
  if (ACTIVE_HTTP_REQUESTS.indexOf(request) < 0) {
    ACTIVE_HTTP_REQUESTS.push(request);
  }
  cancelCleanupTimer();
  if (networkRequestDiagnostics.enabled()) {
    HTTP_REQUEST_TRACES.set(request, new NetworkRequestTrace('networkkit-http'));
    recordHttpStage(request, 'acquire', ' source=' + source);
  }
  return request;
}

export function markHttpRequestVolatile(request: http.HttpRequest): void {
  if (VOLATILE_HTTP_REQUESTS.indexOf(request) < 0) {
    VOLATILE_HTTP_REQUESTS.push(request);
  }
}

export function releaseHttpRequest(request: http.HttpRequest): void {
  activityGeneration++;
  lastActivityAt = Date.now();
  removeRequest(ACTIVE_HTTP_REQUESTS, request);
  removeRequest(VOLATILE_HTTP_REQUESTS, request);
  if (RETIRED_HTTP_REQUESTS.indexOf(request) < 0) {
    RETIRED_HTTP_REQUESTS.push(request);
  }
  recordHttpStage(request, 'retire');
  scheduleCleanup(HTTP_REQUEST_CLEANUP_QUIET_MS);
}

/**
 * Tracks native HTTP tasks so completed handles are not destroyed while another app request is entering the system
 * curl multi loop. Some HarmonyOS builds can otherwise race handle removal against socket dispatch.
 */
export function trackHttpRequest(request: http.HttpRequest): void {
  activityGeneration++;
  lastActivityAt = Date.now();
  removeRequest(RETIRED_HTTP_REQUESTS, request);
  if (ACTIVE_HTTP_REQUESTS.indexOf(request) < 0) {
    ACTIVE_HTTP_REQUESTS.push(request);
  }
  cancelCleanupTimer();
}

export function retireHttpRequest(request: http.HttpRequest): void {
  releaseHttpRequest(request);
}

export function cancelHttpRequest(request: http.HttpRequest): void {
  activityGeneration++;
  lastActivityAt = Date.now();
  if (ACTIVE_HTTP_REQUESTS.indexOf(request) >= 0) {
    cancelCleanupTimer();
    recordHttpStage(request, 'cancel-requested');
  }
}

export function recordHttpStage(request: http.HttpRequest, stage: string, details: string = ''): void {
  const trace = HTTP_REQUEST_TRACES.get(request);
  if (trace !== undefined && networkRequestDiagnostics.enabled()) {
    trace.record(stage, ' active=' + ACTIVE_HTTP_REQUESTS.length.toString() +
      ' retired=' + RETIRED_HTTP_REQUESTS.length.toString() + details);
  }
}

export function hasActiveHttpRequests(): boolean {
  return ACTIVE_HTTP_REQUESTS.length > 0;
}

function removeRequest(items: http.HttpRequest[], request: http.HttpRequest): boolean {
  const index = items.indexOf(request);
  if (index >= 0) {
    items.splice(index, 1);
    return true;
  }
  return false;
}

function cancelCleanupTimer(): void {
  if (cleanupTimer >= 0) {
    clearTimeout(cleanupTimer);
    cleanupTimer = -1;
  }
}

function scheduleCleanup(delayMs: number): void {
  cancelCleanupTimer();
  const generation = activityGeneration;
  cleanupTimer = setTimeout(() => {
    cleanupTimer = -1;
    if (generation !== activityGeneration) {
      return;
    }
    cleanupRetiredRequest();
  }, delayMs);
}

function cleanupRetiredRequest(): void {
  if (ACTIVE_HTTP_REQUESTS.length > 0) {
    scheduleCleanup(HTTP_REQUEST_CLEANUP_QUIET_MS);
    return;
  }
  const idleFor = Date.now() - lastActivityAt;
  if (IDLE_HTTP_REQUESTS.length > 0 && idleFor >= IDLE_HTTP_REQUEST_TTL_MS) {
    const expired = IDLE_HTTP_REQUESTS.shift();
    if (expired !== undefined) {
      try {
        expired.destroy();
      } catch (_error) {
      }
      scheduleCleanup(HTTP_REQUEST_CLEANUP_STEP_MS);
      return;
    }
  }
  const quietFor = idleFor;
  if (quietFor < HTTP_REQUEST_CLEANUP_QUIET_MS && RETIRED_HTTP_REQUESTS.length === 0) {
    scheduleCleanup(HTTP_REQUEST_CLEANUP_QUIET_MS - quietFor);
    return;
  }
  const request = RETIRED_HTTP_REQUESTS.shift();
  if (request !== undefined) {
    recordHttpStage(request, 'destroy-start');
    try {
      request.destroy();
      recordHttpStage(request, 'destroyed');
    } catch (_error) {
      recordHttpStage(request, 'destroy-failed');
    } finally {
      HTTP_REQUEST_TRACES.delete(request);
    }
  }
  if (RETIRED_HTTP_REQUESTS.length > 0 || IDLE_HTTP_REQUESTS.length > 0) {
    scheduleCleanup(HTTP_REQUEST_CLEANUP_STEP_MS);
  }
}

export class AsyncRequestGate {
  private generation: number = 0;

  begin(): number {
    this.generation++;
    return this.generation;
  }

  snapshot(): number {
    return this.generation;
  }

  isCurrent(generation: number): boolean {
    return generation === this.generation;
  }
}
