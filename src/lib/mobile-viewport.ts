// Synchronize the root container height with window.visualViewport on narrow
// mobile / iOS standalone PWA screens so opening a software keyboard never
// leaves a blank gap below the composer or pushes the top header behind the
// iOS status bar / Dynamic Island.

export interface ViewportSnapshot {
  innerWidth: number;
  innerHeight: number;
  visualHeight: number;
  visualOffsetTop: number;
  keyboardBaselineHeight: number;
}

export interface MobileViewportMetrics {
  active: boolean;
  heightPx: number;
  offsetTopPx: number;
  keyboardOpen: boolean;
  nextBaselineHeight: number;
}

export const MOBILE_VIEWPORT_MAX_WIDTH = 767.98;
const KEYBOARD_HEIGHT_THRESHOLD = 110;

export function computeMobileViewportMetrics(snapshot: ViewportSnapshot): MobileViewportMetrics {
  const active = snapshot.innerWidth <= MOBILE_VIEWPORT_MAX_WIDTH;
  if (!active) {
    return {
      active: false,
      heightPx: Math.max(0, Math.round(snapshot.innerHeight)),
      offsetTopPx: 0,
      keyboardOpen: false,
      nextBaselineHeight: Math.max(0, Math.round(snapshot.innerHeight)),
    };
  }
  const visualHeight = Math.max(120, Math.round(snapshot.visualHeight || snapshot.innerHeight));
  const layoutHeight = Math.max(visualHeight, Math.round(snapshot.innerHeight));
  const baseline = Math.max(layoutHeight, Math.round(snapshot.keyboardBaselineHeight || 0));
  // Detect software keyboard whether the browser shrinks visualViewport alone
  // (iOS Safari / standalone PWA) or shrinks both innerHeight & visualViewport.
  const heightDrop = baseline - visualHeight;
  const keyboardOpen = heightDrop >= KEYBOARD_HEIGHT_THRESHOLD;
  // When keyboard is closed, refresh baseline to follow address-bar or orientation changes.
  const nextBaselineHeight = keyboardOpen ? baseline : layoutHeight;
  return {
    active: true,
    heightPx: visualHeight,
    offsetTopPx: Math.max(0, Math.round(snapshot.visualOffsetTop || 0)),
    keyboardOpen,
    nextBaselineHeight,
  };
}

function isEditableElement(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false;
  const tag = target.tagName;
  return tag === "TEXTAREA" || tag === "INPUT" || target.isContentEditable;
}

export function installMobileViewportSync(): () => void {
  if (typeof window === "undefined" || typeof document === "undefined") return () => {};
  const root = document.documentElement;
  let baselineHeight = window.innerHeight || 0;
  let lastOrientationWidth = window.innerWidth || 0;
  let rafId = 0;
  let settleTimer = 0;

  const apply = () => {
    rafId = 0;
    const width = window.innerWidth || 0;
    if (Math.abs(width - lastOrientationWidth) > 40) {
      baselineHeight = window.innerHeight || 0;
      lastOrientationWidth = width;
    }
    const vv = window.visualViewport;
    const metrics = computeMobileViewportMetrics({
      innerWidth: width,
      innerHeight: window.innerHeight || 0,
      visualHeight: vv ? vv.height : (window.innerHeight || 0),
      visualOffsetTop: vv ? vv.offsetTop : 0,
      keyboardBaselineHeight: baselineHeight,
    });
    baselineHeight = metrics.nextBaselineHeight;

    if (!metrics.active) {
      root.style.removeProperty("--mobile-vvh");
      root.style.removeProperty("--mobile-vvt");
      root.removeAttribute("data-mobile-keyboard");
      return;
    }

    root.style.setProperty("--mobile-vvh", `${metrics.heightPx}px`);
    root.style.setProperty("--mobile-vvt", `${metrics.offsetTopPx}px`);
    if (metrics.keyboardOpen) {
      root.setAttribute("data-mobile-keyboard", "true");
    } else {
      root.removeAttribute("data-mobile-keyboard");
    }

    // Prevent iOS Safari / standalone PWA from panning the document root above
    // the notch/status bar when focusing the composer or closing the keyboard.
    if (window.scrollY !== 0 || window.scrollX !== 0) {
      window.scrollTo(0, 0);
    }
  };

  const schedule = () => {
    if (rafId) return;
    rafId = window.requestAnimationFrame(apply);
  };

  const onFocusChange = (event: FocusEvent) => {
    if (!isEditableElement(event.target)) return;
    schedule();
    window.clearTimeout(settleTimer);
    settleTimer = window.setTimeout(apply, 180);
  };

  const onOrientation = () => {
    baselineHeight = 0;
    schedule();
    window.clearTimeout(settleTimer);
    settleTimer = window.setTimeout(apply, 260);
  };

  apply();
  window.addEventListener("resize", schedule, { passive: true });
  window.addEventListener("orientationchange", onOrientation, { passive: true });
  window.addEventListener("focusin", onFocusChange, { passive: true });
  window.addEventListener("focusout", onFocusChange, { passive: true });
  const vv = window.visualViewport;
  vv?.addEventListener("resize", schedule, { passive: true });
  vv?.addEventListener("scroll", schedule, { passive: true });

  return () => {
    if (rafId) window.cancelAnimationFrame(rafId);
    window.clearTimeout(settleTimer);
    window.removeEventListener("resize", schedule);
    window.removeEventListener("orientationchange", onOrientation);
    window.removeEventListener("focusin", onFocusChange);
    window.removeEventListener("focusout", onFocusChange);
    vv?.removeEventListener("resize", schedule);
    vv?.removeEventListener("scroll", schedule);
  };
}
