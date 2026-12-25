#!/bin/bash
# Makes the recording that belongs to "Policy Gradients.pdf": its four pages
# with black bars, and a dark room between the second and the third.
set -e
here="$(cd "$(dirname "$0")" && pwd)"; work="$(mktemp -d)"
pdftoppm -r 100 -scale-to-x 640 -scale-to-y 328 -png "$here/Policy Gradients.pdf" "$work/p"
frame() { ffmpeg -v error -y "${@:1:$#-1}" -frames:v 1 "${@: -1}"; }
for n in 1 2 3 4; do
  frame -i "$work/p-$n.png" -vf "pad=640:360:0:16:black" "$work/f$n.png"
done
frame -f lavfi -i "color=c=0x202020:s=640x360" "$work/dark.png"
printf "file '%s'\nduration %s\n" f1.png 8 f2.png 10 dark.png 6 f3.png 10 f4.png 10 > "$work/list.txt"
echo "file 'f4.png'" >> "$work/list.txt"
ffmpeg -v error -y -f concat -safe 0 -i "$work/list.txt" -f lavfi -i "sine=frequency=220:sample_rate=22050" -filter:a volume=0.05 \
  -t 44 -r 10 -g 20 -c:v libx264 -crf 30 -pix_fmt yuv420p -c:a aac -b:a 24k -movflags +faststart "$here/Policy Gradients.mp4"
