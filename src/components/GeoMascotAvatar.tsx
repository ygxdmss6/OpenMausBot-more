import {
  forwardRef,
  memo,
  useEffect,
  useId,
  useImperativeHandle,
  useRef,
  useState,
  type CSSProperties,
} from "react";
import { avatarMarks, type AvatarKind } from "@/lib/avatar-marks";
import { resolveGeoPalette, resolveGeoShape } from "@/lib/geo-mascot";
import type { MausColor, MausMotion, MausState } from "@/lib/mascot";
import { mascotBodyColorSchema, mascotFaceInk, mascotMaterialSchema, type MascotFaceColor, type MascotMaterial } from "../../shared/bot-avatar";
import type { BotBodyId } from "../../shared/bot-body";
import type { CursorAvatarHandle } from "./CursorAvatar";
import { ACTIVE_STATES } from "./mascot-motion";
import { MOTION_FACE, useBeatState } from "./mascot-beat";

export interface GeoMascotAvatarProps {
  color: MausColor;
  bodyId?: BotBodyId | null;
  bodyColor?: string | null;
  faceColor?: MascotFaceColor | null;
  material?: MascotMaterial | null;
  state?: MausState;
  size?: number;
  label?: string;
  motion?: MausMotion;
  motionKey?: number;
  gaze?: { x?: number; y?: number };
  eyeScale?: number;
  showMouth?: boolean;
  trackPointer?: boolean;
  animated?: boolean;
  kind?: AvatarKind;
}

const THINKING_STATES = new Set<MausState>([
  "thinking",
  "searching",
  "loading",
  "orbit",
  "radar",
  "humming",
]);

const WORKING_STATES = new Set<MausState>([
  "working",
  "thinking",
  "searching",
  "loading",
  "writing",
  "sending",
  "receiving",
  "uploading",
  "orbit",
  "radar",
  "progress",
  "humming",
  "dictating",
]);

const HAPPY_STATES = new Set<MausState>([
  "happy",
  "excited",
  "celebrate",
  "laughing",
  "proud",
  "playful",
]);

const SLEEPY_STATES = new Set<MausState>(["sleeping", "drowsy", "powering-down"]);
const CURIOUS_STATES = new Set<MausState>(["curious", "confused", "surprised"]);
const ALERT_STATES = new Set<MausState>(["alerting", "notifying", "angry", "scared", "suspicious"]);

type FaceMood = "neutral" | "working" | "happy" | "sleepy" | "curious" | "alert";

function moodForState(state: MausState): FaceMood {
  if (WORKING_STATES.has(state)) return "working";
  if (HAPPY_STATES.has(state)) return "happy";
  if (SLEEPY_STATES.has(state)) return "sleepy";
  if (CURIOUS_STATES.has(state)) return "curious";
  if (ALERT_STATES.has(state)) return "alert";
  return "neutral";
}

function GeoEyes({
  mood,
  ink,
  showMouth,
  compact,
}: {
  mood: FaceMood;
  ink: string;
  showMouth: boolean;
  compact: boolean;
}) {
  if (mood === "happy") {
    return (
      <>
        <path
          d="M -16 -1 C -14 -7 -8 -7 -6 -1"
          fill="none"
          stroke={ink}
          strokeWidth={compact ? 4.4 : 3.8}
          strokeLinecap="round"
        />
        <path
          d="M 6 -1 C 8 -7 14 -7 16 -1"
          fill="none"
          stroke={ink}
          strokeWidth={compact ? 4.4 : 3.8}
          strokeLinecap="round"
        />
        {showMouth && !compact && (
          <path
            d="M -5.5 7.5 Q 0 12.2 5.5 7.5"
            fill="none"
            stroke={ink}
            strokeWidth={2.6}
            strokeLinecap="round"
            opacity={0.85}
          />
        )}
      </>
    );
  }

  if (mood === "sleepy") {
    return (
      <>
        <path
          d="M -16 0 Q -11 4.5 -6 0"
          fill="none"
          stroke={ink}
          strokeWidth={compact ? 4.2 : 3.5}
          strokeLinecap="round"
        />
        <path
          d="M 6 0 Q 11 4.5 16 0"
          fill="none"
          stroke={ink}
          strokeWidth={compact ? 4.2 : 3.5}
          strokeLinecap="round"
        />
      </>
    );
  }

  if (mood === "curious") {
    return (
      <>
        <ellipse cx={-11} cy={-1} rx={4.2} ry={5.6} fill={ink} />
        <ellipse cx={11.5} cy={-1.5} rx={5.2} ry={6.8} fill={ink} />
        {showMouth && !compact && (
          <circle cx={0.5} cy={9} r={2.3} fill="none" stroke={ink} strokeWidth={2.4} opacity={0.82} />
        )}
      </>
    );
  }

  if (mood === "working") {
    return (
      <>
        <rect x={-15.4} y={-7.2} width={8.6} height={12.4} rx={4.3} fill={ink} />
        <rect x={6.8} y={-7.2} width={8.6} height={12.4} rx={4.3} fill={ink} />
        {showMouth && !compact && (
          <path
            d="M -3.8 8.8 Q 0 10.6 3.8 8.8"
            fill="none"
            stroke={ink}
            strokeWidth={2.5}
            strokeLinecap="round"
            opacity={0.74}
          />
        )}
      </>
    );
  }

  if (mood === "alert") {
    return (
      <>
        <path
          d="M -16 -7.5 L -7 -4.8"
          fill="none"
          stroke={ink}
          strokeWidth={2.6}
          strokeLinecap="round"
          opacity={0.85}
        />
        <path
          d="M 16 -7.5 L 7 -4.8"
          fill="none"
          stroke={ink}
          strokeWidth={2.6}
          strokeLinecap="round"
          opacity={0.85}
        />
        <ellipse cx={-11} cy={1} rx={4.4} ry={5.4} fill={ink} />
        <ellipse cx={11} cy={1} rx={4.4} ry={5.4} fill={ink} />
      </>
    );
  }

  // Default friendly neutral eyes with subtle warmth
  return (
    <>
      <ellipse cx={-11} cy={-1.2} rx={4.5} ry={6.2} fill={ink} />
      <ellipse cx={11} cy={-1.2} rx={4.5} ry={6.2} fill={ink} />
      {showMouth && !compact && (
        <path
          d="M -4.8 8.2 Q 0 11.4 4.8 8.2"
          fill="none"
          stroke={ink}
          strokeWidth={2.4}
          strokeLinecap="round"
          opacity={0.76}
        />
      )}
    </>
  );
}

function GeoMascotAvatarInner(
  {
    color,
    bodyId,
    bodyColor,
    faceColor,
    material,
    state = "idle",
    size = 44,
    label,
    motion = "none",
    motionKey = 0,
    gaze,
    eyeScale = 1,
    showMouth = true,
    trackPointer = true,
    animated,
    kind,
  }: GeoMascotAvatarProps,
  ref: React.Ref<CursorAvatarHandle>,
) {
  const uid = useId().replace(/:/g, "");
  const gradId = `geo-grad-${uid}`;
  const glossId = `geo-gloss-${uid}`;
  const clipId = `geo-clip-${uid}`;
  const rootRef = useRef<HTMLSpanElement>(null);
  const [beat, setBeat] = useState<"none" | "blink" | "spin">("none");
  const [pointerOffset, setPointerOffset] = useState<{ x: number; y: number }>({ x: 0, y: 0 });
  const beatTimer = useRef<ReturnType<typeof setTimeout> | null>(null);

  const shape = resolveGeoShape(bodyId);
  const customHex = mascotBodyColorSchema.safeParse(bodyColor).data;
  const parsedMaterial: MascotMaterial | undefined = mascotMaterialSchema.safeParse(material).data;
  const palette = resolveGeoPalette(color, customHex);
  const explicitFaceInk = mascotFaceInk(faceColor);
  const faceInk = explicitFaceInk ?? palette.autoInk;

  const motionState = useBeatState(motion, motionKey, animated);
  const effectiveState = motionState ?? state;
  const mood = moodForState(effectiveState);
  const isWorking = WORKING_STATES.has(effectiveState);
  const isLive = animated ?? (ACTIVE_STATES.has(effectiveState) || motionState !== null);
  const motionMode: "thinking" | "working" | undefined =
    isWorking && isLive
      ? THINKING_STATES.has(effectiveState)
        ? "thinking"
        : "working"
      : undefined;

  const triggerBeat = (next: "blink" | "spin", ms: number) => {
    if (beatTimer.current) clearTimeout(beatTimer.current);
    setBeat(next);
    beatTimer.current = setTimeout(() => setBeat("none"), ms);
  };

  useEffect(() => () => {
    if (beatTimer.current) clearTimeout(beatTimer.current);
  }, []);

  useEffect(() => {
    if (motion === "none" || animated === false) return;
    const step = MOTION_FACE[motion];
    if (step?.spin) triggerBeat("spin", 420);
    else if (step?.blink) triggerBeat("blink", 260);
  }, [motion, motionKey, animated]);

  useImperativeHandle(ref, () => ({
    blink: () => triggerBeat("blink", 260),
    spin: (durationMs?: number) => triggerBeat("spin", durationMs ?? 420),
    setExpression: () => {},
  }));

  useEffect(() => {
    if (!trackPointer || animated === false || typeof window === "undefined") return;
    if (typeof window.matchMedia === "function" && window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const onMove = (event: PointerEvent) => {
      const node = rootRef.current;
      if (!node) return;
      const rect = node.getBoundingClientRect();
      if (rect.width === 0 || rect.height === 0) return;
      const dx = event.clientX - (rect.left + rect.width / 2);
      const dy = event.clientY - (rect.top + rect.height / 2);
      const dist = Math.hypot(dx, dy);
      if (dist > 260) {
        setPointerOffset((prev) => (prev.x === 0 && prev.y === 0 ? prev : { x: 0, y: 0 }));
        return;
      }
      const scale = Math.min(1, dist / 90) * 2.2;
      const nx = dist > 0.001 ? (dx / dist) * scale : 0;
      const ny = dist > 0.001 ? (dy / dist) * scale : 0;
      setPointerOffset({ x: Math.round(nx * 10) / 10, y: Math.round(ny * 10) / 10 });
    };
    window.addEventListener("pointermove", onMove, { passive: true });
    return () => window.removeEventListener("pointermove", onMove);
  }, [trackPointer, animated]);

  const gx = (gaze?.x ?? 0) * 3.5 + (motionMode ? 0 : pointerOffset.x);
  const gy = (gaze?.y ?? 0) * 3.5 + (motionMode ? 0 : pointerOffset.y);
  const compact = size <= 24;
  const glossOpacity = parsedMaterial === "matte" ? 0.14 : parsedMaterial === "metallic" ? 0.48 : 0.32;
  const finalScale = shape.face.scale * (eyeScale || 1);

  return (
    <span
      ref={rootRef}
      {...avatarMarks(kind, "mascot")}
      data-geo-mascot="true"
      data-geo-shape={shape.id}
      data-geo-working={isWorking && isLive ? "true" : undefined}
      data-geo-motion-mode={motionMode}
      data-geo-animated={isLive && mood !== "sleepy" ? "true" : undefined}
      data-geo-interactive={trackPointer ? "true" : undefined}
      data-geo-beat={beat !== "none" ? beat : undefined}
      className="geo-mascot"
      style={{ width: size, height: size } as CSSProperties}
    >
      <svg
        viewBox="0 0 100 100"
        width={`${size}px`}
        height={`${size}px`}
        className="geo-mascot-svg"
        role={label ? "img" : undefined}
        aria-label={label || undefined}
        aria-hidden={label ? undefined : true}
      >
        <defs>
          <radialGradient id={gradId} cx="34%" cy="24%" r="78%" fx="30%" fy="20%">
            <stop offset="0%" stopColor={palette.light} />
            <stop offset="48%" stopColor={palette.base} />
            <stop offset="100%" stopColor={palette.deep} />
          </radialGradient>
          <linearGradient id={glossId} x1="0%" y1="0%" x2="0%" y2="100%">
            <stop offset="0%" stopColor="#ffffff" stopOpacity={glossOpacity} />
            <stop offset="100%" stopColor="#ffffff" stopOpacity="0" />
          </linearGradient>
          <clipPath id={clipId}>
            <path d={shape.path} />
          </clipPath>
        </defs>

        {isWorking && isLive && (
          <circle
            className="geo-mascot-halo"
            cx={shape.halo.cx}
            cy={shape.halo.cy}
            r={shape.halo.r}
            fill="none"
            stroke={palette.halo}
            strokeWidth={3.5}
            opacity={0.32}
          />
        )}

        <g className="geo-mascot-body-group">
          <g className="geo-mascot-spin-group">
            {parsedMaterial === "fluffy" && (
              <path d={shape.path} fill={palette.base} opacity={0.22} transform="translate(50 50) scale(1.06) translate(-50 -50)" />
            )}

            {/* Main geometric body */}
            <path d={shape.path} fill={`url(#${gradId})`} />

            {/* Soft ceramic / metallic specular highlight clipped to body */}
            <g clipPath={`url(#${clipId})`}>
              <ellipse
                cx={shape.gloss.cx}
                cy={shape.gloss.cy}
                rx={shape.gloss.rx}
                ry={shape.gloss.ry}
                fill={`url(#${glossId})`}
                transform={`rotate(${shape.gloss.rotate} ${shape.gloss.cx} ${shape.gloss.cy})`}
              />
              {parsedMaterial === "metallic" && (
                <rect
                  x={-15}
                  y={30}
                  width={130}
                  height={14}
                  fill="#ffffff"
                  opacity={0.18}
                  transform="rotate(-24 50 50)"
                />
              )}
            </g>

            {/* Crisp subtle inner rim */}
            <path d={shape.path} fill="none" stroke={palette.rim} strokeWidth={1.6} />

            {/* Expressive geometric eyes & mouth (outer <g> handles SVG position so CSS blink never overrides translate) */}
            <g transform={`translate(${shape.face.x + gx} ${shape.face.y + gy}) scale(${finalScale})`}>
              <g className="geo-mascot-eyes">
                <GeoEyes mood={mood} ink={faceInk} showMouth={showMouth} compact={compact} />
              </g>
            </g>
          </g>
        </g>
      </svg>
    </span>
  );
}

export const GeoMascotAvatar = memo(forwardRef(GeoMascotAvatarInner));
