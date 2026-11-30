# Brightness: spike findings

Date: 2026-11-30. Machine: MacBook Pro M4 Pro (Mac16,8), macOS 27.2, built-in Liquid Retina XDR display. External display: W270 ULTRA (3840×2160 at 60 Hz), connected over HDMI. Night Shift and True Tone were off.

The spike code was a set of throwaway Swift command-line tools in the session scratchpad and is not committed. ProDisplay (github.com/xanderlzy/ProDisplay) was the reference for how the boost works.

## DisplayServices (private)
- `DisplayServices.framework` loads with `dlopen`. These symbols are present: `DisplayServicesGetBrightness`, `DisplayServicesSetBrightness`, `DisplayServicesCanChangeBrightness`.
- Built-in display: get returned 0 with the value 0.846, and setting the same value back returned 0 with an exact readback.
- **External W270 over HDMI:**
  - `CanChangeBrightness` is true.
  - Setting 0.81 → 0.41 returns 0 instantly (under 1 ms) and reads back exactly.
  - The user confirmed that the monitor **visibly dimmed**, then came back on restore.
  - So DisplayServices drives this third-party monitor even over HDMI, where DDC fails (below).

## DDC/CI through IOAVService (private)
- `IOAVServiceCreateWithService`, `IOAVServiceReadI2C` and `IOAVServiceWriteI2C` resolve from the process. There's one `DCPAVServiceProxy` with `Location = External`.
- A VCP 0x10 (brightness) read gets `kIOReturnSuccess` on both the write and the read, but **the reply bytes are random** (no `0x02` opcode, no result 0x00). This was tested with read delays of 40–200 ms and 5 retries.
- **This is the HDMI port.** On Apple Silicon, the built-in HDMI often doesn't carry DDC. A success return code doesn't mean DDC works: the reply has to be checked.
- **Conclusion:** use DisplayServices first on every display (`CanChangeBrightness`, then a set and readback). Try DDC only when that fails, and accept DDC only when the reply is well-formed.

## EDR headroom (public)
- Built-in screen at 84.6% brightness:
  - `maximumPotentialExtendedDynamicRangeColorComponentValue` = **16.0**.
  - `maximumReferenceExtendedDynamicRangeColorComponentValue` = 0.
  - Current headroom is 1.0 before the HDR pixel.
- After a 1×1 pt `CAMetalLayer` window (rgba16Float, extendedLinearDisplayP3, EDR on, `.screenSaver` level) clears to 2.0, the current headroom ramps:

  | Time | Headroom |
  |---|---|
  | 0.1 s | 1.07 |
  | 0.4 s | 1.61 |
  | 0.6 s | 2.12 |
  | 1.0 s | 3.70 |
  | 1.5 s | **7.12** (then holds) |

  The ramp is roughly exponential. So 160% is reached after about 0.4 s, and 200% after about 0.6 s. Keep capping the boost by the current headroom while it ramps.

## Colour table (public)
- `CGDisplayGammaTableCapacity` gives 1024 entries per channel, and the base table is close to identity.
- `CGSetDisplayTransferByTable` with every entry ×1.5 returns success. (ProDisplay notes that `…ByFormula` rejects values above 1 on macOS 26.)
- Nothing else rewrote the table over 5 s (Night Shift and True Tone off). With them on, this is untested: ProDisplay re-applies the table every second for that reason.
- `CGDisplayRestoreColorSyncSettings` restores the table exactly.
- **Screenshots are not brightened:** `screencapture` before and during a ×1.5 boost had the same average brightness (0.1726). The table changes only what the panel shows.
