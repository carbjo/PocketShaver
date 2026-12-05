# glbench: OpenGL 1.4 checks for the Mac OS X guest

`glbench` is a small GLUT program that runs inside the Mac OS X guest (Panther and later). It checks the GL bridge against OpenGL 1.4. Each test draws into its own 32 × 32 cell of one window, reads the pixels back with `glReadPixels` and compares them with values worked out by hand. It does not just look at version and extension strings, since the bridge sets those itself.

| Group | Tests |
|---|---|
| `base.*` | Harness sanity on GL 1.1–1.3: clear, flat quad, `GL_REPLACE` texturing, two texture units, `GL_COMBINE`, `glDrawPixels`. If these fail, the 1.4 results mean nothing. |
| `gl14.version`, `gl14.entry_points`, `gl14.extension_strings` | `GL_VERSION` ≥ 1.4; the core 1.4 function names are exported (games look them up under those names); the 1.4-era extension names are listed. |
| `gl14.*` (rendering) | generate mipmap, mirrored repeat, texture env crossbar, LOD bias (texture env and per texture), separate blend functions, blend square, blend colour, blend equations (subtract, reverse subtract, min, max), secondary colour, fog coordinate, point parameters, window position, multi-draw arrays and elements, stencil wrap, depth textures, shadow comparison. |

Output lines all start with `GLBENCH` (`INFO`, `PASS`, `FAIL`, `SKIP`, `DONE`). A failure names the first wrong pixel, and how many other checks in that test also failed. Every line is flushed as soon as it is known, so a crash still leaves the earlier results.

## Running it on the host from scratch

`hostrun.py` does a full run without touching your disk:

```
guest/osxglbench/hostrun.py --app <PocketShaverX binary> [test-prefix ...]
```

It creates a qcow2 overlay over `Panther.qcow2`, which is only read, and shares this folder as a CD named `GLBench`. It starts the emulator with `--config`, opens Terminal from the Finder with the keyboard, `cd`s to `/Volumes/GLBench` (typing no `/`, which moves between keyboard layouts) and runs `sh run.sh`. Then it reads the `GLBENCH` lines from `osxguest.log`, where the emulator logs every guest `write()`. Screenshots (`desktop.png` before typing, `final.png` at the end) and the emulator's stdout end up in the `--work` folder. The Catalyst app writes `osxguest.log` into its bundle's `Contents/Resources`. The exit status is 0 only when every test passes.

Requirements:
- Xcode Tools on the guest disk (1.5 for Panther), and a user that logs in automatically.
- No other emulator using the base disk during the run. The script kills the emulator if the base disk's modification time changes.
- `qemu-img` (Homebrew).
- A Catalyst build that boots a `--config` prefs file as it is (`PreferencesViewControllerObjC.mm`). Older builds show the startup screen and rewrite the disk prefs.

The default `--boot 150` waits 150 guest seconds before typing. If the run times out, look at `desktop.png` first.

## Running it by hand in the guest

Put `glbench.c` and `run.sh` on a disk or folder CD the guest can see, then in Terminal:

```
sh /Volumes/GLBench/run.sh                 # all tests
sh /Volumes/GLBench/run.sh gl14.shadow     # tests whose names start with this
```

`run.sh` compiles with `cc ... -framework GLUT -framework OpenGL -lobjc` (Panther's GLUT needs libobjc linked explicitly) into `/tmp/glbench`. Results also go to `/tmp/glbench.txt`. `/tmp/glbench -k` keeps the window open afterwards, and `-l` lists the tests.

## Reference run on the host

The same source builds on current macOS (legacy GL 2.1) as a check of the tests themselves:

```
clang -std=c89 -o /tmp/glbench guest/osxglbench/glbench.c -framework GLUT -framework OpenGL -Wno-deprecated-declarations
/tmp/glbench
```

On an M2 Max (2.1 Metal - 90.5) every test passes except `gl14.lod_bias_env`. Apple's driver ignores the texture-environment LOD bias (`glTexEnvf(GL_TEXTURE_FILTER_CONTROL, GL_TEXTURE_LOD_BIAS, ...)`) without raising an error. The per-texture bias works.

## Results

**With the GL 1.4 bridge work (2026-12-05): 27 pass, 0 fail.** The bridge now reports "1.4 APPLE-bridge". The fixes in the run that went from 13 to 27:
- slots 541–548 (point parameters, fog coordinate), 568–569 (multi-draw) and 570–585 (window position) are handled by the bridge instead of falling through to Apple's software renderer
- the SDL-GPU shim gained mirrored repeat, `GL_GENERATE_MIPMAP`, constant-colour blend factors, texture-environment LOD bias, crossbar sources, attenuated point sizes and packed-depth textures with ARB_shadow compares in its Metal shader
- points never drew at all on SDL-GPU: `GL_POINTS` is 0, which the shim read as "not inside glBegin"

### Baseline before that work (2026-12-05)

PocketShaverX Catalyst Release (SDL-GPU), Panther, Xcode Tools 1.5: **13 pass, 14 fail**. All `base.*` tests pass, so the harness works in the guest.

| Result | Tests |
|---|---|
| Pass | `entry_points` (Panther's libGL exports every 1.4 name), `lod_bias_texture`, `blend_func_separate`, `blend_square`, `blend_equation`, `secondary_color`, `stencil_wrap` |
| Fail: not advertised | `version` ("1.3 APPLE-bridge"); `extension_strings` is missing EXT_blend_color, NV_blend_square, EXT_fog_coord, ARB_point_parameters, ARB_window_pos, EXT_multi_draw_arrays, EXT_stencil_wrap, ARB_depth_texture, ARB_shadow |
| Fail: GL error | `lod_bias_env` (GL_MAX_TEXTURE_LOD_BIAS is INVALID_ENUM), `fog_coord` (GL_FOG_COORDINATE_SOURCE is INVALID_ENUM), `depth_texture` and `shadow` (GL_DEPTH_COMPONENT textures are INVALID_VALUE) |
| Fail: wrong pixels | `generate_mipmap` (level 2 is blue, not the purple average), `mirrored_repeat` (wraps like GL_REPEAT), `env_crossbar` (black), `blend_color` (constant colour ignored), `point_parameters` (even a plain size 8 point draws nothing), `window_pos` (raster position is transformed by the matrices), `multi_draw_arrays` and `multi_draw_elements` (nothing drawn) |

Two of these were already advertised as extensions: `GL_SGIS_generate_mipmap` and `GL_ARB_texture_mirrored_repeat`. Their results are wrong even now.
