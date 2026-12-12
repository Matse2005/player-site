#!/usr/bin/env bash
# Builds the demo series (Sintel, Blender Foundation, CC BY 3.0) into ./sintel/.
# Crops the film to 9:16, splits it into episodes and writes HLS plus series.json.
# Usage: ./make-demo.sh [source.mkv] [episodes]
# Needs ffmpeg and ffprobe on the PATH. The source file is never committed.
set -euo pipefail

cd "$(dirname "$0")"

SRC="${1:-../sources/Sintel.2010.1080p.mkv}"
EPISODES="${2:-10}"
OUT="sintel"
BASE_URL_NOTE="URLs in series.json are relative to the manifest URL"

[ -f "$SRC" ] || { echo "Source not found: $SRC" >&2; exit 1; }

TOTAL=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$SRC")
EP_LEN=$(awk -v t="$TOTAL" -v n="$EPISODES" 'BEGIN { printf "%.3f", t / n }')

# Centre crop to 9:16 of the full height, then scale to 540x960.
VF="crop=trunc(ih*9/16/2)*2:ih,scale=540:960:flags=lanczos,setsar=1"

rm -rf "$OUT"
mkdir -p "$OUT"

ENTRIES=""
for i in $(seq 1 "$EPISODES"); do
  DIR="$OUT/ep$i"
  mkdir -p "$DIR"
  START=$(awk -v l="$EP_LEN" -v i="$i" 'BEGIN { printf "%.3f", (i - 1) * l }')
  echo "Episode $i of $EPISODES (from ${START}s)"

  ffmpeg -v error -y -ss "$START" -t "$EP_LEN" -i "$SRC" \
    -map 0:v:0 -map 0:a:0 -sn -dn \
    -vf "$VF" \
    -c:v libx264 -preset slow -crf 26 -maxrate 1200k -bufsize 2400k \
    -profile:v main -pix_fmt yuv420p -r 24 -g 48 -keyint_min 48 -sc_threshold 0 \
    -c:a aac -b:a 96k -ac 2 \
    -f hls -hls_time 6 -hls_playlist_type vod -hls_flags independent_segments \
    -hls_segment_filename "$DIR/seg_%03d.ts" "$DIR/index.m3u8"

  ffmpeg -v error -y -ss 3 -i "$DIR/index.m3u8" -frames:v 1 -q:v 4 "$DIR/thumb.jpg"

  DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$DIR/index.m3u8")
  DUR=$(awk -v d="$DUR" 'BEGIN { printf "%d", d + 0.5 }')
  [ -n "$ENTRIES" ] && ENTRIES="$ENTRIES,"
  ENTRIES="$ENTRIES
    { \"id\": \"ep$i\", \"title\": \"Episode $i\", \"url\": \"ep$i/index.m3u8\", \"thumbnail\": \"ep$i/thumb.jpg\", \"duration\": $DUR }"
done

cp "$OUT/ep1/thumb.jpg" "$OUT/cover.jpg"

cat > "$OUT/series.json" <<EOF
{
  "version": 1,
  "title": "Sintel",
  "description": "A lonely warrior searches for the dragon she lost. Demo series for the player app.",
  "cover": "cover.jpg",
  "orientation": "vertical",
  "credits": "Sintel by the Blender Foundation (durian.blender.org), CC BY 3.0. Cropped to 9:16 and split into episodes.",
  "episodes": [$ENTRIES
  ]
}
EOF

# The demo catalog lists the demo series. Relative URLs resolve against the catalog URL.
cat > catalog.json <<EOF
{
  "version": 1,
  "title": "Demo catalog",
  "series": [
    { "id": "sintel", "title": "Sintel", "cover": "sintel/cover.jpg", "url": "sintel/series.json" }
  ]
}
EOF

echo "Done: $OUT/series.json ($BASE_URL_NOTE)"
du -sh "$OUT"
