# 🤖 Service: Frigate NVR Configuration

## **Overview**
This is the complete configuration for the Frigate NVR service. It is designed to work with **CodeProject.AI** for object, face, and plate detection and utilizes an NVIDIA RTX A4000; this is documented in the [NVR Infrastructure File](../infrastructure/nvr.md).

**HA consumers (Aug 2026):** zone AI notifications and flood lights use Frigate zones `driveway_zone` (driveway) and `near_front_door` (front_door / Front Yard). See [Zone Activity AI](../homeassistant/docs_ha/zone_activity_ai.md). Driveway detect is **1280×720**; zone AI notify titles take plates from Frigate LPR (`sensor.driveway_last_recognized_plate`), not LLM guesses. The excerpt below mirrors live zone names/filters after the Aug 2026 FP cleanup.

**Live Frigate (verified 2026-12-27):** the instance that serves `tv_camera` and `http://10.0.10.20:5000` runs on the Jetson as Docker container `frigate` (`ghcr.io/blakeblackshear/frigate:0.18.4-tensorrt-jp6`, compose `/var/docker/docker-infrastructure/jetson/docker-compose.yaml`). The config file that contains `tv_camera` is `/var/docker/docker-infrastructure/jetson/config/frigate/config.yml`. go2rtc stream `tv_camera` is `rtsp://172.16.90.119:8554/live`. NVR `10.0.10.16:5000` and `192.168.89.37:5000` refused connections. The YAML excerpt further down is the older NVR document and is not the live Jetson file.

**Live go2rtc hosts (2026-10-27):** back yard `10.0.20.3`, driveway `10.0.20.8`, front door `10.0.20.4`, west side `10.0.20.7`. These four are on the camera LAN. Garden north `192.168.89.12`, garden south `192.168.89.20`, east side `192.168.89.14`, and basement `192.168.89.22` stay on the house LAN until the back-yard cabling is finished. Basement exists in go2rtc and has no `cameras:` block. UniFi paths are `:554/s2`.

## **Full Configuration (`config.yml`)**
*Note: This file uses environment variables (e.g., `{MQTT_USER}`) which are defined in the [frigate.env](./frigate.env) file.*

```yaml
# yaml-language-server: $schema=http://{FRIGATE_IP}:5000/api/config/schema.json

mqtt:
  host: {MQTT_BROKER_IP}
  user: {MQTT_USER}
  password: {MQTT_PASSWORD}

detectors:
  # Integrated with CodeProject.AI machine at 172.20.0.6
  codeproject_ai:
    api_url: http://{CPAI_IP}:32168/v1/vision/detection
    type: deepstack

ffmpeg:
  hwaccel_args: preset-nvidia

go2rtc:
  streams:
    back_yard: rtsp://{CAMERA_USER}:{CAMERA_PASS}@{IP_BACKYARD}/axis-media/media.amp?videocodec=h264&camera=1
    driveway: rtsp://{CAMERA_USER}:{CAMERA_PASS}@{IP_DRIVEWAY}/axis-media/media.amp?videocodec=h264&camera=1
    front_door: rtsp://{IP_FRONT_DOOR}:554/s2
    west_side: rtsp://{CAMERA_USER}:{CAMERA_PASS}@{IP_WEST_SIDE}/axis-media/media.amp?videocodec=h264&camera=1
    basement: rtsp://{IP_BASEMENT}:554/s2
    garden_north: rtsp://{CAMERA_USER}:{CAMERA_PASS}@{IP_GARDEN_N}/axis-media/media.amp?videocodec=h264&camera=1
    garden_south: rtsp://{CAMERA_USER}:{CAMERA_PASS}@{IP_GARDEN_S}/axis-media/media.amp?videocodec=h264&camera=1
    east_side: rtsp://{IP_EAST_SIDE}:554/s2

record:
  enabled: true
  retain:
    days: 20
    mode: motion

snapshots:
  enabled: true
  retain:
    default: 40

birdseye:
  enabled: true
  mode: continuous

face_recognition:
  enabled: true

lpr:
  enabled: True
  known_plates:
    Family Car:
      - "{PLATE_ID_1}"
      - "{PLATE_ID_2}"

audio:
  enabled: True

detect:
  enabled: true # Required for Frigate 0.16+

cameras:
  back_yard:
    ffmpeg:
      inputs:
        - path: rtsp://127.0.0.1:8554/back_yard
          input_args: preset-rtsp-restream
          roles: [audio, detect, record]
    objects:
      track: [person, deer, dog, mouse, cat, face]
    zones:
      kitchen_lawn:
        coordinates: 0.2,0.4,0.5,0.25,0.8,0.35,0.9,0.7,0.6,0.95,0.15,0.9
        objects: [person, dog]
        friendly_name: Kitchen lawn
      back_yard_gate_approach:
        coordinates: 0.35,0.75,0.45,0.55,0.55,0.55,0.65,0.75,0.55,0.98,0.35,0.98
        objects: [person, dog]
        friendly_name: Back yard gate
    birdseye:
      order: 1

  driveway:
    ffmpeg:
      inputs:
        - path: rtsp://127.0.0.1:8554/driveway
          input_args: preset-rtsp-restream
          roles: [audio, detect, record]
    # detect resolution live: 1280x720
    objects:
      track: [person, deer, dog, car]
      filters:
        person:
          min_area: 4000
          min_score: 0.65
          threshold: 0.75
        car:
          min_area: 9800
          min_score: 0.65
          threshold: 0.75
    zones:
      driveway_zone:
        # Normalized coords (property apron; cuts public road + left parked pad/bins)
        coordinates: 0.36,1,0.3,0.72,0.22,0.52,0.2,0.38,0.32,0.3,0.52,0.28,0.72,0.28,0.85,0.33,0.95,0.48,0.99,0.78,1,1
        objects: [person, dog, car]
        friendly_name: Near Driveway
    review:
      alerts:
        required_zones:
          - driveway_zone
      detections:
        required_zones:
          - driveway_zone
    birdseye:
      order: 2

  front_door:
    ffmpeg:
      inputs:
        - path: rtsp://127.0.0.1:8554/front_door
          input_args: preset-rtsp-restream
          roles: [audio, detect, record]
    objects:
      track: [person, dog, cat]
    zones:
      near_front_door:
        coordinates: 361,451,557,473,661,403,1024,366,1024,576,0,576,0,294
        objects: [person, dog, cat]
    birdseye:
      order: 3

  west_side:
    ffmpeg:
      inputs:
        - path: rtsp://127.0.0.1:8554/west_side
          input_args: preset-rtsp-restream
          roles: [audio, detect, record]
    objects:
      track: [person, dog, cat]
    zones:
      west_gate_approach:
        # Normalized — tune on NVR after deploy (FOV covers west gate from house)
        coordinates: 0.1,0.5,0.4,0.3,0.7,0.35,0.85,0.55,0.75,0.95,0.15,0.95
        objects: [person, dog]
        friendly_name: West gate
    birdseye:
      order: 4

  garden_north:
    ffmpeg:
      inputs:
        - path: rtsp://127.0.0.1:8554/garden_north
          input_args: preset-rtsp-restream
          roles: [audio, detect, record]
    objects:
      track: [person, dog, cat]
    zones:
      garden_path:
        coordinates: 0.2,0.5,0.5,0.35,0.85,0.5,0.9,0.95,0.15,0.95
        objects: [person, dog]
        friendly_name: Garden path
    birdseye:
      order: 5

  garden_south:
    ffmpeg:
      inputs:
        - path: rtsp://127.0.0.1:8554/garden_south
          input_args: preset-rtsp-restream
          roles: [audio, detect, record]
    objects:
      track: [person, dog, cat]
    zones:
      garden_path:
        coordinates: 0.1,0.45,0.45,0.3,0.9,0.45,0.95,0.95,0.05,0.95
        objects: [person, dog]
        friendly_name: Garden path
      Peppers_and_Kale:
        coordinates: 0.293,0.998,0.292,0.67,0.221,0.635,0.194,0.849,0.082,0.992
      Tomatoes:
        coordinates: 0.392,0.99,0.352,0.712,0.38,0.586,0.42,0.59,0.524,0.996
      Zucchini:
        coordinates: 0.961,0.992,0.697,0.746,0.639,0.611,0.703,0.561,0.998,0.702,0.997,0.994
    birdseye:
      order: 6

  east_side:
    ffmpeg:
      inputs:
        - path: rtsp://127.0.0.1:8554/east_side
          input_args: preset-rtsp-restream
          roles: [audio, detect, record]
    objects:
      track: [person, dog, cat]
    zones:
      east_gate_approach:
        coordinates: 0.15,0.35,0.45,0.2,0.75,0.35,0.85,0.65,0.55,0.9,0.2,0.85
        objects: [person, dog]
        friendly_name: East gate
      east_lawn:
        coordinates: 0.25,0.55,0.55,0.45,0.8,0.6,0.75,0.95,0.3,0.95,0.15,0.75
        objects: [person, dog]
        friendly_name: East lawn
    birdseye:
      order: 7

  basement:
    ffmpeg:
      inputs:
        - path: rtsp://127.0.0.1:8554/basement
          input_args: preset-rtsp-restream
          roles: [audio, detect]
    birdseye:
      order: 8

version: 0.17-0