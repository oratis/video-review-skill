#!/usr/bin/env bash
#
# analyze_video.sh — turn a short (<=~35s) video into things Claude can actually see:
#   - technical metadata (ffprobe)
#   - evenly-spaced full-resolution keyframes (Claude reads these to judge quality)
#   - a single contact-sheet montage (cheap whole-timeline overview)
#   - audio stats: loudness, silence, and optional speech transcription
#
# Claude can't ingest video or hear audio. This script bridges that gap so the
# model can review a clip frame-by-frame and reason about the soundtrack.
#
# Usage:
#   analyze_video.sh <video-path-or-url> [--out <dir>] [--frames N] [--transcribe]
#
# Options:
#   --out <dir>      Where to write frames/contact sheet (default: a fresh temp dir)
#   --frames N       Number of full-res keyframes (default: auto, 6–12 by duration)
#   --transcribe     Transcribe speech if `whisper`/`whisper-cli` is installed
#
# The script prints a report to stdout ending with an explicit list of image files
# for Claude to Read. It never fails the whole run over a single missing sub-metric.

set -euo pipefail

# ---------------------------------------------------------------------------
# Parse args
# ---------------------------------------------------------------------------
INPUT=""
OUT=""
FRAMES="auto"
TRANSCRIBE="0"

while [ $# -gt 0 ]; do
  case "$1" in
    --out)        OUT="$2"; shift 2 ;;
    --frames)     FRAMES="$2"; shift 2 ;;
    --transcribe) TRANSCRIBE="1"; shift ;;
    -h|--help)    grep '^#' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)            if [ -z "$INPUT" ]; then INPUT="$1"; else echo "unexpected arg: $1" >&2; exit 2; fi; shift ;;
  esac
done

if [ -z "$INPUT" ]; then
  echo "usage: analyze_video.sh <video-path-or-url> [--out <dir>] [--frames N] [--transcribe]" >&2
  exit 2
fi

command -v ffmpeg  >/dev/null 2>&1 || { echo "ERROR: ffmpeg not found (brew install ffmpeg)"  >&2; exit 1; }
command -v ffprobe >/dev/null 2>&1 || { echo "ERROR: ffprobe not found (brew install ffmpeg)" >&2; exit 1; }

[ -n "$OUT" ] || OUT="$(mktemp -d "${TMPDIR:-/tmp}/video-review.XXXXXX")"
mkdir -p "$OUT/frames"
FRAMES_DIR="$OUT/frames"

# ---------------------------------------------------------------------------
# Resolve input: download URLs so seeking/re-reads are fast and local
# ---------------------------------------------------------------------------
case "$INPUT" in
  http://*|https://*)
    SRC="$OUT/source.mp4"
    echo "Downloading $INPUT ..." >&2
    curl -fsSL "$INPUT" -o "$SRC" || { echo "ERROR: download failed" >&2; exit 1; }
    ;;
  *)
    SRC="$INPUT"
    [ -f "$SRC" ] || { echo "ERROR: file not found: $SRC" >&2; exit 1; }
    ;;
esac

# ---------------------------------------------------------------------------
# Metadata (ffprobe)
# ---------------------------------------------------------------------------
ffprobe -v error -show_format -show_streams -of json "$SRC" > "$OUT/metadata.json" 2>/dev/null || true

probe() { ffprobe -v error "$@" "$SRC" 2>/dev/null || true; }

DURATION=$(probe -show_entries format=duration -of csv=p=0)
WIDTH=$(probe   -select_streams v:0 -show_entries stream=width       -of csv=p=0 | head -1)
HEIGHT=$(probe  -select_streams v:0 -show_entries stream=height      -of csv=p=0 | head -1)
RFR=$(probe     -select_streams v:0 -show_entries stream=r_frame_rate -of csv=p=0 | head -1)
VCODEC=$(probe  -select_streams v:0 -show_entries stream=codec_name  -of csv=p=0 | head -1)
VBR=$(probe     -show_entries format=bit_rate -of csv=p=0)
SIZE=$(probe    -show_entries format=size     -of csv=p=0)
ACODEC=$(probe  -select_streams a:0 -show_entries stream=codec_name  -of csv=p=0 | head -1)
ACHAN=$(probe   -select_streams a:0 -show_entries stream=channels    -of csv=p=0 | head -1)
ASR=$(probe     -select_streams a:0 -show_entries stream=sample_rate -of csv=p=0 | head -1)
# Fast-start (moov atom before mdat) matters a lot for web streaming latency.
# Single trace pass; whichever atom appears first wins. Non-mp4 → unknown.
FIRST_ATOM=$(ffprobe -v trace "$SRC" 2>&1 | grep -o -E "type:'(moov|mdat)'" | head -1 || true)
case "$FIRST_ATOM" in
  *moov*) FASTSTART="yes" ;;
  *mdat*) FASTSTART="no" ;;
  *)      FASTSTART="unknown" ;;
esac

# numeric fallbacks
[ -n "$DURATION" ] && [ "$DURATION" != "N/A" ] || DURATION="0"
FPS=$(awk -v r="${RFR:-0/1}" 'BEGIN{ n=split(r,a,"/"); if(n==2 && a[2]+0>0) printf "%.2f", a[1]/a[2]; else print r }')
SIZE_MB=$(awk -v s="${SIZE:-0}" 'BEGIN{ printf "%.1f", s/1048576 }')
VBR_MBPS=$(awk -v b="${VBR:-0}" 'BEGIN{ if(b+0>0) printf "%.2f", b/1000000; else print "n/a" }')
ORIENT=$(awk -v w="${WIDTH:-0}" -v h="${HEIGHT:-0}" 'BEGIN{ if(h>w) print "portrait"; else if(w>h) print "landscape"; else print "square" }')
ASPECT=$(awk -v w="${WIDTH:-0}" -v h="${HEIGHT:-1}" 'BEGIN{ if(h>0){ g=w; b=h; while(b){t=b;b=g%b;g=t}; printf "%d:%d", w/g, h/g } else print "?" }')

echo "=============================================================="
echo " VIDEO REVIEW  —  $(basename "$INPUT")"
echo "=============================================================="
echo "Resolution : ${WIDTH:-?}x${HEIGHT:-?}  ($ORIENT, ${ASPECT})"
echo "Duration   : ${DURATION}s"
echo "Frame rate : ${FPS} fps"
echo "Video      : ${VCODEC:-?}  ~${VBR_MBPS} Mbps  ${SIZE_MB} MB total"
if [ -n "$ACODEC" ]; then
  echo "Audio      : ${ACODEC}  ${ACHAN:-?}ch  ${ASR:-?}Hz"
else
  echo "Audio      : (no audio track)"
fi
echo "Fast-start : ${FASTSTART}  (moov before mdat → true web fast-start)"

# Duration guard — this skill targets <=30s clips.
OVER=$(awk -v d="$DURATION" 'BEGIN{ print (d>35)?1:0 }')
if [ "$OVER" = "1" ]; then
  echo ""
  echo "⚠️  This clip is longer than the ~30s this skill is tuned for."
  echo "    Frames are sampled across the FULL length, so fast events may be missed."
  echo "    For a close review, re-run on a trimmed segment or raise --frames."
fi

# ---------------------------------------------------------------------------
# Keyframe extraction (full resolution — detail matters for artifact spotting)
# ---------------------------------------------------------------------------
if [ "$FRAMES" = "auto" ]; then
  FRAMES=$(awk -v d="$DURATION" 'BEGIN{ n=int(d/2.5+0.5); if(n<6)n=6; if(n>12)n=12; print n }')
fi

echo ""
echo "Extracting $FRAMES keyframes ..."
i=0
FRAME_LIST=""
while [ "$i" -lt "$FRAMES" ]; do
  T=$(awk -v d="$DURATION" -v i="$i" -v n="$FRAMES" 'BEGIN{ printf "%.2f", d*(i+0.5)/n }')
  LABEL=$(awk -v t="$T" 'BEGIN{ printf "%05.1f", t }')     # e.g. 006.0
  IDX=$(printf "%02d" "$i")
  OUTFILE="$FRAMES_DIR/frame_${IDX}_t${LABEL}s.jpg"
  # -ss before -i = fast seek; accurate enough for a representative frame.
  ffmpeg -nostdin -loglevel error -ss "$T" -i "$SRC" -frames:v 1 -q:v 2 -y "$OUTFILE" 2>/dev/null || true
  if [ -f "$OUTFILE" ]; then
    printf "  frame %s  @ %6.2fs  →  %s\n" "$IDX" "$T" "$OUTFILE"
    FRAME_LIST="$FRAME_LIST$OUTFILE"$'\n'
  fi
  i=$((i+1))
done

# ---------------------------------------------------------------------------
# Contact sheet (one montage = cheap whole-timeline glance)
# ---------------------------------------------------------------------------
CONTACT="$OUT/contact_sheet.jpg"
COLS=$(awk -v n="$FRAMES" 'BEGIN{ c=int(sqrt(n)); if(c*c<n)c++; if(c<1)c=1; print c }')
ROWS=$(awk -v n="$FRAMES" -v c="$COLS" 'BEGIN{ r=int(n/c); if(r*c<n)r++; if(r<1)r=1; print r }')
ffmpeg -nostdin -loglevel error -pattern_type glob -i "$FRAMES_DIR/frame_*.jpg" \
  -vf "scale=320:-1,tile=${COLS}x${ROWS}:padding=6:margin=6:color=white" \
  -frames:v 1 -y "$CONTACT" 2>/dev/null || true
[ -f "$CONTACT" ] && echo "" && echo "Contact sheet (${COLS}x${ROWS}) → $CONTACT"

# ---------------------------------------------------------------------------
# Audio analysis
# ---------------------------------------------------------------------------
if [ -n "$ACODEC" ]; then
  echo ""
  echo "--- Audio ---"
  VOL=$(ffmpeg -nostdin -hide_banner -i "$SRC" -af volumedetect -f null - 2>&1 \
        | grep -E "mean_volume|max_volume" || true)
  [ -n "$VOL" ] && echo "$VOL" | sed 's/^\[[^]]*\] /  /'
  SIL=$(ffmpeg -nostdin -hide_banner -i "$SRC" -af silencedetect=noise=-40dB:d=0.4 -f null - 2>&1 \
        | grep -E "silence_(start|end|duration)" || true)
  if [ -n "$SIL" ]; then
    echo "  silence (below -40dB, >0.4s):"
    echo "$SIL" | sed 's/^\[[^]]*\] /    /'
  else
    echo "  no notable silence gaps"
  fi

  if [ "$TRANSCRIBE" = "1" ]; then
    WAV="$OUT/audio.wav"
    ffmpeg -nostdin -loglevel error -i "$SRC" -ar 16000 -ac 1 -y "$WAV" 2>/dev/null || true
    if command -v whisper >/dev/null 2>&1; then
      echo "  transcribing with whisper ..."
      whisper "$WAV" --model base --output_dir "$OUT" --output_format txt >/dev/null 2>&1 || true
      [ -f "$OUT/audio.txt" ] && { echo "  transcript → $OUT/audio.txt"; sed 's/^/    /' "$OUT/audio.txt"; }
    elif command -v whisper-cli >/dev/null 2>&1; then
      echo "  transcribing with whisper-cli ..."
      whisper-cli -f "$WAV" -otxt -of "$OUT/audio" >/dev/null 2>&1 || true
      [ -f "$OUT/audio.txt" ] && { echo "  transcript → $OUT/audio.txt"; sed 's/^/    /' "$OUT/audio.txt"; }
    else
      echo "  (whisper not installed — speech not transcribed. audio extracted to $WAV)"
    fi
  else
    echo "  (speech not transcribed; pass --transcribe if whisper is installed)"
  fi
fi

# ---------------------------------------------------------------------------
# Hand off to Claude
# ---------------------------------------------------------------------------
echo ""
echo "=============================================================="
echo " NEXT STEPS FOR CLAUDE"
echo "=============================================================="
echo "1. Read the contact sheet for a whole-timeline overview:"
echo "     $CONTACT"
echo "2. Read the individual full-res keyframes (all of them for a short clip):"
printf "%s" "$FRAME_LIST" | sed 's/^/     /'
echo "3. Combine what you SEE with the metadata + audio stats above, then write"
echo "   the review using the rubric in references/review-rubric.md."
echo ""
echo "Workspace: $OUT"
