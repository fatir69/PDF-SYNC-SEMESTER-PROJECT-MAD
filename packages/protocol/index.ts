// Shared sync contract. Mirrors openapi.yaml; the Dart app follows the same shapes.

export type Kind = 'pdf' | 'position' | 'highlight';

export interface SyncRecord {
  kind: Kind;
  id: string; // pdf: sha256; position: the pdf's sha256; highlight: uuid
  updatedAt: number; // ms since epoch
  deviceId: string;
  data: Record<string, unknown>;
  seq?: number; // set by the server
}

export interface PdfData { title: string; size: number; folder: string; tags: string[] }
export interface PositionData { page: number; deviceName: string }
export interface HighlightData {
  pdfId: string;
  page: number; // 1-based
  rects: [number, number, number, number][]; // PDF user-space points: x1, y1, x2, y2
  text: string;
  color: HighlightColor;
  note: string;
  deleted: boolean;
}

export const HIGHLIGHT_COLORS = ['yellow', 'green', 'blue', 'pink', 'orange'] as const;
export type HighlightColor = (typeof HIGHLIGHT_COLORS)[number];

/** Newest edit wins; deviceId breaks ties so both sides pick the same winner. */
export function isNewer(a: Pick<SyncRecord, 'updatedAt' | 'deviceId'>, b?: Pick<SyncRecord, 'updatedAt' | 'deviceId'>): boolean {
  return !b || a.updatedAt > b.updatedAt || (a.updatedAt === b.updatedAt && a.deviceId > b.deviceId);
}
