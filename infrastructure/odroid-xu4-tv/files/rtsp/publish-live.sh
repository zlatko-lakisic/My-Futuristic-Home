#!/system/bin/sh
# Publish the C525 video and microphone to MediaMTX.
#
# The USB host controller on this board dies if a capture process is
# interrupted by a signal while it is changing a USB endpoint setting.
# MediaMTX stops this script with SIGINT when the last viewer leaves, so
# the capture processes ignore termination signals and ffmpeg is asked to
# quit through its standard input instead.

/data/local/rtsp/uvcled setxu 8 9 0 1 >/dev/null 2>&1

PORT="${RTSP_PORT:-8554}"
NAME="${MTX_PATH:-live}"
FIFO=/data/local/rtsp/mic.fifo
CTRL=/data/local/rtsp/ffmpeg.ctrl

rm -f "$FIFO" "$CTRL"
mkfifo "$FIFO"
mkfifo "$CTRL"

# Ignore termination and broken-pipe signals in the capture processes.
trap '' INT TERM PIPE HUP

# C525 microphone: mono, 16-bit, 48 kHz. tinycap writes a WAV file,
# so feed it through a pipe and drop the 44-byte WAV header.
/data/local/rtsp/blocksig tinycap "$FIFO" -D 1 -d 0 -c 1 -r 48000 -b 16 &
CAP=$!

# ffmpeg ignores stdin commands such as q when any -i name starts with
# pipe:. The mic is already on fd 3, so name that descriptor instead.
/data/local/rtsp/blocksig dd if="$FIFO" bs=44 skip=1 2>/dev/null | /data/local/rtsp/blocksig /system/bin/ffmpeg -hide_banner -loglevel warning \
  -thread_queue_size 512 -f v4l2 -input_format mjpeg -video_size 1280x720 -framerate 10 -i /dev/video0 \
  -thread_queue_size 512 -f s16le -ar 48000 -ac 1 -i /proc/self/fd/3 \
  -map 0:v:0 -map 1:a:0 \
  -c:v libx264 -preset ultrafast -tune zerolatency -pix_fmt yuv420p \
  -profile:v baseline -g 10 -keyint_min 10 -sc_threshold 0 -b:v 1500k -maxrate 1500k -bufsize 1500k \
  -c:a aac -b:a 64k -ar 48000 -ac 1 -profile:a aac_low \
  -f rtsp -rtsp_transport tcp "rtsp://127.0.0.1:${PORT}/${NAME}" \
  3<&0 < "$CTRL" &
FF=$!

# Keep the control pipe open so ffmpeg does not see end of input.
exec 4> "$CTRL"

stop_requested=0
request_stop() {
  stop_requested=1
}
trap request_stop INT TERM HUP

# Wait until ffmpeg exits or MediaMTX asks this script to stop.
while kill -0 "$FF" 2>/dev/null; do
  if [ "$stop_requested" -eq 1 ]; then
    break
  fi
  sleep 1
done

if kill -0 "$FF" 2>/dev/null; then
  echo q >&4
  i=0
  while kill -0 "$FF" 2>/dev/null && [ "$i" -lt 10 ]; do
    sleep 1
    i=$((i + 1))
  done
fi

exec 4>&-

# tinycap exits by itself once ffmpeg closes the audio pipe.
i=0
while kill -0 "$CAP" 2>/dev/null && [ "$i" -lt 5 ]; do
  sleep 1
  i=$((i + 1))
done
rm -f "$FIFO" "$CTRL"
wait "$FF" 2>/dev/null
exit 0
