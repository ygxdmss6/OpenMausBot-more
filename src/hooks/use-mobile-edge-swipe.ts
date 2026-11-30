import { useEffect } from "react";

const EDGE_START_MAX_X = 28;
const OPEN_SWIPE_MIN_DX = 64;
const CLOSE_SWIPE_MIN_DX = -72;
const HORIZONTAL_RATIO = 1.45;

function insideHorizontalScroller(target: EventTarget | null): boolean {
  let node = target instanceof HTMLElement ? target : null;
  while (node) {
    if (node.tagName === "PRE" || node.tagName === "TABLE" || node.tagName === "INPUT" || node.tagName === "TEXTAREA") {
      return true;
    }
    if (node.scrollWidth > node.clientWidth + 8) {
      const overflowX = window.getComputedStyle(node).overflowX;
      if (overflowX === "auto" || overflowX === "scroll") return true;
    }
    node = node.parentElement;
  }
  return false;
}

/**
 * Native-feeling touch swipe gesture on mobile screens:
 * - Swipe right from the left screen edge to reveal the bot list drawer.
 * - Swipe left anywhere on the open drawer to return to the active chat.
 */
export function useMobileEdgeSwipe({
  enabled,
  drawerOpen,
  onOpen,
  onClose,
}: {
  enabled: boolean;
  drawerOpen: boolean;
  onOpen: () => void;
  onClose: () => void;
}) {
  useEffect(() => {
    if (!enabled || typeof window === "undefined") return;
    let tracking: "open" | "close" | null = null;
    let startX = 0;
    let startY = 0;

    const onTouchStart = (event: TouchEvent) => {
      if (event.touches.length !== 1) {
        tracking = null;
        return;
      }
      const touch = event.touches[0]!;
      startX = touch.clientX;
      startY = touch.clientY;
      if (!drawerOpen) {
        tracking = startX <= EDGE_START_MAX_X ? "open" : null;
      } else {
        tracking = insideHorizontalScroller(event.target) ? null : "close";
      }
    };

    const onTouchEnd = (event: TouchEvent) => {
      if (!tracking || event.changedTouches.length !== 1) {
        tracking = null;
        return;
      }
      const touch = event.changedTouches[0]!;
      const dx = touch.clientX - startX;
      const dy = Math.abs(touch.clientY - startY);
      const mode = tracking;
      tracking = null;
      if (Math.abs(dx) < dy * HORIZONTAL_RATIO) return;
      if (mode === "open" && dx >= OPEN_SWIPE_MIN_DX) {
        onOpen();
      } else if (mode === "close" && dx <= CLOSE_SWIPE_MIN_DX) {
        onClose();
      }
    };

    const onTouchCancel = () => {
      tracking = null;
    };

    window.addEventListener("touchstart", onTouchStart, { passive: true });
    window.addEventListener("touchend", onTouchEnd, { passive: true });
    window.addEventListener("touchcancel", onTouchCancel, { passive: true });
    return () => {
      window.removeEventListener("touchstart", onTouchStart);
      window.removeEventListener("touchend", onTouchEnd);
      window.removeEventListener("touchcancel", onTouchCancel);
    };
  }, [enabled, drawerOpen, onOpen, onClose]);
}
