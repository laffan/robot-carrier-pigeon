import { describe, expect, it } from "vitest";
import {
  MAX_ZOOM,
  clampZoom,
  doubleTapZoom,
  keyboardInset,
  phoneRootSize,
  pinchZoom,
  placeMenu,
  sizeClass,
  zoomAnchor,
} from "../layout.svelte";

describe("size classes", () => {
  it("keeps every iPad window size as it was", () => {
    // iPad Pro 13" landscape and portrait, iPad Air 11" portrait, iPad mini portrait.
    expect(sizeClass(1376, 1032)).toEqual({ compact: false, twoPane: true, persistentSidebar: true });
    expect(sizeClass(1032, 1376)).toEqual({ compact: false, twoPane: true, persistentSidebar: false });
    expect(sizeClass(820, 1180)).toEqual({ compact: false, twoPane: false, persistentSidebar: false });
    expect(sizeClass(744, 1133)).toEqual({ compact: false, twoPane: false, persistentSidebar: false });
  });

  it("treats a portrait iPhone as compact", () => {
    expect(sizeClass(390, 844)).toEqual({ compact: true, twoPane: false, persistentSidebar: false });
    expect(sizeClass(440, 956)).toMatchObject({ compact: true, twoPane: false });
  });

  it("shows one pane at a time on a landscape iPhone, even a Pro Max", () => {
    expect(sizeClass(844, 390)).toMatchObject({ compact: true, twoPane: false });
    expect(sizeClass(956, 440)).toMatchObject({ compact: true, twoPane: false, persistentSidebar: false });
  });
});

describe("keyboard", () => {
  it("measures the part of the window under the keyboard", () => {
    expect(keyboardInset(844, 844, 0)).toBe(0);
    expect(keyboardInset(844, 508, 0)).toBe(336);
    // iOS panned the page up 40 px to show the field.
    expect(keyboardInset(844, 508, 40)).toBe(296);
  });

  it("ignores small differences that aren't a keyboard", () => {
    expect(keyboardInset(844, 800, 0)).toBe(0);
  });
});

describe("text size", () => {
  it("is 16 px at the default system size and follows Dynamic Type within limits", () => {
    expect(phoneRootSize(17)).toBe(16);
    expect(phoneRootSize(21)).toBe(20);
    expect(phoneRootSize(53)).toBe(26);
    expect(phoneRootSize(10)).toBe(14);
  });

  it("falls back to 16 px where the system size is unknown", () => {
    expect(phoneRootSize(NaN)).toBe(16);
    expect(phoneRootSize(0)).toBe(16);
  });
});

describe("menus", () => {
  const view = { width: 390, height: 844 };
  const size = { width: 220, height: 160 };

  it("opens below the button, right-aligned, as before", () => {
    const anchor = { top: 10, bottom: 54, left: 330, right: 374 };
    expect(placeMenu(anchor, size, view, "right")).toEqual({ top: 60, left: 154 });
  });

  it("opens above a button near the bottom of the screen", () => {
    const anchor = { top: 780, bottom: 824, left: 300, right: 344 };
    expect(placeMenu(anchor, size, view, "right")).toEqual({ top: 614, left: 124 });
  });

  it("stays inside the window", () => {
    const anchor = { top: 100, bottom: 144, left: 280, right: 300 };
    const p = placeMenu(anchor, { width: 320, height: 100 }, view, "left");
    expect(p.left + 320).toBeLessThanOrEqual(view.width - 8);
    expect(p.left).toBeGreaterThanOrEqual(8);
  });
});

describe("message zoom", () => {
  it("pinches between fit and three times past it", () => {
    const fit = 0.6;
    expect(pinchZoom(fit, 100, 200, fit)).toBeCloseTo(1.2);
    expect(pinchZoom(fit, 100, 50, fit)).toBe(fit);
    expect(pinchZoom(fit, 100, 1000, fit)).toBe(MAX_ZOOM);
    expect(clampZoom(5, 1)).toBe(MAX_ZOOM);
  });

  it("double tap goes from fit to actual size and back", () => {
    expect(doubleTapZoom(0.6, 0.6)).toBe(1);
    expect(doubleTapZoom(1, 0.6)).toBe(0.6);
    // A message that already fits doubles.
    expect(doubleTapZoom(1, 1)).toBe(2);
    expect(doubleTapZoom(2, 1)).toBe(1);
  });

  it("keeps the point between the fingers still", () => {
    // At fit 0.5 the point 100 px in shows content x = 200; at zoom 1 that's
    // at 200, so the frame scrolls 100 px sideways to keep it under the finger.
    const r = zoomAnchor({ x: 100, y: 300 }, 0, 0.5, 1);
    expect(r.scrollLeft).toBe(100);
    // Content 600 px down (300 / 0.5) moves to 600: the conversation scrolls 300.
    expect(r.scrollDown).toBe(300);
  });
});
