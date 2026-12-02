# 4D Swarm Simulation

Implement a four-dimensional swarm/flocking simulation in `/4dswarm`.

## Project structure

- Create a single `index.html` containing the page markup, styles, and application JavaScript.
- Use Three.js for rendering; a plain HTML/JavaScript implementation is preferred over Vite or React.
- Port only the 3D visualizer and viewpoint controls from the sibling `3dmap` directory. Do not copy or introduce its backend, database, authentication, or login functionality.
- Do not modify anything in `/3dmap`.

## Simulation model

- Create a variable number of agents.
- Each agent has its own randomized position, direction, and velocity in 4D space `(x, y, z, w)`.
- The turn-radius and acceleration controls set nominal values. Give each agent independent, stable multipliers uniformly distributed from 0.2 to 1.8 for each parameter (+/- 80%), including the leader. Preserve these multipliers during simulation and population changes; randomizing replaces them.
- Replace preset movement modes with independent Separation, Alignment, Cohesion, Leader, Lover, Centroid, Origin, and Disturbances checkboxes.
- Cap each enabled vector's magnitude at 1, preserving weaker corrections, then average the enabled vectors with equal coefficients, except for the intentionally stronger Disturbances vector described below. Enabled vectors that currently evaluate to zero still count in the average. Cap the final combined steering at 1 to preserve acceleration limits. With everything unchecked, agents coast with no steering. Remove the old boids weights, following personalities, and alternating-mode scheduler.
- Local 4D boids rules include separation from close neighbors, alignment with nearby velocities, and cohesion toward the local neighborhood's center. Their neighborhoods include all agents and use Euclidean distance across all four coordinates.
- Alignment matches actual average neighbor velocity, rather than always requesting maximum speed. Separation adds repulsion without braking forward flight, while local cohesion is proportional to the neighborhood-center offset, scaled by maximum speed divided by neighborhood radius; it does not subtract the agent's velocity.
- Leader-following matches the leader's velocity plus a positional catch-up correction `(leader.position - agent.position) / 6`, with desired velocity limited to the shared maximum speed. This carries forward motion through the flock instead of merely chasing the leader's current position.
- When Leader is enabled, the first agent's Leader vector seeks a smooth, randomized swooping target bounded within 12 units of the origin; all other agents' Leader vectors follow that first agent. Generate independent random phases and rates (0.072 to 0.168 radians per simulated second) for four sinusoidal coordinates. Seek the target at a desired cruising speed of 2.2 units per simulated second. Advance the path only with simulated time, and generate a new path when randomizing the flock.
- The leader uses the same nominal acceleration and turn-radius controls, per-agent variation rules, and speed limits as everyone else. Its swooping vector participates in the same equal-weight average as its other enabled vectors; it does not override them. Without Leader enabled, the first agent behaves like everyone else.
- Use the first agent as the leader, preserving it when agents are added or removed from the end of the population. Randomizing creates a new flock and leader. A one-agent flock has no followers.
- Centroid contributes attraction outside a soft radius of 12 units from the full flock's 4D centroid, ramping to strength 1 over the next 12 units.
- Origin contributes attraction toward `(0, 0, 0, 0)` outside a radius of 25 units, ramping to strength 1 over the next 20 units.
- Both attractions are zero inside their respective radii and use full 4D distances. They participate in the equal-weight average only when checked, for every agent including the leader. No hidden global pulls are applied.
- Every 15 to 30 simulated seconds, introduce a shared repulsion point that passes through the current flock centroid. Move it along a random 4D direction at 4 units per simulated second for 15 simulated seconds (1.5 real seconds at 1x playback). Its path follows the live centroid's translation rather than extrapolating one agent's position far into the future, so the gust passes through the flock rather than missing it.
- Disturbance repulsion affects all agents within a true 4D radius of 60 units, five times the 12-unit neighbor radius. Keep full spatial strength inside 30 units, tapering smoothly to zero from 30 to 60 units using smoothstep. Ease temporal strength in over the first 20% of the event, hold full strength for the middle 60%, and ease out over the final 20%. Multiply its contribution by `DISTURBANCE_STRENGTH = 2` after individual vector caps, before dividing by the enabled-vector count. This deliberately lets the gust compete with other rules near its core rather than being clipped back to an ordinary vector. Cap only the final combined steering at 1; preserve true 4D radial repulsion, acceleration limits, speed limits, and turn-radius constraints.
- Pause freezes leader motion and disturbance scheduling/motion. Unchecking Disturbances freezes its scheduler and removes its steering contribution and status indicator; checking it resumes that scheduler. Randomizing clears active disturbances and resets their countdown.
- Use a neighborhood radius of 12 units and separation radius of 4 units. Compute Separation, Alignment, and Cohesion independently in one shared neighbor search, only if at least one is enabled. Normalize the accumulated Separation direction; Alignment is the average neighbor velocity minus current velocity; Cohesion is the local centroid offset scaled by maximum speed divided by neighborhood radius.
- Compute all agents' steering from the same pre-step state. Use a 4D spatial grid to limit neighbor searches.
- Limit the combined steering acceleration to each agent's effective acceleration (nominal setting times its multiplier), and constrain 4D speed to 1.5 through 4 units per simulated second.
- Keep flocking steering separate from integration so later versions can experiment with other behaviors.
- Enforce each agent's effective turn radius (nominal setting times its multiplier) by limiting velocity direction changes to `speed / effectiveTurnRadius` radians per simulated second.
- The simulation has no world boundaries. Agents are not wrapped or reflected at an edge.
- Use frame-time-based integration so motion remains consistent at different rendering frame rates.
- Expose a live speed multiplier from 0.25x to 5x in 0.25x increments. The former 2x pace (ten times real time) is now the default 1x; 5x requests fifty simulated seconds per real second. Viewpoint controls remain at normal speed.
- Decouple simulation ticks from rendering with a simulated-time accumulator. Through 1x speed, ticks are 0.1 simulated seconds apart; above 1x, scale tick duration by the selected multiplier to bound the cost of high-speed playback. Substep movement integration to at most 0.05 simulated seconds using each tick's calculated steering.
- Adaptively throttle only simulation progress when rendering is sustained below a target frame rate. The selected speed remains the maximum requested rate. The browser targets 45 FPS and the native screensaver targets its requested 30 FPS. Ignore visibility gaps, resume/startup, and unusually long frames; after a 30-frame warm-up, measure a one-second rolling sample and use a smoothed 0.25-1.0 workload multiplier. Reduce immediately under sustained load, recover gradually by 0.05 per sample, and continue rendering/interpolation every available frame.
- Render every animation frame, interpolating previous and current tick states using the accumulator's fractional progress. At 0.25x this requests 25 flocking updates per real second instead of five per rendered frame. Higher speeds sample flocking decisions less frequently per simulated second and can produce somewhat different trajectories; achievable playback speed depends on frame rate and population.

## Controls

Include live controls for:

- Movement vectors: independent Separation, Alignment, Cohesion, Leader, Lover, Centroid, Origin, and Disturbances checkboxes. Default all on except Cohesion, Centroid, and Disturbances.
- Randomize checkbox (off by default): once every four seconds at 1x playback, flip exactly one uniformly selected movement-vector checkbox, including Disturbances. Scale the interval with playback speed and freeze progress while paused. Disable the eight individual vector checkboxes while Randomize is enabled, but keep their checked states synchronized with the simulation. Keep Randomize itself enabled so it can be stopped.
- Agent count
- Keep the turn-radius and acceleration controls hidden, retaining their current defaults and simulation behavior.
- Speed: 0.25x through 5x, defaulting to 1x (the former 2x pace)
- Hide the Viewpoint button group; retain mouse/touch dragging, keyboard orbit, and wheel zoom.
- Reset/randomize
- Pause/resume
- Fullscreen: fill the browser's website area with the canvas, hiding the header and control panel. Keep a small bottom-right canvas button visible in both layouts: Fullscreen to enter, Show controls to exit. Also retain the panel's Fullscreen button and support Escape. Resize the renderer and camera on entry, exit, and viewport changes without resetting simulation state.

Use sensible UI defaults, exposed as constants:

- 100 agents
- Turn radius: 20 simulation units
- Acceleration: 1 simulation unit per second squared

Changing the agent count should add or remove agents without requiring a page reload. Changing turn radius or acceleration should immediately scale every agent's effective value while preserving its multiplier. Zero nominal acceleration means zero steering acceleration for all agents.

Speed changes take effect immediately without resetting the flock or changing pause state. They scale movement, leader paths, and disturbance scheduling together. Randomizing preserves the selected speed and checkboxes.
- Preserve fractional interpolation progress when speed changes, freeze it while paused, and clear the accumulator when randomizing. Newly added agents initialize both interpolation endpoints to their starting state.

### Movement vectors

- **Separation:** repel nearby agents inside the separation radius.
- **Alignment:** match average neighbor velocity.
- **Cohesion:** move toward the local neighborhood's centroid.
- **Leader:** follow the collectively shared first agent; that agent contributes swooping steering instead.
- **Lover:** follow an individually assigned agent's velocity plus positional catch-up. Shuffle agents into one closed chain, where each follows the next and the final agent follows the first. Every agent has a different target and is followed exactly once, with no self-following or separate short cycles. A singleton has a zero Lover vector.
- **Centroid:** softly attract toward the entire flock's 4D centroid.
- **Origin:** softly attract toward the 4D origin.
- **Disturbances:** enable occasional localized passing repulsion.
- Keep Lover targets stable during simulation and checkbox changes; regenerate the chain only when the population changes or the flock is randomized, without retaining removed agents as targets.
- Checkbox changes take effect live without resetting positions, velocities, maneuver multipliers, interpolation progress, speed, or pause state. Motion limits and simulated-time scheduling are preserved for every combination.
- Turning Randomize off restores manual control and keeps the current vector states; turning it on starts a fresh four-second interval without an immediate flip. Automatic flips use the same vector-state update as manual changes and do not reset the flock or Lover targets. The Randomize swarm button remains a separate population-reset action and preserves the Randomize setting and current vector states.

## Rendering

- Display the `x`, `y`, and `z` components as a Three.js scene.
- Interpolate XYZ positions and velocity-derived headings between simulation ticks. Use interpolated W positions for colors and interpolated positions for camera-centroid tracking, so all visual motion remains in sync without rerunning flocking on every frame.
- Keep the viewpoint's fourth-dimensional coordinate fixed at `w = 0`.
- Represent each agent with an arrowhead that points along the XYZ projection of its 4D travel direction.
- If the XYZ projection is too small to provide a stable direction, render the agent as a sphere until a visible 3D direction is available.
- Do not project 4D motion into an additional apparent XYZ motion; W remains a hidden simulation dimension except for the arrow color described below.

## Fourth-dimension color

- Color communicates `abs(agent.w - 0)` for each agent.
- Recalculate the minimum and maximum W distances across the flock every frame and normalize distances to that current range.
- Use a rainbow gradient for the normalized value. Nearer agents use the violet end and farther agents use the red end.
- If every agent has the same W distance, avoid division by zero and use a single stable color from the gradient.
- The color normalization is relative to the current flock, not to a fixed world scale.
- Show the fourth-dimension color-scale legend in the control column; keep W-based agent colors unchanged.

## Visualizer behavior

- Preserve the useful viewport behavior from `3dmap`, including responsive sizing and orbit controls.
- When shown side by side, stretch the control column and canvas viewport to matching heights. Preserve the stacked layout on smaller screens.
- Start at a reasonable fixed zoom level. The camera may track the 3D midpoint of the flock, but it should not continuously zoom to fit all agents; later spreading agents may move outside the viewport.
- Allow the user to zoom manually with the mouse wheel.
- Hide the 3D axes guide at rest. Show it during keyboard orbiting or an active pointer drag after movement begins, and for 150 ms after wheel zoom changes. Hide it again after interaction ends; blur or lost pointer capture clears active interaction.
- Keep rendering efficient enough for the default 100-agent simulation and dispose of Three.js resources when they are removed or replaced.

## Future extension

Design steering so future versions can add other behaviors without rewriting integration or rendering.

## Personal macOS screensaver

The `screensaver/` directory has two build targets: the normal Metal target for reliable native screensaver rendering and an archived WebKit target for visual comparison. Neither build changes the browser application.

### Build and test

Requires macOS, Apple's Command Line Tools, and Node.js/npm:

```sh
cd screensaver
npm ci
npm test
```

To rebuild or test the archived WebKit version, use `npm run build:webkit` or `npm run test:webkit`.

For visual tuning, run `npm run preview`. This opens the same native Metal `ScreenSaverView` in a resizable 1280×800 macOS window and watches `SwarmScreenSaverMetal.m`, `Shaders.metal`, and `build.mjs`. Saving a watched file rebuilds the saver and automatically relaunches the preview window. There is no screensaver installation or `legacyScreenSaver` cache involved. Close the preview window or press Ctrl-C in the terminal to stop.

`npm run build` builds without opening the test window. The normal target is output as `screensaver/build/4D Swarm Metal.saver`, plus `screensaver/build/4D Swarm Metal.zip`. It is locally ad-hoc-signed, universal Apple Silicon/Intel, and targets macOS 14 or newer. The separately named WebKit target is output only by `build:webkit`. This is for personal installation, not a notarized distribution.

The normal build is a native Objective-C `ScreenSaverView`/Metal implementation. It renders instanced 3D cone and sphere meshes through a depth-tested, 4x-MSAA Metal pipeline with directional/fill lighting, specular highlights, fog, a star field, interpolated 4D state, and relative W-color normalization. It does not use WKWebView, JavaScript, Three.js, an image bridge, or network access.

It also bundles `thumbnail.png` (90×58) and `thumbnail@2x.png` (180×116), matching macOS's built-in screensaver-selector thumbnail convention. These images are generated from the native Metal preview rather than a generic bundle icon.

The archived WebKit build bundles the current `index.html` with Three.js for visual-reference testing and is selected only with `--webkit`/the `build:webkit` script. It is not the installation target for macOS 26 because WebGL in the legacy ScreenSaverView host exhibits compositor failures.

### Install

Double-click `screensaver/build/4D Swarm Metal.saver` in Finder and choose installation for the current user if prompted. Then select **4D Swarm Metal** in System Settings' screensaver chooser and use its preview. The distinct WebKit/Metal names and executable identities prevent the two implementations from sharing the legacy Screen Saver plugin cache. The build does not install or activate the saver automatically.

Both targets start with the website's current defaults: 500 agents, Separation, Alignment, Leader, Lover, and Origin enabled. Automatic Randomize is active from launch, so it flips one uniformly selected movement vector every four seconds at 1x playback. The browser application's Randomize default remains off.

The normal Metal target advances the same 4D simulation natively with fixed 0.1-second ticks and substeps no larger than 0.05 seconds. It maintains the same agent steering vectors, follower chain, origin/centroid soft attraction, gust timing and strength, randomization interval, turn/speed constraints, W-derived rainbow normalization, and interpolated previous/current position and velocity. It uses one spatial grid for 4D neighboring-agent searches instead of all-pairs comparisons.

Rendering submits all arrow and sphere instances in two instanced draws over shared static geometry. A smaller star draw supplies the same fixed 4D-derived star field. The camera follows the interpolated XYZ centroid, retains the fixed 48-unit orbit distance, and uses the browser's 55-degree vertical field of view and 0.1/3000 clipping range. W remains hidden except for agent color.

`npm test` opens a temporary native test window and verifies the universal Metal bundle, 500 instanced agent submissions, sustained native rendering, an actual Randomize flip, native-frame dark/color pixel output, preview resizing, and stop/restart cleanup. `npm run test:webkit` verifies the archived WebKit target. Final selection and preview inside macOS System Settings must still be checked manually; third-party saver hosting and multi-monitor behavior can vary between macOS releases.

If Metal initialization fails, the normal saver draws the native error details directly on-screen. Because macOS can retain a loaded screensaver plugin in `legacyScreenSaver`, after reinstalling a changed bundle quit System Settings and restart that host if the prior version is still shown. The Metal and WebKit versions use distinct bundle IDs, principal classes, names, and executable names.


