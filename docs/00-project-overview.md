# Project Overview

## Product Goal

Create an arcade motion-sports game where the player uses a webcam as the controller. The first sports are tennis and 2v2 volleyball. The long-term direction is a small collection of Wii Sports-style games built around forgiving motion intent rather than exact body-to-object collision.

## Target Feel

The game should feel responsive, readable, and forgiving. A good player swing should produce a satisfying shot even if the tracked wrist position is not physically intersecting the racket or ball. The game should infer intent, grade timing, and generate a believable sport action.

## Why Godot 4 And Python

Godot is the right place for:

- 3D court and world rendering
- Ball physics and collision
- Game states and scoring
- AI opponent behavior
- UI, menus, effects, audio, and export

Python is the right place for:

- Webcam access through OpenCV
- Pose tracking with MediaPipe
- Gesture recognition and calibration
- Debug views for skeletons, wrist trails, and thresholds
- Local WebSocket server

This split keeps camera and machine-vision logic outside the game engine. Godot receives clean controller-like events instead of raw pose data.

## Initial Scope

The first complete playable target is:

- One-player tennis
- Two-player tennis path with vertical split-screen
- 2v2 volleyball scaffold
- Local webcam swing control
- AI opponent
- Primitive 3D court and characters
- Arcade scoring to 7 points
- Calibration screen or command-line calibration step
- Keyboard fallback controls for development and accessibility
- Standing play by default, with seated play allowed

## Out Of Scope For The First Prototype

- Exact racket-to-ball collision from tracked hand position
- Online multiplayer
- Same-camera two-player tracking
- Complex animation retargeting
- Real tennis scoring
- Polished stadium assets
- Full character customization

## Current Reference Decisions

- Use Godot 4.7 stable if installing now. The official Godot archive lists 4.7-stable as released on June 18, 2026.
- Use Godot `WebSocketPeer` for the local client connection.
- Use MediaPipe Pose Landmarker or MediaPipe Pose APIs in Python for body landmarks.
- Prefer `.glb` and `.gltf` for imported 3D assets.
- Use `config/game_settings.json` for project defaults.
- Use Godot built-in physics for sport balls and intent-based rules for hits.

## Useful Official References

- Godot homepage: https://godotengine.org/
- Godot macOS download: https://godotengine.org/download/macos/
- Godot archive: https://godotengine.org/download/archive/
- Godot WebSocket docs: https://docs.godotengine.org/en/stable/tutorials/networking/websocket.html
- Godot `WebSocketPeer`: https://docs.godotengine.org/en/4.4/classes/class_websocketpeer.html
- MediaPipe Pose Landmarker: https://developers.google.com/edge/mediapipe/solutions/vision/pose_landmarker
- MediaPipe Pose Landmarker Python: https://developers.google.com/edge/mediapipe/solutions/vision/pose_landmarker/python
