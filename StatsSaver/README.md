# Stats Saver

A standalone macOS 15+ screen saver for Intel and Apple Silicon. Leave the official Stats app installed and running. The saver also works when Stats is closed. Installation adds only the saver to the current user's Screen Savers folder.

## Build and test

Use Xcode with the macOS 15 SDK or newer. From the root of the checkout on the feature/stats-saver branch run

    bash StatsSaver/build.sh
    bash StatsSaver/test.sh

The build script builds only the StatsSaver scheme, verifies the Intel and Apple Silicon slices, and ad-hoc signs the bundle. The output is build/StatsSaver/standalone/StatsSaver.saver. Use the standalone path even if older paired builds still exist under latest.

The test script checks counter baselines, disabled widgets, live readings, history, preferences and drawing. It loads the built bundle into a test host and exercises preview and full-size view lifecycles. This requires a signed-in graphical session. Its permissions can differ from Apple's screen saver host.

For a separate check of unavailable SMC readings on development machines with sandbox-exec, run this after the tests

    sandbox-exec -p '(version 1)(allow default)(deny iokit-open)' build/StatsSaver/StatsSaverChecks --deny-smc

This temporary test restriction applies only to the checks process. It does not emulate every restriction of the macOS saver host.

## Install for one user

On the destination Mac run the following from the checkout after building or placing the unpacked version 2 bundle at the standalone path above

    bash StatsSaver/install.sh

The installer verifies the identifier, version and local code signature before copying. It refuses to overwrite an existing saver. To upgrade, select another saver first and move the previous StatsSaver.saver aside. There is no need to quit Stats, change its preferences or install any helper.

Select StatsSaver in System Settings under Screen Saver and open Options. System Settings may need to reopen to discover a newly installed bundle. macOS retains control of activation, dismissal and password protection. For removal, select another saver and move ~/Library/Screen Savers/StatsSaver.saver to Trash.

Local builds are not notarized. A downloaded or transferred bundle may be blocked by Gatekeeper. Build locally or use a signed and notarized distribution. Do not disable system protections.

## Dashboard and permissions

Use the up and down arrows to arrange rows. Turn graphs off for values only. For CPU temperature alone, enable CPU and Temperature and clear Usage and Cores. CPU and fan rows start hidden. GPU has a separate Temperature switch. Memory has a pressure indicator, and the storage capacity bar and read/write graph are independent. The clock follows the local date and time. Reduce Motion stops the slow drift.

Only active saver views request samples. Views using the same metrics in a host process share the monitor. Readings are collected about every two seconds. Capacity refreshes every 30 seconds. The first CPU and throughput samples establish baselines. History stays in memory for one, two or five minutes and resets across long gaps. No shared data file, background service, notification-based data feed, remote API or access to Stats' preferences is needed.

A dash means a reading is unavailable. macOS may deny AppleSMC access in the screen saver host even when Stats can read it. In that case temperatures, RPM and power are unavailable. Power uses the system total sensor PSTR. The saver does not estimate whole-system power from components. Some machines also restrict GPU counters, disk activity, network counters or memory pressure. Check both preview and full screen on the target Mac.

## Source reuse

- SMC/smc.swift is compiled directly into the bundle with STATS_SAVER defined. The target omits write and fan-control routines. Temperature keys follow the CPU reader and Sensors catalog, including TCGC for Intel integrated graphics.
- Modules/Disk/StorageDrivers.swift and Modules/Net/InterfaceCounters.swift are shared with Stats' Disk and Net modules. Activity covers the startup volume's backing devices. Network traffic follows the primary interface.
- StatsSaver/Monitor.swift adapts Stats' Mach CPU tick and memory formulas and IOAccelerator statistics. CPU bars represent logical processors, including Intel hyperthreads. The GPU graph uses the highest reported accelerator usage. Measurements can differ from Stats when its display grouping, interface, volume or update interval differs.

The saver links system frameworks and runs independently of Stats' app and Kit frameworks. The only upstream source changes are the two extracted helpers, read-only SMC compilation guards and Xcode target membership. Keep master aligned with exelban/stats and merge upstream/master into the feature branch. Rebuild both schemes after updates.

## Target checks

On Macmini8,1 with macOS 15.7.9, leave official Stats running. Compare readings after several refreshes, verify hardware-specific sensor access, exercise Options and check wake, normal password protection, memory and CPU overhead. Confirm there is no requirement to launch a second Stats app.
