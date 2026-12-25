# Frontend

React app in `frontend/`. It connects to `/ws`, decodes H.264, and sends touch.

## Files

```
frontend/src/
├── components/StreamViewer.tsx
├── components/Controls.tsx
└── services/
    ├── H264Decoder.ts       # WebCodecs
    └── TinyH264Decoder.ts   # WASM fallback
```

## Decode

If `VideoDecoder` exists, `H264Decoder` builds an `avcC` description from SPS/PPS and draws to the canvas. If configure fails, or the browser has no WebCodecs, `TinyH264Decoder` is used instead. The viewer waits for an IDR before decoding.

Screenshot saves whichever canvas is actually showing the picture.

## Touch

Pointer events on the video picture become `ClientMessage` / `TouchEvent` with x and y in 0..1 of the displayed frame, not the letterbox. A press in the black bars, or in the top strip while the controls are hidden, shows the controls instead of poking the phone.

## Dev server

```bash
cd frontend && npm run dev
```

Vite is on port 5173 and points the socket at `ws://<hostname>:8080/ws`. `npm run build` writes `frontend/dist/`, which Gradle copies to `backend/public/`.
