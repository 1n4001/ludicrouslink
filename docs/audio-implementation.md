# Audio

Audio is not streamed.

The screen is what has to reach the browser. Sound is already playing through the car's Bluetooth connection, so the gateway does not encode, forward, or play audio.

`RECORD_AUDIO` may still be on the manifest from earlier experiments. Nothing in the live path opens an audio recorder. Do not add an AAC, Opus, or Web Audio pipeline unless that product decision changes.

The rest of the historical audio design (RTMP, GStreamer, Opus) has been removed.
