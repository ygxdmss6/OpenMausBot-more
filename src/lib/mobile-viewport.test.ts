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

  it("detects iOS standalone keyboard open and locks visible height without dropping baseline", () => {
    const resting = computeMobileViewportMetrics({
      innerWidth: 390,
      innerHeight: 844,
      visualHeight: 844,
      visualOffsetTop: 0,
      keyboardBaselineHeight: 0,
    });
    expect(resting).toEqual({
      active: true,
      heightPx: 844,
      offsetTopPx: 0,
      keyboardOpen: false,
      nextBaselineHeight: 844,
    });

    const withKeyboard = computeMobileViewportMetrics({
      innerWidth: 390,
      innerHeight: 844,
      visualHeight: 472,
      visualOffsetTop: 210,
      keyboardBaselineHeight: resting.nextBaselineHeight,
    });
    expect(withKeyboard.active).toBe(true);
    expect(withKeyboard.keyboardOpen).toBe(true);
    expect(withKeyboard.heightPx).toBe(472);
    expect(withKeyboard.offsetTopPx).toBe(210);
    expect(withKeyboard.nextBaselineHeight).toBe(844);
  });

  it("clears keyboard state when the software keyboard dismisses", () => {
    const afterClose = computeMobileViewportMetrics({
      innerWidth: 390,
      innerHeight: 844,
      visualHeight: 844,
      visualOffsetTop: 0,
      keyboardBaselineHeight: 844,
    });
    expect(afterClose.keyboardOpen).toBe(false);
    expect(afterClose.heightPx).toBe(844);
  });
});
