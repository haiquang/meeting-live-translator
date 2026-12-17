export type MiniTab = 'translation' | 'original' | 'summary' | 'questions' | 'teleprompter';

export const MINI_MIN_WIDTH = 560;
export const MINI_DEFAULT_WIDTH = 780;
export const MINI_COMPACT_MIN_HEIGHT = 70;
export const MINI_COMPACT_MAX_HEIGHT = 140;
export const MINI_COMPACT_HEIGHT = 84;
export const MINI_EXPANDED_MIN_HEIGHT = 180;
export const MINI_EXPANDED_MAX_HEIGHT = 640;
export const MINI_EXPANDED_HEIGHT = 260;

export function isExpandedMiniTab(tab: MiniTab): boolean {
  return tab === 'questions' || tab === 'teleprompter';
}

export function resolveMiniTargetDimensions(
  expanded: boolean,
  currentWidth?: number,
  savedCompactHeight?: number,
  savedExpandedHeight?: number
): { width: number; height: number } {
  const width = Math.min(1400, Math.max(MINI_MIN_WIDTH, Math.round(currentWidth ?? MINI_DEFAULT_WIDTH)));
  if (expanded) {
    const rawHeight = savedExpandedHeight ?? MINI_EXPANDED_HEIGHT;
    const height = Math.min(MINI_EXPANDED_MAX_HEIGHT, Math.max(MINI_EXPANDED_MIN_HEIGHT, Math.round(rawHeight)));
    return { width, height };
  }
  const rawHeight = savedCompactHeight ?? MINI_COMPACT_HEIGHT;
  const height = Math.min(MINI_COMPACT_MAX_HEIGHT, Math.max(MINI_COMPACT_MIN_HEIGHT, Math.round(rawHeight)));
  return { width, height };
}
