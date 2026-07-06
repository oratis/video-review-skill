# video-review — a Claude skill for understanding short videos

A [Claude Agent Skill](https://docs.claude.com/en/docs/claude-code/skills) that lets
Claude **watch and critique a short video (≤~30s)** and hand back concrete, prioritized
improvement suggestions.

Claude can't ingest a video file or hear audio directly. This skill bridges that gap:
it uses `ffmpeg` to turn a clip into things Claude *can* reason about — full-resolution
keyframes, a contact-sheet montage, technical metadata, and audio loudness/silence
stats — then Claude reads those and writes a structured review.

It's especially useful for **AI-generated clips** (text-to-video / image-to-video from
Sora, Runway, Kling, Veo, Pika, and similar), where identity drift, morphing hands, and
over-heavy bitrate are common and only catchable by looking frame-by-frame — but it works
just as well on screen recordings, ads, and social shorts.

## How it works

```
  video ──► analyze_video.sh (ffmpeg) ──►  ┌── metadata (res / aspect / bitrate / fps / fast-start)
                                           ├── N full-res keyframes      ─┐
                                           ├── 1 contact-sheet montage    ├─► Claude reads the images
                                           └── audio loudness / silence  ─┘   + stats, writes a review
                                               (+ optional whisper transcript)
```

The script prints a report ending with an explicit list of image files for Claude to
read. Then Claude follows a review rubric and produces a critique where **every issue is
anchored to `where / what / the fix`**, prioritized P0 → P2.

## Install

Skills live in a `.claude/skills/` directory. Drop this folder in either place:

- **Per project** (shared with a repo): `<your-repo>/.claude/skills/video-review/`
- **Personal** (all your sessions): `~/.claude/skills/video-review/`

```bash
git clone https://github.com/oratis/video-review-skill.git
mkdir -p ~/.claude/skills
cp -r video-review-skill ~/.claude/skills/video-review
```

The skill is auto-discovered by Claude Code and other Agent-Skills-compatible runtimes.

## Requirements

- **`ffmpeg` + `ffprobe`** — `brew install ffmpeg` (macOS) / `apt install ffmpeg` (Debian/Ubuntu).
- Optional: **`whisper`** (or `whisper-cli`) for speech transcription. Without it, audio is
  *measured* (loudness, silence) but speech isn't transcribed — the skill says so instead of
  inventing dialogue.

## Usage

Just ask Claude in natural language — the skill triggers on things like:

> "review this video: `~/Downloads/clip.mp4`"
> "what's wrong with this generated clip?"
> "分析一下这个视频，给点改进建议"

You can also run the extractor directly:

```bash
bash scripts/analyze_video.sh path/or/https-url.mp4 [--frames N] [--transcribe]
```

- Accepts a **local path or an http(s) URL** (URLs are downloaded first).
- `--frames N` overrides the auto count (default 6–12, scaled to duration).
- `--transcribe` transcribes speech if whisper is installed.

## Example review output

```
## Video Review: clip.mp4
Snapshot · 720x1280 · 9:16/portrait · 5.0s · 24fps · ~14 Mbps · audio yes · fast-start yes
Verdict  · fix-then-ship — strong render, but over-heavy bitrate and a weak final frame

### Issues (highest impact first)
| Pri | Where              | Issue                                   | Why it matters                  |
| P1  | whole clip         | ~14 Mbps for a slow single-subject shot | 3–4× over-spec; slow to load    |
| P1  | 3.8s–5.0s (fr 4→5) | clip ends on the back of the head       | weak last impression / loop     |

### Recommended changes
1. [P1] ffmpeg -i in.mp4 -c:v libx264 -crf 23 -preset slow -c:a copy -movflags +faststart out.mp4
2. [P1] trim the tail so the clip ends on a face-visible frame: -t 4.0
```

## What it does *not* do

- It doesn't *hear* audio — it measures loudness/silence, and transcribes only if `whisper`
  is installed. Conclusions about speech are framed as what the numbers imply.
- It doesn't regenerate video. When a clip's problem is wrong content or a badly-morphed
  render (not an encoding/framing issue), the review says the only real fix is to
  regenerate — it won't pretend a re-encode can help.
- It's tuned for short clips (≤~30s). Longer videos work but fast events between frame
  samples can be missed; trim first or raise `--frames`.

## License

[MIT](LICENSE) © 2026 oratis
