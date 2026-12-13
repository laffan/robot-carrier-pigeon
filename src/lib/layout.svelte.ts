/**
 * Window size classes and the on-screen keyboard.
 *
 * Carrier was laid out for iPad. On a phone-sized window (compact: narrow, or
 * short as in a landscape iPhone) a few things change: actions move to the
 * bottom of the screen, replies open in the compose sheet, tap targets grow
 * to 44 pt and text follows the system text size (Dynamic Type). A full-size
 * iPad window is not compact, so it looks exactly as before.
 */

/** Below this width, or this height, the window counts as compact. */
export const COMPACT_WIDTH = 640;
export const COMPACT_HEIGHT = 500;
/** The list beside the open conversation needs this much room. */
export const TWO_PANE_WIDTH = 900;
export const SIDEBAR_WIDTH = 1280;
/** A visual viewport this much shorter than the window is the keyboard. */
export const KEYBOARD_MIN = 80;

export interface SizeClass {
  compact: boolean;
  twoPane: boolean;
  persistentSidebar: boolean;
}

export function sizeClass(width: number, height: number): SizeClass {
  const shortWindow = height < COMPACT_HEIGHT;
  return {
    compact: width < COMPACT_WIDTH || shortWindow,
    // A landscape iPhone Plus or Pro Max is over 900 points wide but only
    // about 430 tall: one pane at a time reads better there.
    twoPane: width >= TWO_PANE_WIDTH && !shortWindow,
    persistentSidebar: width >= SIDEBAR_WIDTH && !shortWindow,
  };
}

/**
 * How much of the window the keyboard covers, from the visual viewport.
 * `top` is how far iOS has panned the page up to show the focused field.
 */
export function keyboardInset(windowHeight: number, viewportHeight: number, viewportTop: number): number {
  const hidden = Math.round(windowHeight - viewportHeight - viewportTop);
  return hidden >= KEYBOARD_MIN ? hidden : 0;
}

/** The phone's base text size for a system body size (17 pt at the default setting). */
export function phoneRootSize(systemBody: number): number {
  if (!Number.isFinite(systemBody) || systemBody <= 0) return 16;
  // 16 px at the default size, scaled with Dynamic Type, within reason so
  // the largest accessibility sizes don't break every row.
  return Math.min(26, Math.max(14, Math.round((systemBody * 16) / 17)));
}

class Layout {
  width = $state(typeof window !== "undefined" ? window.innerWidth : 1024);
  height = $state(typeof window !== "undefined" ? window.innerHeight : 768);
  /** Height of the window the keyboard covers, in CSS pixels. */
  keyboard = $state(0);

  readonly size = $derived(sizeClass(this.width, this.height));
  readonly compact = $derived(this.size.compact);
  readonly twoPane = $derived(this.size.twoPane);
  readonly persistentSidebar = $derived(this.size.persistentSidebar);

  /** Tracks the window, the keyboard and the text size. Returns a cleanup. */
  start(): () => void {
    const root = document.documentElement;
    const vv = window.visualViewport;
    const update = () => {
      this.width = window.innerWidth;
      this.height = window.innerHeight;
      const vh = vv?.height ?? window.innerHeight;
      const top = vv?.offsetTop ?? 0;
      this.keyboard = keyboardInset(window.innerHeight, vh, top);
      // Sheets size themselves to the part of the window above the keyboard.
      root.style.setProperty("--vvh", `${vh}px`);
      root.style.setProperty("--vvtop", `${Math.max(0, top)}px`);
      root.style.setProperty("--kb", `${this.keyboard}px`);
      root.classList.toggle("kb-open", this.keyboard > 0);
      root.classList.toggle("compact", this.compact);
      this.applyTextSize();
    };
    const onVisible = () => document.visibilityState === "visible" && update();
    update();
    window.addEventListener("resize", update);
    vv?.addEventListener("resize", update);
    vv?.addEventListener("scroll", update);
    // The text size can change in Settings while Carrier is in the background.
    document.addEventListener("visibilitychange", onVisible);
    return () => {
      window.removeEventListener("resize", update);
      vv?.removeEventListener("resize", update);
      vv?.removeEventListener("scroll", update);
      document.removeEventListener("visibilitychange", onVisible);
    };
  }

  /**
   * Text sizes are written as fractions of the root size (calc(13rem / 15)),
   * so the root is the one knob. Outside compact windows it stays at 15 px.
   * On a phone it follows the system text size: WebKit resolves the
   * -apple-system-body font to the size chosen in Settings › Display & Text
   * Size; other browsers don't know it and get 16 px.
   */
  private applyTextSize() {
    const root = document.documentElement;
    if (!this.compact) {
      root.style.removeProperty("--root-size");
      return;
    }
    const probe = document.createElement("span");
    probe.style.font = "-apple-system-body";
    probe.style.position = "absolute";
    probe.style.visibility = "hidden";
    document.body.appendChild(probe);
    const body = probe.style.font ? parseFloat(getComputedStyle(probe).fontSize) : NaN;
    probe.remove();
    root.style.setProperty("--root-size", `${phoneRootSize(body)}px`);
  }
}

export const layout = new Layout();

// ---- menus ------------------------------------------------------------------

export interface Rect {
  top: number;
  bottom: number;
  left: number;
  right: number;
}

export interface MenuPlacement {
  top: number;
  left: number;
}

/**
 * Where a menu of size w × h goes for a button at `anchor`: below it, or
 * above it when there's no room below, and always inside the window.
 */
export function placeMenu(
  anchor: Rect,
  size: { width: number; height: number },
  view: { width: number; height: number },
  align: "left" | "right",
  margin = 8,
  gap = 6,
): MenuPlacement {
  const below = anchor.bottom + gap;
  const above = anchor.top - gap - size.height;
  let top = below;
  if (below + size.height > view.height - margin && above >= margin) top = above;
  top = Math.max(margin, Math.min(top, view.height - margin - size.height));
  let left = align === "left" ? anchor.left : anchor.right - size.width;
  left = Math.max(margin, Math.min(left, view.width - margin - size.width));
  return { top: Math.round(top), left: Math.round(left) };
}

// ---- pinch zoom in message bodies ----------------------------------------------

/** How far past "fit to width" a message can be zoomed in. */
export const MAX_ZOOM = 3;

/** The zoom for a pinch: the start zoom scaled by the finger spread, within limits. */
export function pinchZoom(startZoom: number, startDistance: number, distance: number, fit: number): number {
  if (startDistance <= 0) return startZoom;
  const z = startZoom * (distance / startDistance);
  return clampZoom(z, fit);
}

export function clampZoom(zoom: number, fit: number): number {
  return Math.min(Math.max(fit, 1) * MAX_ZOOM, Math.max(fit, zoom));
}

/** Double tap: from fit to actual size (or twice, for a message that already fits), and back. */
export function doubleTapZoom(current: number, fit: number): number {
  if (current > fit * 1.05) return fit;
  return fit < 0.85 ? 1 : clampZoom(fit * 2, fit);
}

/**
 * Keeps the point between the fingers still while the zoom changes. Points
 * are relative to the message frame; `scrollLeft` is the frame's own
 * sideways scroll. Returns the new sideways scroll and how far the
 * conversation should scroll down.
 */
export function zoomAnchor(
  point: { x: number; y: number },
  scrollLeft: number,
  from: number,
  to: number,
): { scrollLeft: number; scrollDown: number } {
  const cx = (scrollLeft + point.x) / from;
  const cy = point.y / from;
  return { scrollLeft: Math.max(0, cx * to - point.x), scrollDown: cy * (to - from) };
}
