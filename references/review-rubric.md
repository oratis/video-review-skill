# Video Review Rubric

Reviewing dimensions for a short clip. **Don't grade every dimension** — scan all of
them, then report only what's notable. A clean clip gets a short review; the value is
in catching the specific things that are wrong and saying exactly how to fix them.

Each issue you raise should answer three questions: **where** (timestamp / frame index),
**what** (the concrete defect you can see or measure), and **the fix** (an ffmpeg flag,
a generation-parameter change, or a regen target). Vague notes like "improve quality"
are useless — anchor everything.

## 1. Technical / encoding
Read from the metadata block; you don't need frames for this.
- **Aspect & orientation** — Does it match the target surface? A 16:9 clip shown in a
  9:16 vertical feed gets letterboxed (big black bars). Portrait feeds want 9:16 source.
- **Resolution** — 720p is the usual sweet spot for short social clips; 1080p costs ~2×
  the bytes for little perceived gain on a phone. Flag over-spec resolution.
- **Bitrate** — A talking-head or slow scene at 10–14 Mbps is wasteful and slow to load;
  motion-light content re-encodes fine at 2–4 Mbps. A busy/detailed clip starved at
  <1 Mbps will show blocking. Judge bitrate *relative to motion*.
- **Fast-start** — For web/CDN playback the `moov` atom must precede `mdat` (fast-start),
  or the player waits to download the whole file before the first frame. Fix:
  `ffmpeg -i in.mp4 -c copy -movflags +faststart out.mp4`.
- **fps** — 24–30 is normal. Sub-16 fps looks choppy; check if it's the source or a
  generation limit.
- **Duration** — Is the clip padded with a dead/frozen head or tail?

## 2. Visual quality (per-frame)
- Sharpness vs. blur (motion blur is fine; a soft *static* frame is not).
- Compression artifacts: blocking, banding in gradients/skies, mosquito noise on edges.
- Temporal flicker: does a surface shimmer/boil across consecutive frames?

## 3. AI-generation defects (if this is a generated clip — Sora, Runway, Kling, Veo, Pika, etc.)
This is where most fixable problems live. Look hard at:
- **Anatomy** — hands (extra/fused fingers), faces (asymmetry, dead eyes), limbs
  (extra, bent wrong), teeth. Hands and background faces fail most.
- **Morphing / warping** — objects that smear, melt, or change shape between frames.
- **Identity drift** — does the *same* character keep the same face, hair, outfit, and
  colors across the clip? Compare the first, middle, and last keyframes. Drift is the
  #1 reason a character clip feels broken.
- **Object permanence** — items appearing/vanishing, backgrounds that reshuffle.
- **Text rendering** — any on-screen text is usually garbled; call it out.
- **Physics** — hair/cloth/water moving unnaturally, floating contact, wrong gravity.
- **Wrong content** — sometimes the render has nothing to do with the intended subject.
  This is not a re-encode problem; the only fix is to regenerate. Say so.

## 4. Motion & pacing
- Is motion smooth and intentional, or frozen (static "video" that should have moved)?
- Camera work: purposeful push/pan, or drifting/vibrating aimlessly?
- Pacing for the length: does a 5s clip earn its 5s, or is half of it a held frame?

## 5. Composition & framing
- Subject placement, headroom, and whether the crop cuts off heads/faces.
- Does the framing survive the target aspect (safe area for captions/UI overlays)?
- Is the **first frame** a strong, representative image? It's usually the poster/thumbnail —
  a blurry or mid-blink first frame hurts click-through even if the clip is great.

## 6. Audio
Claude can't hear — reason from the stats (and transcript if present):
- **Presence** — Should this have audio and doesn't (or vice-versa)?
- **Loudness** — `mean_volume` far below ~-16 dB is too quiet; `max_volume` at/near 0 dB
  means clipping. Social platforms target roughly -14 LUFS. Fix quiet/hot audio with
  `loudnorm`: `ffmpeg -i in.mp4 -af loudnorm=I=-14:TP=-1.5:LRA=11 -c:v copy out.mp4`.
- **Silence** — a long silent head/tail, or a gap where speech/music should be.
- **Sync** — if transcribed, does dialogue plausibly line up with lip/mouth frames?
- **VO vs. native audio** — if the clip already has native/generated music, an added
  voiceover track may fight it; note if one should win.

## Output format

Use this shape. Keep "What works" short; spend the words on issues and fixes.

```
## Video Review: <filename>

**Snapshot** · <WxH> · <aspect>/<orientation> · <dur>s · <fps>fps · ~<Mbps> Mbps · <audio: yes/no> · fast-start <yes/no>
**Verdict** · <one line: ship as-is / fix-then-ship / regenerate — with the single biggest reason>

### What works
- <1–3 genuine strengths, or "—">

### Issues (highest impact first)
| Pri | Where | Issue | Why it matters |
|-----|-------|-------|----------------|
| P0  | 0:04–0:06 (frame 05→06) | character's face drifts to a different person | breaks identity; core to a character clip |
| P1  | whole clip | 12 Mbps for a near-static scene | slow first-frame load, no visual payoff |
| P2  | 0:00 (frame 00) | first frame is a mid-blink poster | weak thumbnail |

### Recommended changes
1. **[P0]** <concrete action — regen target, param change, or exact ffmpeg command>
2. **[P1]** <...>
3. **[P2]** <...>
```

Priorities: **P0** breaks the clip (regenerate/re-render), **P1** clearly worth fixing
before shipping, **P2** polish. If nothing is P0/P1, say so plainly — don't invent
problems to fill the table.
