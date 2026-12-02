# 4D Swarm

4D Swarm is an interactive flocking simulation with a browser-based visualizer and an optional macOS screen saver. Agents move in four dimensions; the browser renders their XYZ positions, while their distance along W is shown through color.

## Web app

Serve the repository root with a local web server and open `index.html`. For example:

```sh
python3 -m http.server 8000
```

Then visit <http://localhost:8000>. The page loads Three.js from jsDelivr, so an internet connection is required.

### Controls

- Enable or disable Separation, Alignment, Cohesion, Leader, Lover, Centroid, Origin, and Disturbances independently. By default, Separation, Alignment, Leader, Lover, and Origin are enabled.
- Turn on **Randomize** to automatically toggle one movement vector at a time; it is off by default.
- Change the agent count or use **Randomize swarm** to create a new flock.
- Set the simulation speed from 0 to 5× in 0.25× increments. A speed of 0 pauses the simulation.
- Drag to orbit, scroll to zoom, or use the arrow keys or WASD to orbit. The fullscreen button hides the controls; press Escape to return.

The color guide shows each agent's relative distance from W = 0, from nearer (violet) to farther (red).

## macOS screen saver

The `screensaver/` directory provides a native Metal screen saver and an optional WebKit build for comparison. The WebKit screen saver does not work reliably: WebGL rendering in macOS's legacy `ScreenSaverView` host has compositor failures. The WebKit build is retained for comparison only; use the Metal target for installation.

Building requires macOS 14 or newer, Apple's Command Line Tools, and Node.js/npm:

```sh
cd screensaver
npm ci
npm test
```

`npm test` builds and tests the native Metal target. Other useful commands:

```sh
npm run build          # Build the Metal screen saver
npm run preview        # Open a resizable Metal preview; rebuild when renderer files change
npm run build:webkit   # Build the WebKit comparison target
npm run test:webkit    # Build and test the WebKit comparison target
```

The Metal build is universal for Apple Silicon and Intel Macs. It produces `build/4D Swarm Metal.saver` and `build/4D Swarm Metal.zip`. Double-click the `.saver` bundle to install it, then select **4D Swarm Metal** in System Settings. Builds are ad-hoc-signed for personal use and are not notarized. The screen saver starts with 500 agents and automatic movement-vector randomization enabled.
