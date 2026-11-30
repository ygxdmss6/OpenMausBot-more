import { describe, expect, it } from "vitest";
import { computeMobileViewportMetrics } from "./mobile-viewport";

describe("computeMobileViewportMetrics", () => {
  it("disables mobile overrides on desktop viewports", () => {
    const metrics = computeMobileViewportMetrics({
      innerWidth: 1280,
      innerHeight: 800,
      visualHeight: 800,
      visualOffsetTop: 0,
      keyboardBaselineHeight: 800,
    });
    expect(metrics.active).toBe(false);
    expect(metrics.keyboardOpen).toBe(false);
    expect(metrics.offsetTopPx).toBe(0);
  });

  it("tracks offsetTop and visible height only while keyboard is open on iOS standalone PWA", () => {
    const resting = computeMobileViewportMetrics({
      innerWidth: 390,
      innerHeight: 852,
      visualHeight: 852,
      visualOffsetTop: 0,
      keyboardBaselineHeight: 0,
      editableFocused: false,
    });
    expect(resting).toEqual({
      active: true,
      heightPx: 852,
      offsetTopPx: 0,
      keyboardOpen: false,
      nextBaselineHeight: 852,
    });

    const withKeyboard = computeMobileViewportMetrics({
      innerWidth: 390,
      innerHeight: 852,
      visualHeight: 472,
      visualOffsetTop: 262,
      keyboardBaselineHeight: resting.nextBaselineHeight,
      editableFocused: true,
    });
    expect(withKeyboard.active).toBe(true);
    expect(withKeyboard.keyboardOpen).toBe(true);
    expect(withKeyboard.heightPx).toBe(472);
    expect(withKeyboard.offsetTopPx).toBe(262);
    expect(withKeyboard.nextBaselineHeight).toBe(852);
  });

  it("resets offsetTop and clears keyboard state when keyboard closes", () => {
    const afterClose = computeMobileViewportMetrics({
      innerWidth: 390,
      innerHeight: 852,
      visualHeight: 852,
      visualOffsetTop: 40,
      keyboardBaselineHeight: 852,
      editableFocused: false,
    });
    expect(afterClose.keyboardOpen).toBe(false);
    expect(afterClose.offsetTopPx).toBe(0);
    expect(afterClose.heightPx).toBe(852);
  });
});
