# Pose Server

This Python process owns webcam capture, pose tracking, gesture recognition, and the local WebSocket event stream used by Godot.

## Environment

The local Conda environment is installed at:

```sh
/Users/family/Documents/gamea/.conda-env
```

Run the simulated gesture server:

```sh
.conda-env/bin/python -m pose_server.main --simulate
```

Run the camera pipeline once webcam detection is implemented:

```sh
.conda-env/bin/python -m pose_server.main
```

Default WebSocket endpoint:

```text
ws://127.0.0.1:8765
```

