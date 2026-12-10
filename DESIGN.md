# Design System — Dark Studio Ink

## Visual World & Mode
- **Mode:** `Operate` (precision broadcast/interpreter desk). The interface recedes so translated Vietnamese text and live meeting context lead.
- **Color Strategy:** Restrained Dark Studio Ink — deep obsidian neutrals (`#0F1115`–`#161A22`) paired with one functional teal accent (`#0F766E` / `#14B8A6`) and strict semantic state colors (`#10B981` live emerald, `#E11D48` stop coral, `#F59E0B` amber).

## Color Tokens (`StudioTheme`)
| Token | Hex | Role |
|---|---|---|
| `canvasBase` | `#0F1115` | Primary Vietnamese reading surface |
| `canvasRecessed` | `#13161C` | Quieter English reference surface |
| `toolbarSurface` | `#161A22` | Top control bar, column headers, bottom status footer |
| `summarySurface` | `#12151B` | Bottom context summary drawer |
| `controlFill` | `#1E232E` | Icon buttons & segmented toggle pill |
| `inkPrimary` | `#F2F4F8` | Vietnamese translation & summary prose |
| `inkSecondary` | `#A6B0C3` | English transcript & secondary labels |
| `inkMuted` | `#7A8499` | Monospaced timestamps & metadata |
| `accentTeal` | `#0F766E` | Primary Start CTA (`#FFFFFF` ink) |
| `accentEmerald` | `#10B981` | Live streaming indicator, active row bar, audio meter |
| `accentCoral` | `#E11D48` | Stop CTA & active recording indicator |

## Layout & Anti-Truncation Contract
- **Minimal Single-Row Toolbar (`48pt`):** Only primary CTA (`Bắt đầu` / `Dừng`) and `Mini` button carry text labels (`.fixedSize(horizontal: true, vertical: false)`, `.lineLimit(1)`). Secondary actions (`Mic`, `Ghim`, `Ẩn Share`, `Refresh`, `Xuất .md`, `Xóa`, `Cài đặt`) use `28×28` icon controls with tooltips so zero text truncates down to `920pt` minimum width.
- **Cardless Dual-Track Transcript:** Rows avoid heavy nested card boxes. Each entry uses a `56pt` monospaced tabular timestamp gutter + `14.5pt` VI (`13.5pt` EN) prose separated by `1pt` `rowDivider`, with a `2.5pt` left emerald bar highlighting the active streaming sentence.
- **Mini PiP Mode (`500pt` min width):** Translucent `.ultraThinMaterial` over `#0F1115`, icon-compact header with `.fixedSize()` `EN` and `Mở rộng` pills.
