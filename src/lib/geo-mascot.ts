import { MASCOT_BODY_IDS, type MascotBodyId } from "../../shared/mascot-bodies";
import { CHROME_EYES, CHROME_GRADIENT, MAUS_COLORS, type MausColor } from "./mascot";

export interface GeoMascotShape {
  id: MascotBodyId;
  zh: string;
  en: string;
  /** Smooth organic/geometric silhouette in a 0..100 viewBox. */
  path: string;
  /** Optional inner highlight contour for extra tactile depth. */
  gloss: { cx: number; cy: number; rx: number; ry: number; rotate: number };
  /** Face center and relative scale inside the 0..100 viewBox. */
  face: { x: number; y: number; scale: number };
  /** Halo offset and radius for working/thinking ambient glow. */
  halo: { cx: number; cy: number; r: number };
}

/**
 * Ten original geometric-organic mascot silhouettes inspired by Grok Bot's friendly blob feel.
 * Mapped directly onto OpenMausBot's existing `MascotBodyId` values so server storage and
 * upstream wire schemas remain 100% untouched.
 *
 * Notably, `"cursor"` (the default body for legacy/unset bots) maps to our original soft
 * Cloud Blob silhouette ("云朵团"), completely replacing the triangular cursor mascot.
 */
export const GEO_MASCOT_SHAPES: Record<MascotBodyId, GeoMascotShape> = {
  cursor: {
    id: "cursor",
    zh: "云朵团",
    en: "Cloud Blob",
    // Original puffy four-lobe organic cloud pillow — unmistakable silhouette even at 22px
    path: "M 50 11 C 61 11 68 17 70 23 C 78 21 88 27 89 38 C 90 46 86 52 82 55 C 88 60 90 70 84 79 C 78 87 67 88 59 84 C 55 89 45 89 41 84 C 33 88 22 87 16 79 C 10 70 12 60 18 55 C 14 52 10 46 11 38 C 12 27 22 21 30 23 C 32 17 39 11 50 11 Z",
    gloss: { cx: 38, cy: 29, rx: 14, ry: 7.5, rotate: -24 },
    face: { x: 50, y: 52, scale: 0.94 },
    halo: { cx: 50, cy: 52, r: 45 },
  },
  blob: {
    id: "blob",
    zh: "鹅卵石",
    en: "Pebble",
    // Organic tilted pebble blob with playful asymmetry
    path: "M 47 11 C 64 9 82 18 88 34 C 94 50 89 71 76 82 C 63 92 40 93 25 84 C 11 75 7 56 12 39 C 17 22 30 13 47 11 Z",
    gloss: { cx: 35, cy: 26, rx: 15, ry: 8.5, rotate: -28 },
    face: { x: 50, y: 51, scale: 0.98 },
    halo: { cx: 50, cy: 51, r: 44 },
  },
  circle: {
    id: "circle",
    zh: "泡泡球",
    en: "Orb",
    // Plump radiant sphere
    path: "M 50 9 C 72.64 9 91 27.36 91 50 C 91 72.64 72.64 91 50 91 C 27.36 91 9 72.64 9 50 C 9 27.36 27.36 9 50 9 Z",
    gloss: { cx: 36, cy: 26, rx: 15, ry: 8.5, rotate: -32 },
    face: { x: 50, y: 50, scale: 1.0 },
    halo: { cx: 50, cy: 50, r: 45 },
  },
  squircle: {
    id: "squircle",
    zh: "圆方核",
    en: "Squircle",
    // Continuous-curvature superellipse squircle
    path: "M 50 9 C 79 9 91 21 91 50 C 91 79 79 91 50 91 C 21 91 9 79 9 50 C 9 21 21 9 50 9 Z",
    gloss: { cx: 34, cy: 24, rx: 16, ry: 8, rotate: -22 },
    face: { x: 50, y: 50, scale: 1.02 },
    halo: { cx: 50, cy: 50, r: 45 },
  },
  capsule: {
    id: "capsule",
    zh: "胶囊宝",
    en: "Capsule",
    // Friendly vertical soft pill
    path: "M 50 8 C 70 8 83 22 83 41 L 83 59 C 83 78 70 92 50 92 C 30 92 17 78 17 59 L 17 41 C 17 22 30 8 50 8 Z",
    gloss: { cx: 38, cy: 24, rx: 13, ry: 7.5, rotate: -28 },
    face: { x: 50, y: 47, scale: 0.94 },
    halo: { cx: 50, cy: 50, r: 44 },
  },
  drop: {
    id: "drop",
    zh: "水露珠",
    en: "Dewdrop",
    // Soft rounded teardrop with gentle crown
    path: "M 50 9 C 56 9 67 24 76 38 C 84 50 88 60 86 70 C 83 84 68 92 50 92 C 32 92 17 84 14 70 C 12 60 16 50 24 38 C 33 24 44 9 50 9 Z",
    gloss: { cx: 39, cy: 37, rx: 11, ry: 6.5, rotate: -40 },
    face: { x: 50, y: 60, scale: 0.94 },
    halo: { cx: 50, cy: 56, r: 42 },
  },
  shield: {
    id: "shield",
    zh: "拱门盾",
    en: "Arch",
    // Soft dome arch resting on a gently curved base
    path: "M 50 10 C 73 10 87 26 87 49 L 87 69 C 87 82 78 90 64 90 L 36 90 C 22 90 13 82 13 69 L 13 49 C 13 26 27 10 50 10 Z",
    gloss: { cx: 36, cy: 26, rx: 14, ry: 7.5, rotate: -26 },
    face: { x: 50, y: 53, scale: 0.96 },
    halo: { cx: 50, cy: 52, r: 44 },
  },
  hexagon: {
    id: "hexagon",
    zh: "柔六角",
    en: "Soft Hex",
    // Generously filleted geometric hexagon
    path: "M 43 11 C 47.4 8.5 52.6 8.5 57 11 L 81 25 C 85.4 27.5 88 32.1 88 37.2 L 88 62.8 C 88 67.9 85.4 72.5 81 75 L 57 89 C 52.6 91.5 47.4 91.5 43 89 L 19 75 C 14.6 72.5 12 67.9 12 62.8 L 12 37.2 C 12 32.1 14.6 27.5 19 25 Z",
    gloss: { cx: 37, cy: 26, rx: 13.5, ry: 7.5, rotate: -26 },
    face: { x: 50, y: 50, scale: 0.94 },
    halo: { cx: 50, cy: 50, r: 44 },
  },
  diamond: {
    id: "diamond",
    zh: "星棱晶",
    en: "Prism Gem",
    // Softly chamfered pillowed diamond
    path: "M 43 12 C 47 8 53 8 57 12 L 88 43 C 92 47 92 53 88 57 L 57 88 C 53 92 47 92 43 88 L 12 57 C 8 53 8 47 12 43 Z",
    gloss: { cx: 41, cy: 29, rx: 12, ry: 6.5, rotate: -38 },
    face: { x: 50, y: 50, scale: 0.88 },
    halo: { cx: 50, cy: 50, r: 43 },
  },
  star: {
    id: "star",
    zh: "五瓣花",
    en: "Bloom",
    // Soft plump five-petal geometric bloom (friendly & rounded, never spiky)
    path: "M 50 9 C 57 9 61 18 65 24 C 72 23 82 22 86 28 C 90 34 84 43 80 49 C 84 56 90 64 86 71 C 82 77 72 76 65 75 C 61 82 57 91 50 91 C 43 91 39 82 35 75 C 28 76 18 77 14 71 C 10 64 16 56 20 49 C 16 43 10 34 14 28 C 18 22 28 23 35 24 C 39 18 43 9 50 9 Z",
    gloss: { cx: 39, cy: 29, rx: 12, ry: 6.5, rotate: -25 },
    face: { x: 50, y: 51, scale: 0.86 },
    halo: { cx: 50, cy: 50, r: 44 },
  },
};

const GEO_BODY_SET = new Set<string>(MASCOT_BODY_IDS);

export const GEO_SHAPE_ORDER: readonly MascotBodyId[] = MASCOT_BODY_IDS;

export function isGeoMascotBody(id: unknown): id is MascotBodyId {
  return typeof id === "string" && GEO_BODY_SET.has(id);
}

export function resolveGeoShape(bodyId: unknown): GeoMascotShape {
  if (isGeoMascotBody(bodyId)) return GEO_MASCOT_SHAPES[bodyId];
  return GEO_MASCOT_SHAPES.cursor;
}

export function geoShapeLabel(bodyId: MascotBodyId, locale = "zh"): string {
  const shape = GEO_MASCOT_SHAPES[bodyId];
  return locale.toLowerCase().startsWith("zh") ? shape.zh : shape.en;
}

function parseHex(hex: string): [number, number, number] {
  const clean = hex.replace("#", "");
  const n = Number.parseInt(clean, 16);
  return [(n >> 16) & 0xff, (n >> 8) & 0xff, n & 0xff];
}

function toHex(r: number, g: number, b: number): string {
  const clamp = (v: number) => Math.max(0, Math.min(255, Math.round(v)));
  return `#${[clamp(r), clamp(g), clamp(b)].map((c) => c.toString(16).padStart(2, "0")).join("")}`;
}

export function blendHex(hex: string, toward: string, amount: number): string {
  const [r1, g1, b1] = parseHex(hex);
  const [r2, g2, b2] = parseHex(toward);
  return toHex(r1 + (r2 - r1) * amount, g1 + (g2 - g1) * amount, b1 + (b2 - b1) * amount);
}

/** Perceived relative luminance (0..1) for automatic high-contrast eye ink. */
export function hexLuminance(hex: string): number {
  const [r, g, b] = parseHex(hex).map((c) => {
    const s = c / 255;
    return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r! + 0.7152 * g! + 0.0722 * b!;
}

/** Curated vibrant-yet-soft body base colors tuned for our geometric blob mascots. */
const GEO_BASE_COLORS: Record<MausColor, string> = {
  green: "#10B981",
  blue: "#3B82F6",
  red: "#EF4444",
  orange: "#F97316",
  purple: "#8B5CF6",
  cyan: "#06B6D4",
  pink: "#EC4899",
  yellow: "#EAB308",
  teal: "#14B8A6",
  coral: "#F4634A",
  silver: "#94A3B8",
  chrome: "#B3BAC4",
};

export interface GeoPalette {
  light: string;
  base: string;
  deep: string;
  halo: string;
  rim: string;
  autoInk: string;
  isChrome: boolean;
}

export function resolveGeoPalette(color: MausColor, customHex?: string): GeoPalette {
  const isChrome = !customHex && color === "chrome";
  if (isChrome) {
    return {
      light: CHROME_GRADIENT[0],
      base: CHROME_GRADIENT[1],
      deep: CHROME_GRADIENT[2],
      halo: "#94A3B8",
      rim: "rgba(255,255,255,0.55)",
      autoInk: CHROME_EYES,
      isChrome: true,
    };
  }
  const base = customHex ?? GEO_BASE_COLORS[color] ?? MAUS_COLORS[color] ?? GEO_BASE_COLORS.green;
  const light = blendHex(base, "#ffffff", 0.42);
  const deep = blendHex(base, "#0f172a", 0.26);
  const luma = hexLuminance(base);
  const autoInk = luma > 0.56 ? "#18202c" : "#ffffff";
  return {
    light,
    base,
    deep,
    halo: base,
    rim: luma > 0.56 ? "rgba(255,255,255,0.42)" : "rgba(255,255,255,0.24)",
    autoInk,
    isChrome: false,
  };
}
