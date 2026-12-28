# Stats Saver

Stats Saver is a native macOS 15+ screen saver for Intel and Apple Silicon. It displays a clock and date while the fork of Stats supplies live readings. It uses the Graphs layout inspired by [ClockSaver](https://github.com/kunalkishor01/ClockSaver). No additional helper or network service is required.

## Local build

Use a Mac with full Xcode, its command-line tools and Icon Composer available to the upstream Stats build. Development used Xcode 27.2. Run these commands from the checkout root on the feature branch.

```bash
bash StatsSaver/build.sh
bash StatsSaver/test.sh
```

The first script creates and verifies universal, locally ad-hoc signed products in `build/StatsSaver/latest`. Each build gets a separate artifacts directory. The second runs native checks in the signed-in graphical session, including a cross-process request using test readings, two offscreen drawings, and loading the bundle in a test host. It does not install the products or alter lock preferences.

These local builds are for personal testing. They are not notarized. Ad-hoc signing does not carry upstream's signing identity or app group. Features that depend on it, including WidgetKit sharing and the original fan-control helper, may not work in a local build. Keep the original Stats app. No new code requests fan control. If macOS rejects a transferred build, build locally with compatible Xcode or use a properly signed and notarized distribution. Do not disable Gatekeeper or SIP.

## Per-user installation

Quit Stats first. Run on the destination machine only after choosing to install. If transferring built products, preserve the full app and saver directory trees and symlinks under `build/StatsSaver/latest/` beside the source checkout. From the repository root run

```bash
bash StatsSaver/install.sh
```

The script refuses to overwrite existing destinations. It installs to `~/Applications/Stats.app` and `~/Library/Screen Savers/StatsSaver.saver`, and opts the fork into publishing via the boolean preference `StatsSaverEnabled`. Launch the copy in your home Applications folder. Keep only one Stats instance running. The original app and fork share Stats preferences and the bundle identifier. Installing an upstream update over the fork removes the publisher.

In System Settings select StatsSaver, then use its Options sheet. Arrange graph rows with the arrows. CPU and fans start hidden. To see CPU temperature alone enable CPU and Temperature and clear Usage and Cores. GPU has its own Temperature control. Select one, two or five minutes of rolling history. Storage capacity and disk activity can be shown independently. Stats chooses its configured volume or the startup volume. The saver never displays a volume name.

Enable the relevant modules in Stats. Power, temperatures and fans use Sensors. A label-only widget may suspend the corresponding Stats reader. Use a live widget when necessary. An unavailable field displays a dash. System power is PSTR, never an estimate obtained by adding component power. Memory pressure comes from the OS and is independent of the fraction of RAM in use.

## Data and permissions

The saver posts a notification without a payload roughly every two seconds while animating. The app publishes only numeric readings, times and a disk generation counter in a private, atomically replaced snapshot. It never transmits network addresses, user or process names, disk identifiers or credentials. The last snapshot can remain on disk. Samples expire individually. If the app stops responding the saver returns to the clock and date after about six seconds. Graphs are held in memory during the session. Reduce Motion stops the drift. macOS controls dismissal and password protection.

If only the clock appears, keep preview running briefly and check the modification time of `~/Library/Caches/io.github.jasonlam510.StatsSaver/snapshot.json`. A missing file points to the running app, opt-in preference or request delivery. If the file updates but the host cannot read it, use **Choose data folder** in Options and select that cache directory with Command-Shift-G. The saver stores a read-only security-scoped bookmark. Access may differ between macOS releases. Do not grant Full Disk Access.

## Validation on each Mac

1. Compare the displayed data with the running fork. Toggle a module, disconnect the network, change disks, check idle fans, and verify unavailable readings and history gaps.
2. Test Options, preview, full screen, secondary displays, wake and dismissal. Check normal authentication under the existing password policy. Confirm that writes stop after the saver exits.
3. Inspect CPU, energy and memory over a full history window. Check GPU, temperatures, PSTR and fan availability on Macmini8,1 running 15.7.9. Apple Silicon results cannot establish Intel sensor support.

## Rollback and upstream updates

Select another saver and quit the fork. Move only the two installed bundles and the StatsSaver cache directory to Trash, then run `defaults delete eu.exelban.Stats StatsSaverEnabled`. Relaunch your previous Stats copy. Do not delete the Stats preferences domain.

Keep master aligned with exelban/stats. Merge upstream/master into the feature branch and rerun both scripts. Saver-specific code lives in this directory. Kit compiles Snapshot and Publisher, and the existing readers and disk selection callbacks pass a limited set of readings into Kit.
