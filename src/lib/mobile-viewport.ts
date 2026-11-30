// Synchronize the root container with window.visualViewport on narrow mobile /
// iOS standalone PWA screens.
//
// Why this works on iOS Safari & standalone WebClip (including third-party
// keyboards like Sogou):
// 1. Never put `position: fixed` on `html` or `body`, otherwise iOS's native
//    WKWebView scroll offset gets permanently trapped after the keyboard closes.
// 2. While the keyboard is closed, leave `#root` untouched at `inset: 0; height: 100%`
//    so there is never a stale bottom gap.
// 3. While the keyboard is open, pin `#root` to exact layout coordinates
//    `top: visualViewport.offsetTop` and `height: visualViewport.height`, so it
//    sits flush between the status bar and the top edge of the keyboard with zero
//    blank gap and zero clipped header.
// 4. On keyboard dismiss, run multi-beat scroll resets (`scrollTo(0, 1)` ->
//    `scrollTo(0, 0)`) to snap iOS's native scroll container back to y = 0.

export interface ViewportSnapshot {
  innerWidth: number;
  innerHeight: number;
  visualHeight: number;
  visualOffsetTop: number;
  keyboardBaselineHeight: number;
  editableFocused?: boolean;
}

export interface MobileViewportMetrics {
  active: boolean;
  heightPx: number;
  offsetTopPx: number;
  keyboardOpen: boolean;
  nextBaselineHeight: number;
}

export const MOBILE_VIEWPORT_MAX_WIDTH = 767.98;
const KEYBOARD_HEIGHT_THRESHOLD = 100;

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
  const heightDrop = baseline - visualHeight;
  const offsetTopPx = Math.max(0, Math.round(snapshot.visualOffsetTop || 0));
  // Treat the keyboard as open only if the visual viewport has actually shrunk
  // (or an editable field is focused and iOS shifted the visual viewport).
  const keyboardOpen = heightDrop >= KEYBOARD_HEIGHT_THRESHOLD || (Boolean(snapshot.editableFocused) && offsetTopPx > 20);
  const nextBaselineHeight = keyboardOpen ? baseline : layoutHeight;
  return {
    active: true,
    heightPx: visualHeight,
    offsetTopPx: keyboardOpen ? offsetTopPx : 0,
    keyboardOpen,
    nextBaselineHeight,
  };
}

function isEditableElement(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false;
  const tag = target.tagName;
  return tag === "TEXTAREA" || tag === "INPUT" || target.isContentEditable;
}

function snapWindowScrollToTop(): void {
  try {
    // On iOS standalone PWA, calling scrollTo(0, 0) directly can be ignored as a
    // no-op when scrollY reports 0 even though WKWebView's internal scrollView is
    // stuck at an offset; nudging 1 -> 0 reliably resets the native viewport.
    window.scrollTo(0, 1);
    window.scrollTo(0, 0);
    document.documentElement.scrollTop = 0;
    document.body.scrollTop = 0;
  } catch {
    // Ignore in non-browser test environments.
  }
}

export function installMobileViewportSync(): () => void {
  if (typeof window === "undefined" || typeof document === "undefined") return () => {};
  const root = document.documentElement;
  let baselineHeight = window.innerHeight || 0;
  let lastOrientationWidth = window.innerWidth || 0;
  let wasKeyboardOpen = false;
  let rafId = 0;
  const timers = new Set<number>();

  const clearTimers = () => {
    for (const id of timers) window.clearTimeout(id);
    timers.clear();
  };

  const after = (ms: number, fn: () => void) => {
    const id = window.setTimeout(() => {
      timers.delete(id);
      fn();
    }, ms);
    timers.add(id);
  };

  const clearKeyboardOverrides = (resetScroll: boolean) => {
    root.removeAttribute("data-mobile-keyboard");
    root.style.removeProperty("--mobile-vvh");
    root.style.removeProperty("--mobile-vvt");
    if (resetScroll) snapWindowScrollToTop();
  };

  const apply = (forceDismissIfBlurred = false) => {
    rafId = 0;
    const width = window.innerWidth || 0;
    if (Math.abs(width - lastOrientationWidth) > 40) {
      baselineHeight = window.innerHeight || 0;
      lastOrientationWidth = width;
    }
    const editableFocused = isEditableElement(document.activeElement);
    const vv = window.visualViewport;
    const metrics = computeMobileViewportMetrics({
      innerWidth: width,
      innerHeight: window.innerHeight || 0,
      visualHeight: vv ? vv.height : (window.innerHeight || 0),
      visualOffsetTop: vv ? vv.offsetTop : 0,
      keyboardBaselineHeight: baselineHeight,
      editableFocused,
    });
    baselineHeight = metrics.nextBaselineHeight;

    if (!metrics.active) {
      wasKeyboardOpen = false;
      clearKeyboardOverrides(false);
      return;
    }

    const dismiss = !metrics.keyboardOpen || (forceDismissIfBlurred && !editableFocused);
    if (dismiss) {
      const shouldResetScroll = wasKeyboardOpen || (vv ? vv.offsetTop > 0 : false) || window.scrollY > 0;
      wasKeyboardOpen = false;
      clearKeyboardOverrides(shouldResetScroll);
      return;
    }

    wasKeyboardOpen = true;
    root.setAttribute("data-mobile-keyboard", "true");
    root.style.setProperty("--mobile-vvh", `${metrics.heightPx}px`);
    root.style.setProperty("--mobile-vvt", `${metrics.offsetTopPx}px`);
  };

  const schedule = () => {
    if (rafId) return;
    rafId = window.requestAnimationFrame(() => apply(false));
  };

  const onFocusIn = (event: FocusEvent) => {
    if (!isEditableElement(event.target)) return;
    clearTimers();
    schedule();
    // Third-party iOS keyboards (e.g. Sogou) animate over ~350-500ms and may
    // settle visualViewport.offsetTop/height in multiple phases.
    after(80, () => apply(false));
    after(220, () => apply(false));
    after(420, () => apply(false));
    after(650, () => apply(false));
  };

  const onFocusOut = (event: FocusEvent) => {
    if (!isEditableElement(event.target)) return;
    clearTimers();
    after(60, () => apply(false));
    after(220, () => {
      if (!isEditableElement(document.activeElement)) {
        apply(true);
      }
    });
    after(460, () => {
      if (!isEditableElement(document.activeElement)) {
        clearKeyboardOverrides(true);
        baselineHeight = window.innerHeight || baselineHeight;
      }
    });
  };

  const onOrientation = () => {
    clearTimers();
    baselineHeight = 0;
    wasKeyboardOpen = false;
    clearKeyboardOverrides(true);
    after(280, () => apply(false));
  };

  apply(false);
  window.addEventListener("resize", schedule, { passive: true });
  window.addEventListener("scroll", schedule, { passive: true });
  window.addEventListener("orientationchange", onOrientation, { passive: true });
  window.addEventListener("focusin", onFocusIn, { passive: true });
  window.addEventListener("focusout", onFocusOut, { passive: true });
  const vv = window.visualViewport;
  vv?.addEventListener("resize", schedule, { passive: true });
  vv?.addEventListener("scroll", schedule, { passive: true });

  return () => {
    if (rafId) window.cancelAnimationFrame(rafId);
    clearTimers();
    window.removeEventListener("resize", schedule);
    window.removeEventListener("scroll", schedule);
    window.removeEventListener("orientationchange", onOrientation);
    window.removeEventListener("focusin", onFocusIn);
    window.removeEventListener("focusout", onFocusOut);
    vv?.removeEventListener("resize", schedule);
    vv?.removeEventListener("scroll", schedule);
  };
}
