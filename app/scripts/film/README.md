# The opening of My Bike Studio

`scene.html` draws the film with a shader, `draw(seconds)`, around one picture of the machine: seen from its right side, cut out, lamp to the right. For another machine change the picture and the places in `M` (lamp, ground, tyres and the three close shots). `frames.cjs` writes the frames with Playwright, `ffmpeg` joins them.

```bash
# next to scene.html: cut2x.png, the cut-out (bike.webp) in the middle of 1200 x 800, enlarged twice
node frames.cjs wide 1920 1080 0 0 260 1     # folder, size, tall?, first, end, step
node frames.cjs tall 864 1536 1 0 260 1
ffmpeg -framerate 30 -i wide/%04d.jpg -c:v libvpx-vp9 -crf 36 -b:v 0 -an film-wide.webm
ffmpeg -framerate 30 -i wide/%04d.jpg -c:v libx264 -crf 24 -pix_fmt yuv420p -movflags +faststart -an film-wide.mp4
```

The last frame is also `film-wide.webp` and `film-tall.webp`, for whoever does not get the film. The form comes at 5.45 seconds (`LIT` in `app/public/w/film.js`).
