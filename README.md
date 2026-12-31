# Upload-it

App de Mac para grabar beats desde Ableton Live y publicarlos en YouTube, Instagram Reels y TikTok.

- `app/` — la app nativa (Swift): ventana, selector de zona tipo Mayús+Cmd+5 y grabación de pantalla y cámara con ScreenCaptureKit.
- `device/BeatUploader/` — el dispositivo de Max for Live que va en el Master y el servidor local que monta y sube los vídeos.
- `build.sh` — compila la app (lo hace GitHub Actions en cada cambio y deja `Upload-it.zip` como artefacto).
