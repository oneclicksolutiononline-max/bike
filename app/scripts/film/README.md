# The opening of My Bike Studio

`scene.html` draws the film from one picture (`app/public/w/night.webp`) with a shader: `draw(seconds)`. `frames.cjs` writes the frames with Playwright, `ffmpeg` joins them.

```bash
# next to scene.html: night2x.png, night.webp enlarged to 2484 x 1656
node frames.cjs wide 1920 1080 0 0 255 1     # folder, size, tall?, first, end, step
node frames.cjs tall 864 1536 1 0 255 1
ffmpeg -framerate 30 -i wide/%04d.jpg -c:v libvpx-vp9 -crf 36 -b:v 0 -an film-wide.webm
ffmpeg -framerate 30 -i wide/%04d.jpg -c:v libx264 -crf 24 -pix_fmt yuv420p -movflags +faststart -an film-wide.mp4
```

The last frame is also `film-wide.webp` and `film-tall.webp`, for whoever does not get the film. The form comes at 5.35 seconds (`LIT` in `app/public/w/film.js`).
