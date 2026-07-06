---
name: video-review
description: >-
  Understand and critique a short video (roughly ≤30s) and give concrete,
  prioritized improvement suggestions. Claude can't ingest video or hear audio
  directly, so this skill uses ffmpeg to extract keyframes + a contact sheet +
  audio/metadata stats that Claude reads to "watch" the clip. Use this WHENEVER
  the user points at a video file or clip URL (.mp4/.mov/.webm/.gif) and wants it
  understood, described, reviewed, quality-checked, or improved — including AI-
  generated clips (text-to-video / image-to-video from Sora, Runway, Kling, Veo,
  Pika, and similar), screen recordings, ads, and social shorts. Triggers on
  "review this video", "what's wrong with this clip", "understand this video",
  "分析/理解这个视频", "why does this look bad", "how can I make this render better",
  "check this generated clip", or any request to judge a video's visual/audio/
  encoding quality. Prefer this over guessing from a filename — actually look at frames.
---

# Video Review

Claude cannot watch a video or hear its audio. This skill turns a short clip into
**images and measurements Claude can reason about**: full-resolution keyframes, a
contact-sheet montage, technical metadata, and audio loudness/silence stats. You
read those, then produce a structured, actionable critique.

Scope: tuned for clips **≤ ~30s** (AI-generated clips, social shorts, ad cuts,
screen recordings). Longer clips still work but fast events between samples can be
missed — trim first, or raise the frame count.

## Requirements

- `ffmpeg` + `ffprobe` (macOS: `brew install ffmpeg`; Debian/Ubuntu: `apt install ffmpeg`).
  The script checks and tells you if they're missing.
- Optional: `whisper` / `whisper-cli` for speech transcription. Without it, audio is
  measured (loudness, silence) but speech is not transcribed — say so honestly rather
  than inventing dialogue.

## Workflow

### 1. Extract everything with the bundled script

Run it once — it handles metadata, keyframes, the contact sheet, and audio stats:

```bash
bash <skill-dir>/scripts/analyze_video.sh "<path-or-url>" [--frames N] [--transcribe]
```

- Accepts a **local path or an http(s) URL** (URLs are downloaded first).
- `--frames N` overrides the auto count (default 6–12, scaled to duration). Raise it
  for fast-moving clips where morphing might hide between samples; lower it to save
  context on simple clips.
- `--transcribe` extracts speech if whisper is installed.

The script prints the metadata + audio stats and ends with a **"NEXT STEPS FOR CLAUDE"**
block listing the exact image files to read.

### 2. Actually look at the frames

This is the point of the skill — **do not skip it and review from the filename or the
metadata alone.**

- **Read the contact sheet first** for a whole-timeline glance (pacing, where things
  change, overall arc).
- **Then Read the individual full-res keyframes.** For a ≤30s clip, read all of them —
  the detail is where you catch morphing hands, identity drift, artifacts, and framing
  problems the thumbnail hides. Read them in timestamp order so you can track change
  *across* frames (e.g., does the character's face stay consistent from frame 00 → 11?).

### 3. Write the review

Follow the rubric and output template in
[references/review-rubric.md](references/review-rubric.md). Read it before writing so
the critique is structured and every issue is anchored to **where / what / the fix**.

The dimensions in brief — scan all, report only what's notable:
technical/encoding · visual quality · AI-generation defects (anatomy, morphing,
identity drift) · motion & pacing · composition & framing · audio.

## What makes the suggestions good

The user wants to *act*, not admire a description. So:

- **Anchor every issue** to a timestamp or frame index ("face drifts at frame 05→06,
  ~0:04–0:06"), never "somewhere in the middle".
- **Give the fix, not just the flaw.** An exact ffmpeg command (`-movflags +faststart`,
  `loudnorm=...`), a generation-parameter change (pin 720p, lower motion strength,
  add a face reference), or a precise regen target ("regenerate the 0:04–0:06 segment").
- **Prioritize** P0 (breaks the clip) → P1 (fix before shipping) → P2 (polish). If
  nothing is P0/P1, say the clip is solid — don't manufacture problems to fill a table.
- **Be honest about audio.** You measured it; you didn't hear it (unless transcribed).
  Frame conclusions as what the numbers imply.
- **Know the skill's edge.** An encoding/framing flaw is fixable with one ffmpeg command;
  a wrong-content or badly-morphed render is not — say plainly when the only real fix is
  to regenerate, instead of proposing a re-encode that can't help.

## Notes

- **AI-generated clips** (text-to-video / image-to-video from Sora, Runway, Kling, Veo,
  Pika, and similar) are the highest-value case — identity drift and morphing are common,
  fixable, and easy to miss without looking frame-by-frame. Lean on rubric §3.
- The script writes to a temp workspace and never touches the source file or the repo.
- If ffmpeg reports the clip is >35s, it warns and samples across the full length; for a
  careful review, re-run on a trimmed segment (`ffmpeg -i in.mp4 -ss 0 -t 30 -c copy clip.mp4`).
