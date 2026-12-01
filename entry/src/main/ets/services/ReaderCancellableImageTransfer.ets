import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { http } from '@kit.NetworkKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { ReaderImageDemand } from './ReaderImageRequestControl';
import { NetworkRequestTrace } from './NetworkRequestDiagnostics';

let activeReaderSessions: number = 0;

export interface ReaderTransferResult {
  statusCode: number;
  header: Object;
}

// Keep the existing transport for fronting and custom proxies, rather than lose
// their API 26 features. Stop obsolete transfers at the next body write instead
// of removing an active handle with Session.cancel during socket dispatch.
export function supportsCancellableReaderTransfer(fronted: boolean, options: http.HttpRequestOptions): boolean {
  if (!canIUse('SystemCapability.Collaboration.RemoteCommunication') ||
    (deviceInfo.apiAvailable('26.0.0') && options.usingSocks5Proxy !== undefined)) {
    return false;
  }
  return !fronted &&
    (options.usingProxy === undefined || typeof options.usingProxy === 'boolean');
}

class ReaderTransferSink implements rcp.WriteFile {
  oversized: boolean = false;
  stoppedOnWrite: boolean = false;
  private cancelled: boolean = false;
  private sealed: boolean = false;
  private acceptedBytes: number = 0;
  private pending: Promise<number> = Promise.resolve(0);
  private file: fs.File;
  private demand: ReaderImageDemand;
  private maxBytes: number;

  constructor(file: fs.File, demand: ReaderImageDemand, maxBytes: number) {
    this.file = file;
    this.demand = demand;
    this.maxBytes = maxBytes;
  }

  cancel(): void {
    this.cancelled = true;
  }

  write(buffer: ArrayBuffer): Promise<number> {
    if (this.sealed) {
      return Promise.reject(new Error('Reader image destination is closed'));
    }
    if (this.cancelled || this.demand.cancelled) {
      this.stoppedOnWrite = true;
      return Promise.reject(new Error('Reader image request cancelled'));
    }
    // Include queued buffers in the cap, before they can retain more memory.
    if (this.acceptedBytes + buffer.byteLength > this.maxBytes) {
      this.oversized = true;
      return Promise.reject(new Error('Image response exceeds size limit'));
    }
    this.acceptedBytes += buffer.byteLength;
    // Serialize writes, including platforms that enqueue more than one callback.
    this.pending = this.pending.then(() => this.writeChunk(buffer));
    return this.pending;
  }

  finish(): Promise<number> {
    // Seal before awaiting the queue, so a late native callback cannot append
    // a write after cleanup has captured the last pending operation.
    this.sealed = true;
    return this.pending;
  }

  private async writeChunk(buffer: ArrayBuffer): Promise<number> {
    if (this.cancelled || this.demand.cancelled) {
      this.stoppedOnWrite = true;
      // A zero-byte short write is retried on some builds; rejection ends the
      // transfer with WRITE_ERROR from its own receive path, not Session.cancel.
      throw new Error('Reader image request cancelled');
    }
    let written = 0;
    while (written < buffer.byteLength) {
      if (this.cancelled || this.demand.cancelled) {
        this.stoppedOnWrite = true;
        throw new Error('Reader image request cancelled');
      }
      const count = await fs.write(this.file.fd, written === 0 ? buffer : buffer.slice(written));
      if (!Number.isInteger(count) || count <= 0 || count > buffer.byteLength - written) {
        throw new Error('Image file write failed');
      }
      written += count;
    }
    return written;
  }
}

class ReaderCancellableImageTransfer {
  async download(url: string, options: http.HttpRequestOptions, temporary: string, demand: ReaderImageDemand,
    maxBytes: number, onProgress: (received: number, total: number) => void): Promise<ReaderTransferResult> {
    if (demand.cancelled) {
      throw new Error('Reader image request cancelled');
    }
    const request = new rcp.Request(url, 'GET', options.header as Record<string, string>);
    let file: fs.File | undefined = undefined;
    let sink: ReaderTransferSink | undefined = undefined;
    let session: rcp.Session | undefined = undefined;
    let transferred: boolean = false;
    let reportProgress: boolean = false;
    const trace = new NetworkRequestTrace('rcp-stream');
    const transfer: rcp.TransferConfiguration = {
      timeout: { connectMs: options.connectTimeout, transferMs: options.readTimeout }
    };
    if (deviceInfo.apiAvailable('26.0.0') && options.reuseConnections === false) {
      transfer.connectionReusePolicy = 'forbidden';
    }
    request.configuration = {
      transfer: transfer,
      proxy: options.usingProxy === false ? 'no-proxy' : 'system',
      tracing: {
        httpEventsHandler: {
          onDownloadProgress: (total: number, received: number) => {
            if (!reportProgress || demand.cancelled) {
              return;
            }
            try {
              onProgress(received, total);
            } catch (_error) {
              reportProgress = false;
              trace.record('progress-handler-failed');
            }
          }
        }
      }
    };
    if (options.dnsOverHttps !== undefined) {
      request.configuration.dns = { dnsOverHttps: { url: options.dnsOverHttps } };
    }
    const abort = (): void => {
      sink?.cancel();
      trace.record('cancel-requested');
    };
    demand.abort = abort;
    try {
      file = await fs.open(temporary, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      if (demand.cancelled) {
        throw new Error('Reader image request cancelled');
      }
      sink = new ReaderTransferSink(file, demand, maxBytes);
      request.destination = { kind: 'file', file: sink };
      session = rcp.createSession();
      activeReaderSessions++;
      trace.record('fetch-start', ' active=' + activeReaderSessions.toString() +
        ' doh=' + (options.dnsOverHttps !== undefined).toString());
      console.info('ReaderImageQueue: start page=' + (demand.index + 1).toString() +
        ' priority=' + demand.priority.toString() + ' transport=rcp-stream');
      reportProgress = true;
      const response = await session.fetch(request);
      reportProgress = false;
      trace.record('fetch-complete', ' status=' + response.statusCode.toString());
      // A successful fetch must not commit an image if its queued file write failed.
      await sink.finish();
      if (demand.cancelled) {
        throw new Error('Reader image request cancelled');
      }
      if (sink.oversized) {
        throw new Error('Image response exceeds size limit');
      }
      transferred = true;
      return { statusCode: response.statusCode, header: response.headers };
    } catch (error) {
      reportProgress = false;
      const code = (error as BusinessError)?.code;
      trace.record('failed', ' code=' + (typeof code === 'number' ? code.toString() : 'none') +
        ' cancelled=' + demand.cancelled.toString());
      if (demand.cancelled) {
        console.info('ReaderImageQueue: cancelled page=' + (demand.index + 1).toString() +
          ' code=' + String(code) + ' bodyStopped=' + (sink?.stoppedOnWrite === true).toString());
        throw new Error('Reader image request cancelled');
      }
      if (sink?.oversized) {
        throw new Error('Image response exceeds size limit');
      }
      // Preserve the retry/DoH fallback categories used by ReaderImageCache.
      if (code === 1007900028) {
        throw new Error('Image network timeout');
      }
      if (code === 1007900006) {
        throw new Error('Image DNS lookup failed');
      }
      if (code === 1007900018) {
        throw new Error('Image transfer incomplete');
      }
      if (code === 1007900056) {
        throw new Error('Image network connection interrupted');
      }
      throw new Error(String(error));
    } finally {
      if (demand.abort === abort) {
        demand.abort = () => {};
      }
      try {
        // Let queued writes settle before releasing the destination.
        await sink?.finish().catch(() => 0);
        if (file !== undefined) {
          await fs.close(file);
        }
      } catch (error) {
        trace.record('destination-close-failed');
        if (transferred) {
          throw new Error(String(error));
        }
      } finally {
        if (session !== undefined) {
          trace.record('close-start', ' active=' + activeReaderSessions.toString());
          try {
            session.close();
            trace.record('closed', ' active=' + (activeReaderSessions - 1).toString());
          } catch (error) {
            const code = (error as BusinessError)?.code;
            trace.record('close-failed', ' code=' + (typeof code === 'number' ? code.toString() : 'none'));
          } finally {
            activeReaderSessions--;
          }
        }
      }
    }
  }
}

export const readerCancellableImageTransfer: ReaderCancellableImageTransfer = new ReaderCancellableImageTransfer();
