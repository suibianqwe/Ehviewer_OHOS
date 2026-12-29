import { FrameCallback, UIContext } from '@kit.ArkUI';
import { ReaderPreviewModel, READER_PAN_SETTLE_DURATION } from './ReaderCore';

interface PageSlideHost {
  active: () => boolean;
  index: () => number;
  width: () => number;
  neighbor: (direction: number) => number;
  isPaired: (target: number) => boolean;
  commit: (index: number) => void;
  ui: () => UIContext;
}

// Keep one callback per animation, driven by the display clock rather than a timer.
class SlideFrames extends FrameCallback {
  private start: number = -1;
  private context: UIContext;
  private duration: number;
  private step: (progress: number) => boolean;

  constructor(context: UIContext, durationMs: number, step: (progress: number) => boolean) {
    super();
    this.context = context;
    this.duration = durationMs * 1000000;
    this.step = step;
  }

  onFrame(time: number): void {
    if (this.start < 0) this.start = time;
    const t = Math.min(1, Math.max(0, (time - this.start) / this.duration));
    if (this.step(1 - (1 - t) * (1 - t)) && t < 1) this.context.postFrameCallback(this);
  }
}

@Observed
export class ReaderPageSlide {
  private host: PageSlideHost;
  private mountedPageImages: Map<number, ReaderPreviewModel> = new Map<number, ReaderPreviewModel>();
  private slideRevision: number = 0;
  running: boolean = false;
  slideTarget: number = -1;
  offsetX: number = 0;

  constructor(host: PageSlideHost) {
    this.host = host;
  }

  mount(index: number, model: ReaderPreviewModel, mounted: boolean): void {
    if (mounted) {
      this.mountedPageImages.set(index, model);
      if (index === this.slideTarget && this.offsetX !== 0 && !this.host.isPaired(index)) {
        model.alignIncoming(Math.sign(this.offsetX));
      }
    } else if (this.mountedPageImages.get(index) === model) this.mountedPageImages.delete(index);
  }

  clear(): void {
    this.slideRevision++;
    this.running = false;
    this.slideTarget = -1;
    this.offsetX = 0;
  }

  private prepareNeighbor(target: number, direction: number): void {
    if (target < 0 || target === this.slideTarget || this.host.isPaired(target)) return;
    this.mountedPageImages.get(target)?.alignIncoming(direction);
  }

  private exposedFraction(dx: number): number {
    const direction = Math.sign(dx);
    if (this.slideTarget < 0 || direction * this.offsetX <= 0 ||
      this.host.neighbor(direction) !== this.slideTarget) return 0;
    // The full page enters as one unit, including both margins of a narrow image.
    const visible = Math.min(Math.abs(dx), Math.abs(this.offsetX));
    return Math.min(1, visible / Math.max(1, this.host.width()));
  }

  offsetFor(index: number, active: number): number {
    return index === active || index === this.slideTarget ? this.offsetX : 0;
  }

  drag(model: ReaderPreviewModel): void {
    if (this.running) this.clear();
    else this.slideRevision++;
    const dx = model.dragBeyondEdge();
    const direction = Math.sign(dx);
    const target = this.host.neighbor(direction);
    this.offsetX = dx;
    this.prepareNeighbor(target, direction);
    this.slideTarget = target;
  }

  release(model: ReaderPreviewModel, event: GestureEvent | undefined, render: (x: number, y: number) => void): void {
    if (!model.panning()) return;
    const vx = event?.velocityX ?? 0;
    const vy = event?.velocityY ?? 0;
    if (event !== undefined) model.panUpdate(event.offsetX, event.offsetY);
    const direction = event === undefined ? 0 : model.pageTurnDirection(this.exposedFraction(model.dragBeyondEdge()), vx);
    const target = this.host.neighbor(direction);
    const source = this.host.index();
    const image = this.mountedPageImages.get(source);
    const revision = ++this.slideRevision;
    const gesture = model.gestureRevision;
    const ui = this.host.ui();
    const current = (): boolean => {
      if (revision !== this.slideRevision) return false;
      if (source !== this.host.index() || !this.host.active() || gesture !== model.gestureRevision ||
        (image !== undefined && image !== this.mountedPageImages.get(source))) {
        this.clear();
        return false;
      }
      return true;
    };
    const animate = (duration: number, update: (t: number) => void, done: () => void): void => {
      ui.postFrameCallback(new SlideFrames(ui, duration, (t: number): boolean => {
        if (!current()) return false;
        update(t);
        if (t >= 1) done();
        return t < 1;
      }));
    };
    const startX = model.boundedX();
    const startY = model.currentOffsetY;
    const end = model.panDestination(event === undefined, vx, vy, target < 0 ? 0 : direction);
    const travel = event !== undefined && model.dragBeyondEdge() === 0 ?
      model.horizontalCoast(vx) : end[0] - startX;
    const move = (t: number): void => {
      // Stop horizontal motion on contact without stretching its remaining travel over the vertical coast.
      const x = travel < 0 ? Math.max(end[0], startX + travel * t) : Math.min(end[0], startX + travel * t);
      render(x, startY + (end[1] - startY) * t);
    };
    move(0);
    const out = this.offsetX;
    if (target < 0) {
      if (startX === end[0] && startY === end[1] && out === 0) {
        this.clear();
        return;
      }
      const coast = event !== undefined && Math.max(Math.abs(vx), Math.abs(vy)) >= 40;
      animate(coast ? 300 : READER_PAN_SETTLE_DURATION, (t: number) => {
        move(t);
        this.offsetX = out * (1 - t);
      }, () => { this.clear(); });
      return;
    }

    const width = this.host.width();
    this.prepareNeighbor(target, direction);
    this.slideTarget = target;
    this.running = true;
    const finish = (): void => {
      this.clear();
      if (this.host.neighbor(direction) === target) this.host.commit(target);
    };
    // The incoming page is already visible. Continue the drag without a second approach phase.
    animate(220, (t: number) => {
      if (startY !== end[1]) move(t);
      this.offsetX = out + (direction * width - out) * t;
    }, finish);
  }
}
