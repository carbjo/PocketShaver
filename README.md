# PocketShaverX

A fork of [SheepShaver](https://github.com/kanjitalk755/macemu) that brings Mac OS X 10.0 - 10.4 emulation to macOS, iOS and iPadOS with Metal GPU acceleration, a UI built in Swift, LAN networking, and full touchscreen gamepad support.

PocketShaver extends the SheepShaver PowerPC emulation core with a Metal-accelerated graphics engine, a customizable on-screen gamepad, Bonjour peer-to-peer networking, a modern preferences system that adapts to the running platform, and a PowerPC-to-arm64 JIT compiler (built in on Mac Catalyst; enabled through StikDebug on iOS). The upstream BasiliskII (68k) and desktop SheepShaver targets are preserved alongside the iOS-specific additions.

For releases, check [GitHub releases](https://github.com/carbjo/PocketShaver/releases?q=PocketShaverX) and filter for PocketShaverX.

For emulation of Classic Mac OS, check original [PocketShaver](https://github.com/carbjo/PocketShaver).

## Features

### Metal GPU Acceleration

Mac OS X guests get hardware-accelerated OpenGL on both iOS and Mac Catalyst. The guest's own OpenGL framework is bridged to the host, where its calls are translated to Metal through SDL GPU:

- **OpenGL 1.4** -- The bridge reports itself as an OpenGL 1.4 renderer (`1.4 APPLE-bridge`). This covers the GL 1.2-1.4 core: 3D textures, BGRA and packed pixel formats, range-limited element drawing, multitexture, cube maps, S3TC/DXT compressed textures, texture border clamp and mirrored repeat, combine/add/dot3/crossbar texture environments, LOD bias, automatic mipmap generation, depth textures with shadow comparison, separate and constant-color blending, min/max and subtract blend equations, secondary color, fog coordinates, point parameters, window position, multi-draw arrays and stencil wrap.
- **Programmable shading** -- `GL_ARB_vertex_program` and `GL_ARB_fragment_program` assembly programs are translated to Metal Shading Language at runtime. The fixed-function pipeline is also implemented as Metal shaders.
- **Additional extensions** -- Vertex buffer objects (`GL_ARB_vertex_buffer_object`, emulated by the bridge), non-power-of-two and rectangle textures, anisotropic filtering, floating-point textures, and Apple's client storage, flush-render and pixel-buffer extensions.
- **Limits** -- 4 fixed-function texture units and 8 texture image units for fragment programs. Depth textures are limited to nearest filtering on the first two fixed-function units.
- **Per-OS extension list** -- The advertised extensions are filtered against what the guest's libGL exports, so older releases such as 10.1 see a shorter list instead of crashing on missing entry points.

There is no GLSL or OpenGL 2.0 support. This is a compatibility implementation for the games and applications of the period, not a conformance-certified driver.

### JIT Compiler (Mac Catalyst)

Mac OS X guests run on a PowerPC-to-arm64 dynamic recompiler written for the OS X guest CPU core (`osxguest/osxjit.cpp`). On Mac Catalyst it is always on and has no preference toggle. If its code memory can't be allocated, the emulator falls back to the interpreter.

- **Hot-block compilation** -- Code starts out in the interpreter. A block is compiled after it has been reached a few times (3 by default). Compiled blocks are kept in a 4-way cache of 262,144 entries, keyed by physical address and CPU mode, with a small direct-mapped cache in front for the most recent hits.
- **Block linking** -- Direct branches between compiled blocks are patched into plain arm64 branches. Indirect branches (`blr`, `bctr`) go through a 262,144-entry link table whose entries are checked against the target page's version.
- **Native integer and branch code** -- Integer arithmetic (including carry and record forms), logical, rotate and shift operations, condition-register logic, branches, load/store multiple, and common supervisor instructions such as special-register moves are emitted as arm64 code.
- **Inline memory access** -- Loads and stores translate guest addresses through an inline software-TLB lookup. Misses go through shared translation thunks.
- **Floating point** -- FP arithmetic, compares and conversions are native, including fused multiply-add. Single-precision loads and stores convert inline. Denormals, infinities and NaNs take a slower path so results stay bit-identical to the interpreter.
- **AltiVec and rare instructions** -- AltiVec arithmetic calls vector helper functions directly from compiled code. AltiVec loads and stores, cache hints and other rarely used instructions are run by the interpreter one at a time, and execution returns to the compiled block afterwards.
- **Self-modifying code** -- Each 4 KB page of guest RAM has a version counter. When code on a compiled page changes, its version is bumped, and stale blocks and links are dropped the next time they are reached.
- **W^X code memory** -- The translation cache is a 64 MB `MAP_JIT` region. Code is generated in a separate buffer and copied in with `pthread_jit_write_with_callback_np`, followed by an instruction-cache flush, as Apple Silicon's hardened runtime requires.

### JIT Compiler (iOS / iPadOS)

The same PowerPC-to-arm64 compiler also runs on iPhone and iPad. iOS only lets a process create executable memory while a debugger is attached to it, so PocketShaver gets its code memory through [StikDebug](https://github.com/StikDebug/StikDebug):

- **Setup** -- Install StikDebug and LocalDevVPN and pair them using iloader, as described in StikDebug's "How to enable JIT" instructions. Then turn on LocalDevVPN and launch PocketShaver from StikDebug instead of from the Home Screen. On iOS 26 and later, first assign the `universal.js` script to PocketShaver in StikDebug (long-press PocketShaver, then Assign script). This only has to be done once.
- **One code arena per launch** -- While StikDebug is attached, PocketShaver reserves a single 33 MB code arena and runs a small self-test in it before letting the debugger detach. The arena stays executable until the app quits, so you can switch away from PocketShaver and back freely.
- **Two memory strategies** -- On iOS 26 devices with TXM (A15 and later), StikDebug's script allocates the executable region and PocketShaver writes code through a second, writable mapping of the same pages. On earlier iOS versions, PocketShaver maps the memory itself and flips pages between writable and executable each time it publishes new code.
- **Status and relaunch** -- The **General** tab shows "JIT enabled" or "JIT not enabled". Tapping "JIT not enabled" either shows the setup instructions or offers to quit and relaunch PocketShaver through StikDebug. If the preferences screen is skipped at launch, **Advanced → Always launch with JIT enabled** relaunches PocketShaver through StikDebug automatically whenever it is started without JIT.
- **Interpreter fallback** -- Without a debugger handshake (a normal Home Screen launch, or the iOS Simulator), the emulator runs on the interpreter.

The iOS translation cache is 32 MB, compared with 64 MB on Mac Catalyst, to fit inside the single arena.

### On-Screen Gamepad (iOS / iPadOS)

A fully customizable virtual gamepad overlay for touchscreen play:

- Per-button assignment to keyboard keys, mouse clicks, or joystick types (mouse, WASD, arrows, 8-way)
- Configurable button grid layout
- Ordinary Classic Mac OS keyboard keys as well as special keys (Cmd-W, left click, right click, toggle audio etc.)
- Multiple saved configurations
- In-game editing mode for remapping buttons without leaving the emulator
- Example layouts included (arcade, FPS, RPG)

### Two-finger steering (iOS / iPadOS)

A new optional way of steering the mouse cursor on touchscreen that makes fast and accurate mouse control possible:

- **Accuracy** -- allows precise placement of cursor by not obscuring the cursor by your thumbs
- **Speed** -- allows quick placement of the cursor and mouse clicking at any place of the screen, by minimal thumb movement
- **Long drag** -- allows long mouse drag movements, for long click-and-drag actions or rectangular selection of a large area (as needed in real time strategy games)

### Touch Input (iOS / iPadOS)
- **Relative mouse mode** -- needed for certain game and software titles
- **Right-click** -- available as gamepad overlay key on touchscreen, as well as hardware support for physical mouse / mousepad
- **Soft keyboard** -- iOS keyboard bridged to emulated Mac input with configurable screen offset (top, middle, bottom)
- **Haptic feedback** -- independent toggles for gestures, mouse clicks, and key presses

### Bonjour LAN Networking

Peer-to-peer networking between devices over local network, using Bonjour:

- **Host mode** -- provides router functionality, shows connected clients
- **Client mode** -- discovers hosts via Bonjour, auto-join with persistent device tracking
- Device naming and renaming within the LAN
- Automatic reconnection after app suspension
- Networking between platforms also possible (iPhone to Mac etc.)
- Alternative Slirp networking also available

### Preferences

A tabbed preferences interface with five sections:

| Tab | Contents |
|---|---|
| **General** | Setup, disk management (create/import/delete), audio toggle, input options, haptic feedback, hints |
| **Graphics** | Monitor resolutions and frame rate (60/75/120 Hz), |
| **Network** | Slirp vs. Bonjour selection, host/client role, peer browsing, device naming |
| **Advanced** | RAM setting, performance metrics (FPS counter), UI options, relative mouse settings, bootstrap/ROM info, "Always launch with JIT enabled" (iOS) |

The UI adapts to the platform -- on macOS, the Gamepad tab is hidden and touch-specific options are suppressed.

### Disk and ROM Management

- Create new virtual disks with configurable size
- Import external disk images
- Install and validate Mac OS ROM files with version detection
- Boot disk selection and CD boot support

### Performance Monitoring

- FPS counter overlay option
- Network transfer rate overlay option

## Platform Support

| Platform | Status |
|---|---|
| iOS (iPhone/iPad) | Primary target -- full touch, gamepad, GPU acceleration, and JIT via StikDebug |
| Mac Catalyst | Supported -- native Mac build with the PowerPC-to-arm64 JIT compiler |

## Building

PocketShaver is built as an Xcode project:

```
SheepShaver/src/MacOSX/PocketShaverX.xcodeproj
```

Targets are included within the Xcode project for Mac Catalyst and iOS.
